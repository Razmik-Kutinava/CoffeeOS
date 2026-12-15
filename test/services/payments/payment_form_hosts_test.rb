# frozen_string_literal: true

require "test_helper"

class Payments::PaymentFormHostsTest < ActiveSupport::TestCase
  setup do
    @previous = ENV[Payments::PaymentFormHosts::EXTRA_ENV_KEY]
  end

  teardown do
    if @previous.nil?
      ENV.delete(Payments::PaymentFormHosts::EXTRA_ENV_KEY)
    else
      ENV[Payments::PaymentFormHosts::EXTRA_ENV_KEY] = @previous
    end
  end

  test "default list keeps the current payment form hosts" do
    ENV.delete(Payments::PaymentFormHosts::EXTRA_ENV_KEY)

    assert_equal Payments::PaymentFormHosts::DEFAULT_HOSTS, Payments::PaymentFormHosts.hosts
    assert_includes Payments::PaymentFormHosts.hosts, "pay.tbank-online.com"
    assert_includes Payments::PaymentFormHosts.hosts, "pay.tbank.ru"
    assert Payments::PaymentFormHosts.allowed?("https://pay.tbank-online.com/form")
    assert Payments::PaymentFormHosts.allowed?("https://pay.tbank.ru/abc")
    assert Payments::PaymentFormHosts.allowed?("https://securepay.tinkoff.ru/v2/pay")
  end

  test "blank env keeps the default list" do
    ENV[Payments::PaymentFormHosts::EXTRA_ENV_KEY] = " , "

    assert_equal Payments::PaymentFormHosts::DEFAULT_HOSTS, Payments::PaymentFormHosts.hosts
  end

  test "extra hosts are added to the builtin list and masks are ignored" do
    ENV[Payments::PaymentFormHosts::EXTRA_ENV_KEY] = " Pay.Example.test , *.tbank.ru, https://other.example/path "

    assert_includes Payments::PaymentFormHosts.hosts, "pay.tbank-online.com"
    assert_includes Payments::PaymentFormHosts.hosts, "pay.example.test"
    assert_includes Payments::PaymentFormHosts.hosts, "other.example"
    refute_includes Payments::PaymentFormHosts.hosts, "*.tbank.ru"
    assert Payments::PaymentFormHosts.allowed?("https://pay.tbank-online.com/form")
    assert Payments::PaymentFormHosts.allowed?("https://pay.example.test/pay")
    refute Payments::PaymentFormHosts.allowed?("https://foo.pay.example.test/pay")
  end

  test "rejects http, userinfo and spoofed hosts" do
    ENV.delete(Payments::PaymentFormHosts::EXTRA_ENV_KEY)

    refute Payments::PaymentFormHosts.allowed?("http://pay.tbank.ru/abc")
    refute Payments::PaymentFormHosts.allowed?("https://user@pay.tbank.ru/abc")
    refute Payments::PaymentFormHosts.allowed?("https://evil-tbank.ru/pay")
    refute Payments::PaymentFormHosts.allowed?("https://tbank.ru.evil.com/pay")
    refute Payments::PaymentFormHosts.allowed?("https://foo.tbank.ru/pay")
  end

  test "payment form hosts are not framed: csp origins stay empty" do
    ENV[Payments::PaymentFormHosts::EXTRA_ENV_KEY] = "pay.example.test"

    assert_equal [], Payments::PaymentFormHosts.csp_origins
  end

  test "report sends sentry tags for component and host without the url path" do
    calls = []
    sink = Object.new
    sink.define_singleton_method(:capture_message) do |message, **opts|
      calls << [ message, opts ]
    end

    Payments::PaymentFormHosts.report!(
      host: "evil.example",
      reason: "host_rejected",
      component: "shopCardBankPay",
      sentry: sink
    )

    message, opts = calls.first
    assert_equal "Payment form unavailable", message
    assert_equal "shopCardBankPay", opts[:tags][:component]
    assert_equal "evil.example", opts[:tags][:host]
    assert_equal "host_rejected", opts[:extra][:reason]
    assert_equal [ "payment-form-unavailable", "shopCardBankPay", "evil.example" ], opts[:fingerprint]
    refute_match(/secret/, opts.inspect)
  end

  test "report drops a garbage host and unknown component" do
    calls = []
    sink = Object.new
    sink.define_singleton_method(:capture_message) { |_message, **opts| calls << opts }

    Payments::PaymentFormHosts.report!(
      host: "not a host",
      reason: "nope",
      component: "other",
      sentry: sink
    )

    assert_equal "unknown", calls.first[:tags][:host]
    assert_equal "shopCardBankPay", calls.first[:tags][:component]
    assert_equal "host_rejected", calls.first[:extra][:reason]
  end
end
