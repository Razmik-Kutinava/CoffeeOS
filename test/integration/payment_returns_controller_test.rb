# frozen_string_literal: true

require "test_helper"

class PaymentReturnsControllerTest < ActionDispatch::IntegrationTest
  include TestFactories

  setup do
    @tenant = create_tenant!
    @customer = create_mobile_customer!(email: "fail-return-#{SecureRandom.hex(3)}@example.com")
    @order = Order.create!(
      tenant_id: @tenant.id,
      customer_id: @customer.id,
      customer_name: "Guest",
      order_number: "FR-1",
      source: :mobile,
      status: :pending_payment,
      total_amount: 300,
      discount_amount: 0,
      final_amount: 300
    )
    @payment = Payment.create!(
      order: @order,
      tenant: @tenant,
      amount: 300,
      method: :card,
      provider: "tbank",
      status: :pending
    )
  end

  test "fail redirect without ownership does not cancel order" do
    assert_no_difference [ "OrderStatusLog.count", "AdminAuditLog.count" ] do
      get "/payment/fail", params: { order_id: @order.id }
    end

    assert_redirected_to %r{#/payment-result\?status=fail}
    assert_equal "pending_payment", @order.reload.status
    assert_equal "pending", @payment.reload.status
  end

  test "fail redirect with reconnect_token owned by guest cancels order" do
    token = Shop::GuestOrderReconnect.token_for(@order)

    assert_difference [ "OrderStatusLog.count", "AdminAuditLog.count" ], 1 do
      get "/payment/fail", params: { order_id: @order.id, reconnect_token: token }
    end

    assert_redirected_to %r{reconnect_token=}
    assert_equal "cancelled", @order.reload.status
    assert_equal "failed", @payment.reload.status
  end

  test "fail redirect skips cancel when GetState shows CONFIRMED and goes to success" do
    token = Shop::GuestOrderReconnect.token_for(@order)
    @payment.update_columns(provider_payment_id: "pid-fail-paid")

    adapter = Object.new
    adapter.define_singleton_method(:get_payment_state) do |payment_id:|
      {
        "Success" => true,
        "Status" => "CONFIRMED",
        "PaymentId" => payment_id.to_s,
        "Amount" => 30_000
      }
    end
    adapter.define_singleton_method(:confirm_payment) do |payment_id:|
      {
        "Success" => true,
        "Status" => "CONFIRMED",
        "PaymentId" => payment_id.to_s,
        "Amount" => 30_000
      }
    end

    original_new = Payments::TbankAdapter.method(:new)
    Payments::TbankAdapter.define_singleton_method(:new) { |*_a, **_k| adapter }

    begin
      get "/payment/fail", params: { order_id: @order.id, reconnect_token: token }
      assert_redirected_to %r{#/payment-result\?status=success}
      assert_equal "accepted", @order.reload.status
      assert_equal "succeeded", @payment.reload.status
      assert_nil AdminAuditLog.where(action: Shop::PaymentFailureJournal::ACTION, entity_id: @order.id).last
    ensure
      Payments::TbankAdapter.define_singleton_method(:new, original_new)
    end
  end

  test "success redirect keeps reconnect_token in hash" do
    token = Shop::GuestOrderReconnect.token_for(@order)
    get "/payment/success", params: { order_id: @order.id, reconnect_token: token }
    assert_redirected_to %r{reconnect_token=}
  end

  # RUBY-1X / RUBY-1Y: запрос на codeblack.coffee, TBANK_RETURN_URL = coffeeos.fly.dev → 500 OpenRedirectError
  test "success redirects to TBANK_RETURN_URL host even when request host differs" do
    with_return_url("https://coffeeos.fly.dev") do
      host! "codeblack.coffee"
      get "/payment/success", params: { order_id: @order.id }
    end

    assert_response :redirect
    assert_match %r{\Ahttps://coffeeos\.fly\.dev/shop\?tenant_id=#{@tenant.id}#/payment-result\?status=success}, response.location
  end

  test "fail without order_id redirects instead of 500 when hosts differ" do
    with_return_url("https://coffeeos.fly.dev") do
      host! "codeblack.coffee"
      get "/payment/fail"
    end

    assert_response :redirect
    assert_match %r{\Ahttps://coffeeos\.fly\.dev/shop#/payment-result\?status=fail&order_id=\z}, response.location
  end

  test "order_id is escaped in redirect hash" do
    get "/payment/success", params: { order_id: "x&status=success" }

    assert_response :redirect
    assert_includes response.location, "order_id=x%26status%3Dsuccess"
  end

  private

  def with_return_url(url)
    prev = ENV["TBANK_RETURN_URL"]
    ENV["TBANK_RETURN_URL"] = url
    yield
  ensure
    ENV["TBANK_RETURN_URL"] = prev
  end
end
