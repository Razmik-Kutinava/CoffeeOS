# frozen_string_literal: true

require "test_helper"

class Payments::PaymentFormCanaryTest < ActiveSupport::TestCase
  setup do
    @alert = ENV["PAYMENT_ALERT_EMAIL"]
    @canary = ENV["PAYMENT_CANARY"]
    @interval = ENV["PAYMENT_CANARY_INTERVAL_MINUTES"]
    @light = ENV["PAYMENT_CANARY_LIGHT"]
    ENV["PAYMENT_ALERT_EMAIL"] = "ops@example.com"
    ENV.delete("PAYMENT_CANARY")
    ENV.delete("PAYMENT_CANARY_INTERVAL_MINUTES")
    ENV.delete("PAYMENT_CANARY_LIGHT")
    Payments::CacheCounter.delete(Payments::PaymentFormCanary::LAST_RUN_KEY)
    PaymentFormHostSeen.delete_all
    brevo_calls = []
    @brevo_calls = brevo_calls
    @brevo_original = Shop::BrevoClient.method(:deliver_html!)
    Shop::BrevoClient.define_singleton_method(:deliver_html!) do |**kwargs|
      brevo_calls << kwargs
      true
    end
  end

  teardown do
    restore_env("PAYMENT_ALERT_EMAIL", @alert)
    restore_env("PAYMENT_CANARY", @canary)
    restore_env("PAYMENT_CANARY_INTERVAL_MINUTES", @interval)
    restore_env("PAYMENT_CANARY_LIGHT", @light)
    Payments::CacheCounter.delete(Payments::PaymentFormCanary::LAST_RUN_KEY)
    Shop::BrevoClient.define_singleton_method(:deliver_html!, @brevo_original) if @brevo_original
  end

  test "a new payment form host alerts sentry and sends mail without the url" do
    calls = []

    Payments::PaymentFormCanary.call(
      probe: -> { "https://pay.canary-new.example/secret-token" },
      dns: ->(_host) { nil },
      tls: ->(_host) { nil },
      sentry: sink(calls)
    )

    message, opts = calls.first
    assert_equal "New payment form host", message
    assert_equal "pay.canary-new.example", opts[:tags][:host]
    refute_match(/secret-token/, calls.inspect)

    mail = @brevo_calls.last
    assert_equal "ops@example.com", mail[:to]
    assert_match(/pay\.canary-new\.example/, mail[:html_content].to_s)
    refute_match(/secret-token/, mail.inspect)
  end

  test "dns failure on the form host alerts with the reason" do
    calls = []
    Payments::PaymentFormCanary.call(
      probe: -> { "https://pay.tbank-online.com/form" },
      dns: ->(host) { host == "pay.tbank-online.com" ? "DNS" : nil },
      tls: ->(_host) { nil },
      sentry: sink(calls)
    )

    reasons = calls.map { |_message, opts| opts[:tags][:reason] }
    assert_includes reasons, "DNS"
    assert_match(/DNS/, @brevo_calls.last[:subject])
  end

  test "default interval is one hour and a fresh run is skipped until it is due" do
    assert_equal 60, Payments::PaymentFormCanary.interval_minutes

    Payments::PaymentFormCanary.mark_ran!
    called = 0
    original = Payments::PaymentFormCanary.method(:call)
    Payments::PaymentFormCanary.define_singleton_method(:call) { called += 1 }
    begin
      Payments::PaymentFormCanaryJob.perform_now
      assert_equal 0, called
    ensure
      Payments::PaymentFormCanary.define_singleton_method(:call, original)
    end
  end

  test "light mode checks known hosts and does not init a payment" do
    ENV["PAYMENT_CANARY_LIGHT"] = "1"
    calls = []
    created = 0
    original = Payments::TbankCanaryProbe.method(:new)
    Payments::TbankCanaryProbe.define_singleton_method(:new) { created += 1 }
    begin
      Payments::PaymentFormCanary.call(
        dns: ->(host) { host == "pay.tbank-online.com" ? "DNS" : nil },
        tls: ->(_host) { nil },
        sentry: sink(calls)
      )
    ensure
      Payments::TbankCanaryProbe.define_singleton_method(:new, original)
    end

    assert_equal 0, created
    hosts = calls.map { |_message, opts| opts[:tags][:host] }
    assert_equal [ "pay.tbank-online.com" ], hosts.uniq
    assert_match(/DNS/, @brevo_calls.last[:subject])
  end

  test "full run reports api host problems under the api host" do
    calls = []
    Payments::PaymentFormCanary.call(
      probe: -> { "https://pay.tbank-online.com/form" },
      dns: ->(host) { host == "securepay.tinkoff.ru" ? "DNS" : nil },
      tls: ->(_host) { nil },
      sentry: sink(calls)
    )

    dns_hosts = calls
      .select { |_message, opts| opts[:tags][:reason] == "DNS" }
      .map { |_message, opts| opts[:tags][:host] }
    assert_equal [ "securepay.tinkoff.ru" ], dns_hosts
    assert_match(/securepay\.tinkoff\.ru/, @brevo_calls.last[:html_content].to_s)
  end

  test "blank PAYMENT_ALERT_EMAIL skips brevo" do
    ENV.delete("PAYMENT_ALERT_EMAIL")
    Payments::PaymentFormCanary.call(
      probe: -> { "https://pay.canary-new.example/form" },
      dns: ->(_host) { nil },
      tls: ->(_host) { nil },
      sentry: sink([])
    )
    assert_empty @brevo_calls
  end

  test "api host check still runs when init probe raises" do
    calls = []
    Payments::PaymentFormCanary.call(
      probe: -> { raise Payments::TbankAdapter::Unavailable.new(reason: "DNS", message: "down") },
      dns: ->(host) { host == "securepay.tinkoff.ru" ? "DNS" : nil },
      tls: ->(_host) { nil },
      sentry: sink(calls)
    )

    reasons = calls.map { |_message, opts| opts[:tags][:reason] }
    hosts = calls.map { |_message, opts| opts[:tags][:host] }
    assert_includes reasons, "Init"
    assert_includes reasons, "DNS"
    assert_includes hosts, "securepay.tinkoff.ru"
  end

  test "job marks ran before the canary so a hung run skips the next tick" do
    order = []
    original_due = Payments::PaymentFormCanary.method(:due?)
    original_mark = Payments::PaymentFormCanary.method(:mark_ran!)
    original_call = Payments::PaymentFormCanary.method(:call)
    Payments::PaymentFormCanary.define_singleton_method(:due?) { true }
    Payments::PaymentFormCanary.define_singleton_method(:mark_ran!) { order << :mark }
    Payments::PaymentFormCanary.define_singleton_method(:call) { order << :call }
    begin
      Payments::PaymentFormCanaryJob.perform_now
      assert_equal [ :mark, :call ], order
    ensure
      Payments::PaymentFormCanary.define_singleton_method(:due?, original_due)
      Payments::PaymentFormCanary.define_singleton_method(:mark_ran!, original_mark)
      Payments::PaymentFormCanary.define_singleton_method(:call, original_call)
    end
  end

  test "job runs the canary and stays quiet when disabled" do
    called = 0
    original = Payments::PaymentFormCanary.method(:call)
    Payments::PaymentFormCanary.define_singleton_method(:call) { called += 1 }
    begin
      Payments::PaymentFormCanaryJob.perform_now
      assert_equal 1, called

      ENV["PAYMENT_CANARY"] = "0"
      Payments::PaymentFormCanaryJob.perform_now
      assert_equal 1, called
    ensure
      Payments::PaymentFormCanary.define_singleton_method(:call, original)
    end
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
