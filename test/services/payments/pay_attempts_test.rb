# frozen_string_literal: true

require "test_helper"

class Payments::PayAttemptsTest < ActiveSupport::TestCase
  def sink_with(calls)
    sink = Object.new
    sink.define_singleton_method(:capture_message) { |message, **opts| calls << [ message, opts ] }
    sink
  end

  test "whitelist stage+reason → Sentry tags and structured fields" do
    calls = []
    assert Payments::PayAttempts.report!(
      stage: "gate_blocked",
      reason: "not_identity_ready",
      http_status: 401,
      bundle: "Checkout-CdslTdX-",
      ua_class: "android",
      inapp: true,
      sentry: sink_with(calls)
    )

    message, opts = calls.first
    assert_equal "checkout_pay_attempt", message
    assert_equal :warning, opts[:level]
    assert_equal "gate_blocked", opts[:tags][:pay_attempt_stage]
    assert_equal "not_identity_ready", opts[:tags][:pay_gate_reason]
    assert_equal "android", opts[:tags][:pay_attempt_ua]
    assert_equal "Checkout-CdslTdX-", opts[:tags][:pay_attempt_bundle]
    assert_equal "gate_blocked", opts[:extra][:stage]
    assert_equal 401, opts[:extra][:http_status]
    assert_equal true, opts[:extra][:inapp]
    refute_match(/phone|email|\+7|@/i, opts.inspect)
  end

  test "unknown stage or reason does not call sentry" do
    calls = []
    sink = sink_with(calls)
    refute Payments::PayAttempts.report!(stage: "hack", reason: "ok", sentry: sink)
    refute Payments::PayAttempts.report!(stage: "tap", reason: "nope", sentry: sink)
    assert_empty calls
  end

  test "garbage http_status and bundle are dropped, event still sent" do
    calls = []
    assert Payments::PayAttempts.report!(
      stage: "tap",
      reason: "ok",
      http_status: "not-a-status",
      bundle: "Checkout/<script>",
      ua_class: "windows",
      inapp: "maybe",
      sentry: sink_with(calls)
    )
    _message, opts = calls.first
    refute opts[:extra].key?(:http_status)
    refute opts[:extra].key?(:bundle)
    refute opts[:tags].key?(:pay_attempt_ua)
    refute opts[:extra].key?(:inapp)
  end

  test "nil sentry without initialized Sentry does not raise" do
    assert_nothing_raised do
      refute Payments::PayAttempts.report!(stage: "tap", reason: "ok", sentry: nil)
    end
  end

  test "all stages accepted with ok reason" do
    Payments::PayAttempts::STAGES.each do |stage|
      calls = []
      assert Payments::PayAttempts.report!(stage: stage, reason: "ok", sentry: sink_with(calls)), stage
      assert_equal 1, calls.size, stage
    end
  end
end
