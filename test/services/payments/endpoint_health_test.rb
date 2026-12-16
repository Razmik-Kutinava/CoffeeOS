# frozen_string_literal: true

require "test_helper"
require "timeout"

class Payments::EndpointHealthTest < ActiveSupport::TestCase
  test "dns returns DNS when the lookup times out" do
    original = Resolv.method(:getaddresses)
    Resolv.define_singleton_method(:getaddresses) do |_host|
      sleep 2
      [ "1.2.3.4" ]
    end
    begin
      stub_const_timeout(0.05, overall: 0.2) do
        assert_equal "DNS", Payments::EndpointHealth.dns("slow.example")
      end
    ensure
      Resolv.define_singleton_method(:getaddresses, original)
    end
  end

  test "problems keeps DNS and marks TLS when overall budget is already spent" do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    original_dns = Payments::EndpointHealth.method(:dns)
    original_tls = Payments::EndpointHealth.method(:tls)
    Payments::EndpointHealth.define_singleton_method(:dns) do |_host|
      sleep 0.3
      "DNS"
    end
    tls_called = false
    Payments::EndpointHealth.define_singleton_method(:tls) do |_host, timeout: nil|
      tls_called = true
      nil
    end
    begin
      stub_const_timeout(0.5, overall: 0.2) do
        reasons = Payments::EndpointHealth.problems("hang.example")
        assert_equal [ "DNS", "TLS" ], reasons
        refute tls_called
      end
    ensure
      Payments::EndpointHealth.define_singleton_method(:dns, original_dns)
      Payments::EndpointHealth.define_singleton_method(:tls, original_tls)
    end
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    assert_operator elapsed, :<, 2.0
  end

  test "overall budget is at least two check timeouts" do
    assert_operator(
      Payments::EndpointHealth::OVERALL_TIMEOUT,
      :>=,
      Payments::EndpointHealth::CHECK_TIMEOUT * 2
    )
  end

  private

  def stub_const_timeout(check, overall:)
    old_check = Payments::EndpointHealth::CHECK_TIMEOUT
    old_overall = Payments::EndpointHealth::OVERALL_TIMEOUT
    silence_warnings do
      Payments::EndpointHealth.const_set(:CHECK_TIMEOUT, check)
      Payments::EndpointHealth.const_set(:OVERALL_TIMEOUT, overall)
    end
    yield
  ensure
    silence_warnings do
      Payments::EndpointHealth.const_set(:CHECK_TIMEOUT, old_check)
      Payments::EndpointHealth.const_set(:OVERALL_TIMEOUT, old_overall)
    end
  end

  def silence_warnings
    old = $VERBOSE
    $VERBOSE = nil
    yield
  ensure
    $VERBOSE = old
  end
end
