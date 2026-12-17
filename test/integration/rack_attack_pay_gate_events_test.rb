# frozen_string_literal: true

require "test_helper"

class RackAttackPayGateEventsTest < ActionDispatch::IntegrationTest
  include TestFactories
  include RackAttackTestHelper

  setup do
    @tenant = create_tenant!
  end

  def post_event(ip, path: "/shop/api/payments/pay_attempt")
    post "#{path}?tenant_id=#{@tenant.id}",
         params: { stage: "tap", reason: "ok" }.to_json,
         headers: { "CONTENT_TYPE" => "application/json", "REMOTE_ADDR" => ip }
  end

  test "throttle rule exists" do
    assert Rack::Attack.throttles.key?("shop/payment_pay_attempts/ip")
  end

  test "60 pay_attempt per minute from one IP pass, 61st → 429" do
    with_rack_attack do
      ip = "203.0.113.42"
      60.times do
        post_event(ip)
        assert_response :no_content
      end
      post_event(ip)
      assert_response :too_many_requests
    end
  end

  test "legacy pay_gate_event shares the same throttle bucket" do
    with_rack_attack do
      ip = "203.0.113.43"
      60.times do
        post_event(ip, path: "/shop/api/payments/pay_gate_event")
        assert_response :no_content
      end
      post_event(ip, path: "/shop/api/payments/pay_attempt")
      assert_response :too_many_requests
    end
  end

  test "pay_attempt.json counts toward the same throttle" do
    with_rack_attack do
      ip = "203.0.113.44"
      60.times do
        post_event(ip, path: "/shop/api/payments/pay_attempt.json")
        assert_response :no_content
      end
      post_event(ip, path: "/shop/api/payments/pay_attempt")
      assert_response :too_many_requests
    end
  end
end

