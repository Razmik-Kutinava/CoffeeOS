# frozen_string_literal: true

require "test_helper"

# Legacy path pay_gate_event → PayAttempts stage=gate_blocked
class Payments::PayGateEventsLegacyTest < ActiveSupport::TestCase
  test "PayAttempts still accepts gate reasons" do
    calls = []
    sink = Object.new
    sink.define_singleton_method(:capture_message) { |*| calls << true }
    assert Payments::PayAttempts.report!(
      stage: "gate_blocked",
      reason: "not_identity_ready",
      sentry: sink
    )
    assert_equal 1, calls.size
  end
end
