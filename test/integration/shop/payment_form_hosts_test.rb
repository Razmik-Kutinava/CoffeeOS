# frozen_string_literal: true

require "test_helper"

class Shop::PaymentFormHostsPageTest < ActionDispatch::IntegrationTest
  include TestFactories

  setup do
    @tenant = create_tenant!(slug: "pay-hosts-#{SecureRandom.hex(3)}")
    @previous = ENV[Payments::PaymentFormHosts::EXTRA_ENV_KEY]
    ENV.delete(Payments::PaymentFormHosts::EXTRA_ENV_KEY)
  end

  teardown do
    if @previous.nil?
      ENV.delete(Payments::PaymentFormHosts::EXTRA_ENV_KEY)
    else
      ENV[Payments::PaymentFormHosts::EXTRA_ENV_KEY] = @previous
    end
  end

  test "shop page does not publish payment form hosts and CSP does not frame them" do
    get "/shop?tenant_id=#{@tenant.id}"

    assert_response :success
    refute_includes response.body, 'name="payment-form-allowed-hosts"'

    frame_src = csp_directive("frame-src")
    connect_src = csp_directive("connect-src")
    refute_includes frame_src, "https://pay.tbank-online.com"
    refute_includes connect_src, "https://pay.tbank-online.com"
  end

  test "form event reports the rejected host" do
    calls = []
    singleton = class << Payments::PaymentFormHosts; self; end
    singleton.alias_method :report_original_for_test!, :report!
    singleton.define_method(:report!) { |**kwargs| calls << kwargs }
    begin
      post "/shop/api/payments/form_event?tenant_id=#{@tenant.id}",
           params: {
             host: "evil.example",
             reason: "host_rejected",
             component: "shopCardBankPay"
           },
           as: :json
    ensure
      singleton.alias_method :report!, :report_original_for_test!
    end

    assert_response :no_content
    assert_equal "evil.example", calls.first[:host]
    assert_equal "host_rejected", calls.first[:reason]
    assert_equal "shopCardBankPay", calls.first[:component]
  end

  private

  def csp_directive(name)
    header = response.headers["Content-Security-Policy"].to_s
    rule = header.split(";").map(&:strip).find { |part| part.start_with?("#{name} ") }
    rule.to_s.split.drop(1)
  end
end
