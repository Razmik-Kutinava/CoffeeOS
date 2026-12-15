# frozen_string_literal: true

require "test_helper"

class Payments::TbankHttpTest < ActiveSupport::TestCase
  setup do
    @bases = ENV["PAYMENT_API_BASE_URLS"]
    ENV.delete("PAYMENT_API_BASE_URLS")
    Payments::CacheCounter.clear!
  end

  teardown do
    if @bases.nil?
      ENV.delete("PAYMENT_API_BASE_URLS")
    else
      ENV["PAYMENT_API_BASE_URLS"] = @bases
    end
    Payments::CacheCounter.clear!
  end

  test "blank env keeps the current api address" do
    assert_equal [ "https://securepay.tinkoff.ru/v2" ], Payments::TbankHttp.base_urls
  end

  test "first address down sends the request to the second" do
    ENV["PAYMENT_API_BASE_URLS"] = "https://down.example/v2,https://up.example/v2"
    hits = []
    body = Payments::TbankHttp.deliver(
      "https://securepay.tinkoff.ru/v2/Init",
      { "Amount" => 1000 },
      transport: lambda do |url, _payload|
        hits << url
        if url.include?("down.example")
          raise Payments::TbankHttp::Retryable.new(reason: "DNS", message: "getaddrinfo")
        end

        { "Success" => true, "PaymentURL" => "https://pay.example/form" }
      end
    )

    assert_equal [ "https://down.example/v2/Init", "https://up.example/v2/Init" ], hits
    assert_equal true, body["Success"]
    assert_equal "https://pay.example/form", body["PaymentURL"]
  end

  test "5xx fails over and a parsed business error does not" do
    ENV["PAYMENT_API_BASE_URLS"] = "https://a.example/v2,https://b.example/v2"
    hits = []
    body = Payments::TbankHttp.deliver(
      "https://securepay.tinkoff.ru/v2/Init",
      {},
      transport: lambda do |url, _payload|
        hits << url
        raise Payments::TbankHttp::Retryable.new(reason: "5xx", message: "502") if url.include?("a.example")

        { "Success" => false, "ErrorCode" => "99", "Message" => "no" }
      end
    )

    assert_equal [ "https://a.example/v2/Init", "https://b.example/v2/Init" ], hits
    assert_equal false, body["Success"]
  end

  test "all addresses down raise unavailable and report the reason" do
    ENV["PAYMENT_API_BASE_URLS"] = "https://down.example/v2"
    calls = []
    error = assert_raises(Payments::TbankAdapter::Unavailable) do
      Payments::TbankHttp.deliver(
        "https://securepay.tinkoff.ru/v2/Init",
        {},
        transport: ->(*) { raise Payments::TbankHttp::Retryable.new(reason: "TLS", message: "verify failed") },
        sentry: sink(calls)
      )
    end

    assert_equal "TLS", error.reason
    message, opts = calls.first
    assert_equal "Payment API unavailable", message
    assert_equal "tbankApi", opts[:tags][:component]
    assert_equal "TLS", opts[:tags][:reason]
  end

  test "a base with a series of errors is skipped" do
    ENV["PAYMENT_API_BASE_URLS"] = "https://down.example/v2,https://up.example/v2"
    flaky = lambda do |url, _payload|
      raise Payments::TbankHttp::Retryable.new(reason: "timeout", message: "timed out") if url.include?("down.example")

      { "Success" => true }
    end
    Payments::TbankHttp::CB_THRESHOLD.times do
      Payments::TbankHttp.deliver("https://securepay.tinkoff.ru/v2/Init", {}, transport: flaky)
    end

    hits = []
    Payments::TbankHttp.deliver(
      "https://securepay.tinkoff.ru/v2/GetState",
      {},
      transport: lambda do |url, _payload|
        hits << url
        { "Success" => true }
      end
    )

    assert_equal [ "https://up.example/v2/GetState" ], hits
  end

  test "tls verification stays on with and without the russian roots" do
    assert_equal OpenSSL::SSL::VERIFY_PEER, Payments::TbankHttp::VERIFY_MODE
    refute_equal OpenSSL::SSL::VERIFY_NONE, Payments::TbankHttp::VERIFY_MODE

    ca_cert, ca_key = issue_ca
    leaf, leaf_key = issue_leaf(ca_cert, ca_key)
    without = Payments::TbankHttp.cert_store(russian: false, extra_files: [])
    with_ca = Payments::TbankHttp.cert_store(russian: false, extra_files: [ write_cert(ca_cert) ])
    russian = Rails.root.join("config/certs/russian_trusted_root_ca.crt").to_s
    with_both = Payments::TbankHttp.cert_store(russian: false, extra_files: [ write_cert(ca_cert), russian ])

    refute without.verify(leaf)
    assert with_ca.verify(leaf)
    assert with_both.verify(leaf)

    port = start_tls_server(leaf, leaf_key)
    assert_equal "ok", Payments::TbankHttp.probe_peer("https://127.0.0.1:#{port}/Init", store: with_ca)
    assert_equal "ok", Payments::TbankHttp.probe_peer("https://127.0.0.1:#{port}/Init", store: with_both)
    assert_raises(OpenSSL::SSL::SSLError) do
      Payments::TbankHttp.probe_peer("https://127.0.0.1:#{port}/Init", store: without)
    end
  ensure
    stop_tls_server
  end

  private

  def sink(calls)
    sink = Object.new
    sink.define_singleton_method(:capture_message) do |message, **opts|
      calls << [ message, opts ]
    end
    sink
  end

  def issue_ca
    key = OpenSSL::PKey::RSA.new(2048)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 1
    cert.subject = OpenSSL::X509::Name.parse("/CN=CoffeeOS Test CA")
    cert.issuer = cert.subject
    cert.public_key = key.public_key
    cert.not_before = Time.now - 60
    cert.not_after = Time.now + 3600
    factory = OpenSSL::X509::ExtensionFactory.new
    factory.subject_certificate = cert
    factory.issuer_certificate = cert
    cert.add_extension(factory.create_extension("basicConstraints", "CA:TRUE", true))
    cert.sign(key, OpenSSL::Digest::SHA256.new)
    [ cert, key ]
  end

  def issue_leaf(ca_cert, ca_key)
    key = OpenSSL::PKey::RSA.new(2048)
    cert = OpenSSL::X509::Certificate.new
    cert.version = 2
    cert.serial = 2
    cert.subject = OpenSSL::X509::Name.parse("/CN=127.0.0.1")
    cert.issuer = ca_cert.subject
    cert.public_key = key.public_key
    cert.not_before = Time.now - 60
    cert.not_after = Time.now + 3600
    factory = OpenSSL::X509::ExtensionFactory.new
    factory.subject_certificate = cert
    factory.issuer_certificate = ca_cert
    cert.add_extension(factory.create_extension("subjectAltName", "IP:127.0.0.1", false))
    cert.sign(ca_key, OpenSSL::Digest::SHA256.new)
    [ cert, key ]
  end

  def write_cert(cert)
    path = Rails.root.join("tmp", "tbank-http-test-#{cert.serial}.crt")
    FileUtils.mkdir_p(path.dirname)
    File.write(path, cert.to_pem)
    path.to_s
  end

  def start_tls_server(cert, key)
    ctx = OpenSSL::SSL::SSLContext.new
    ctx.cert = cert
    ctx.key = key
    @tcp = TCPServer.new("127.0.0.1", 0)
    @ssl = OpenSSL::SSL::SSLServer.new(@tcp, ctx)
    @server = Thread.new do
      3.times do
        client = @ssl.accept
        client.readpartial(1024)
        client.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
        client.close
      rescue StandardError
        break
      end
    end
    @tcp.addr[1]
  end

  def stop_tls_server
    @ssl&.close
    @tcp&.close
    @server&.kill
    @server&.join(1)
  rescue StandardError
    nil
  end
end
