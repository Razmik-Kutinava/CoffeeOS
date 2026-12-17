# frozen_string_literal: true

require "test_helper"

class Shop::PaymentPayAttemptsTest < ActionDispatch::IntegrationTest
  include TestFactories

  setup do
    @tenant = create_tenant!(slug: "pay-attempt-#{SecureRandom.hex(3)}")
  end

  test "valid pay_attempt returns 204 and only whitelist kwargs" do
    calls = []
    singleton = class << Payments::PayAttempts; self; end
    singleton.alias_method :report_original_for_test!, :report!
    singleton.define_method(:report!) { |**kwargs| calls << kwargs; true }
    begin
      post "/shop/api/payments/pay_attempt?tenant_id=#{@tenant.id}",
           params: {
             stage: "tap",
             reason: "ok",
             http_status: 200,
             bundle: "Checkout-CdslTdX-",
             ua_class: "android",
             inapp: true,
             phone: "+79990001122",
             email: "x@y.z",
             order_id: "should-not-pass"
           },
           as: :json
    ensure
      singleton.alias_method :report!, :report_original_for_test!
    end

    assert_response :no_content
    assert_equal 1, calls.size
    keys = calls.first.keys.map(&:to_sym).sort
    assert_equal %i[bundle http_status inapp reason stage ua_class].sort, keys
    refute calls.first.key?(:phone)
    refute calls.first.key?(:email)
    refute calls.first.key?(:order_id)
  end

  test "unknown stage returns 204 without sentry" do
    calls = []
    sink = Object.new
    sink.define_singleton_method(:capture_message) { |*| calls << true }

    original = Payments::PayAttempts.method(:report!)
    Payments::PayAttempts.define_singleton_method(:report!) do |**kwargs|
      original.call(**kwargs, sentry: sink)
    end
    begin
      post "/shop/api/payments/pay_attempt?tenant_id=#{@tenant.id}",
           params: { stage: "bogus", reason: "ok" },
           as: :json
    ensure
      Payments::PayAttempts.define_singleton_method(:report!, original)
    end

    assert_response :no_content
    assert_empty calls
  end
end
