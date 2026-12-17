# frozen_string_literal: true

require "test_helper"

class Shop::PaymentPayGateEventsTest < ActionDispatch::IntegrationTest
  include TestFactories

  setup do
    @tenant = create_tenant!(slug: "pay-gate-#{SecureRandom.hex(3)}")
  end

  test "legacy pay_gate_event maps to gate_blocked" do
    calls = []
    singleton = class << Payments::PayAttempts; self; end
    singleton.alias_method :report_original_for_test!, :report!
    singleton.define_method(:report!) { |**kwargs| calls << kwargs; true }
    begin
      post "/shop/api/payments/pay_gate_event?tenant_id=#{@tenant.id}",
           params: { reason: "not_identity_ready", phone: "+7999" },
           as: :json
    ensure
      singleton.alias_method :report!, :report_original_for_test!
    end

    assert_response :no_content
    assert_equal "gate_blocked", calls.first[:stage]
    assert_equal "not_identity_ready", calls.first[:reason]
    refute calls.first.key?(:phone)
  end
end
