# frozen_string_literal: true

require "test_helper"

class Payments::PaymentFormRedirectTest < ActiveSupport::TestCase
  setup do
    @strict = ENV["PAYMENT_FORM_STRICT"]
    @extra = ENV[Payments::PaymentFormHosts::EXTRA_ENV_KEY]
    ENV.delete("PAYMENT_FORM_STRICT")
    ENV.delete(Payments::PaymentFormHosts::EXTRA_ENV_KEY)
    PaymentFormHostSeen.delete_all
  end

  teardown do
    restore_env("PAYMENT_FORM_STRICT", @strict)
    restore_env(Payments::PaymentFormHosts::EXTRA_ENV_KEY, @extra)
  end

  test "new https host redirects and reports sentry without the url path" do
    calls = []
    result = Payments::PaymentFormRedirect.call(
      "https://pay.switched.example/secret-token",
      sentry: sink(calls)
    )

    assert_equal :redirect, result.status
    assert_equal "https://pay.switched.example/secret-token", result.url
    assert_equal "pay.switched.example", result.host
    assert result.new_host
    message, opts = calls.first
    assert_equal "New payment form host", message
    assert_equal "pay.switched.example", opts[:tags][:host]
    refute_match(/secret-token/, calls.inspect)
    assert_equal 1, PaymentFormHostSeen.find_by!(host: "pay.switched.example").count
  end

  test "builtin host is stored and does not alert" do
    calls = []
    result = Payments::PaymentFormRedirect.call(
      "https://pay.tbank-online.com/form",
      sentry: sink(calls)
    )

    assert_equal :redirect, result.status
    refute result.new_host
    assert_empty calls
    assert PaymentFormHostSeen.exists?(host: "pay.tbank-online.com")
  end

  test "the same new host alerts only the first time" do
    Payments::PaymentFormRedirect.call("https://pay.switched.example/a", sentry: sink([]))
    calls = []
    result = Payments::PaymentFormRedirect.call(
      "https://pay.switched.example/b",
      sentry: sink(calls)
    )

    assert_equal :redirect, result.status
    refute result.new_host
    assert_empty calls
    assert_equal 2, PaymentFormHostSeen.find_by!(host: "pay.switched.example").count
  end

  test "http userinfo and a huge url are rejected" do
    assert_equal :reject, Payments::PaymentFormRedirect.call("http://pay.switched.example/a").status
    assert_equal :reject, Payments::PaymentFormRedirect.call("https://user:pw@pay.switched.example/a").status
    long = "https://pay.switched.example/#{"a" * 3000}"
    assert_equal :reject, Payments::PaymentFormRedirect.call(long).status
    assert_equal 0, PaymentFormHostSeen.count
  end

  test "strict mode blocks a host that is not builtin or extra" do
    ENV["PAYMENT_FORM_STRICT"] = "true"
    calls = []
    result = Payments::PaymentFormRedirect.call(
      "https://pay.switched.example/a",
      sentry: sink(calls)
    )

    assert_equal :reject, result.status
    assert_equal "strict", result.reason
    assert_equal "Payment form unavailable", calls.first[0]
  end

  test "extra hosts are added and a typo does not drop the builtin list" do
    ENV[Payments::PaymentFormHosts::EXTRA_ENV_KEY] = "pay.extra.example, *.masked"

    assert_includes Payments::PaymentFormHosts.hosts, "pay.tbank-online.com"
    assert_includes Payments::PaymentFormHosts.hosts, "pay.extra.example"
    refute_includes Payments::PaymentFormHosts.hosts, "*.masked"

    ENV["PAYMENT_FORM_STRICT"] = "true"
    assert_equal :redirect, Payments::PaymentFormRedirect.call("https://pay.extra.example/a").status
    assert_equal :redirect, Payments::PaymentFormRedirect.call("https://pay.tbank-online.com/a").status
    assert_equal :reject, Payments::PaymentFormRedirect.call("https://pay.typo.example/a").status
  end

  private

  def sink(calls)
    sink = Object.new
    sink.define_singleton_method(:capture_message) do |message, **opts|
      calls << [ message, opts ]
    end
    sink
  end

  def restore_env(key, value)
    if value.nil?
      ENV.delete(key)
    else
      ENV[key] = value
    end
  end
end
