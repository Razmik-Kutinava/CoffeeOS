# frozen_string_literal: true

require "test_helper"

class Shop::PayRedirectTest < ActionDispatch::IntegrationTest
  include TestFactories
  include ShopEmailTestHelper

  setup do
    @tenant = create_tenant!(slug: "pay-redirect-#{SecureRandom.hex(3)}")
    category = create_category!
    @product = create_product!(category: category)
    enable_product_for_tenant!(tenant: @tenant, product: @product, price: 120)
    @email = "pay-redirect-#{SecureRandom.hex(3)}@example.com"

    @old_simulate = ENV["SHOP_SIMULATE_PAYMENT"]
    @old_form = ENV["SHOP_NEW_CARD_BANK_FORM"]
    @old_sbp = ENV["SHOP_SBP_ENABLED"]
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    ENV["SHOP_NEW_CARD_BANK_FORM"] = "1"
    ENV["TBANK_TAXATION"] = "usn_income"
    ENV["TBANK_TAX"] = "none"
    ENV.delete("PAYMENT_FORM_STRICT")
    ENV.delete("SHOP_SBP_ENABLED")

    @payment_url = "https://pay.switched.example/form-token"
    @fake = Object.new
    @fake.define_singleton_method(:init_payment) do |**|
      { provider_payment_id: "pid-redirect", payment_url: "https://pay.switched.example/form-token" }
    end
    @original_new = Payments::TbankAdapter.method(:new)
    fake = @fake
    Payments::TbankAdapter.define_singleton_method(:new) { |*_a, **_k| fake }
    PaymentFormHostSeen.where(host: "pay.switched.example").delete_all
  end

  teardown do
    Payments::TbankAdapter.define_singleton_method(:new, @original_new)
    ENV["SHOP_SIMULATE_PAYMENT"] = @old_simulate
    if @old_form.nil?
      ENV.delete("SHOP_NEW_CARD_BANK_FORM")
    else
      ENV["SHOP_NEW_CARD_BANK_FORM"] = @old_form
    end
    if @old_sbp.nil?
      ENV.delete("SHOP_SBP_ENABLED")
    else
      ENV["SHOP_SBP_ENABLED"] = @old_sbp
    end
  end

  test "card order hides payment url and the pay route redirects to the stored host" do
    calls = []
    with_new_host_sink(calls) do
      open_session do |sess|
        sess.post "/shop/api/cart/add",
          headers: shop_tenant_headers(@tenant.id),
          params: { product_id: @product.id, quantity: 1, selected_modifiers: [] },
          as: :json
        assert_equal 200, sess.response.status, sess.response.body
        verify_shop_email!(tenant_id: @tenant.id, email: @email, session: sess)

        sess.post "/shop/api/orders",
          headers: shop_tenant_headers(@tenant.id),
          params: shop_order_params(email: @email, name: "Redirect", payment_method: "card"),
          as: :json
        body = JSON.parse(sess.response.body)
        assert_equal 200, sess.response.status, body.inspect
        assert body["payment_url"].blank?
        refute_includes sess.response.body, "pay.switched.example"
        order_id = body["order_id"]

        sess.get "/pay/#{order_id}?tenant_id=#{@tenant.id}"
        assert_equal 302, sess.response.status
        assert_equal @payment_url, sess.response.headers["Location"]
      end
    end

    assert_equal "pay.switched.example", calls.first[:host]
  end

  test "cancelled order with a processing payment does not redirect to the bank form" do
    open_session do |sess|
      sess.post "/shop/api/cart/add",
        headers: shop_tenant_headers(@tenant.id),
        params: { product_id: @product.id, quantity: 1, selected_modifiers: [] },
        as: :json
      assert_equal 200, sess.response.status, sess.response.body
      verify_shop_email!(tenant_id: @tenant.id, email: @email, session: sess)

      sess.post "/shop/api/orders",
        headers: shop_tenant_headers(@tenant.id),
        params: shop_order_params(email: @email, name: "CancelPay", payment_method: "card"),
        as: :json
      body = JSON.parse(sess.response.body)
      assert_equal 200, sess.response.status, body.inspect
      order_id = body["order_id"]

      order = Order.find(order_id)
      payment = order.payments.order(created_at: :desc).first
      payment.update!(status: :processing)
      Shop::PaymentFailureJournal.record!(
        order: order,
        payment: payment,
        reason: :guest_order_cancel,
        source: :customer,
        details: { trigger: "pay_redirect_test" }
      )
      order.reload
      assert_equal "cancelled", order.status
      assert payment.reload.processing?

      sess.get "/pay/#{order_id}?tenant_id=#{@tenant.id}"
      assert_equal 410, sess.response.status, sess.response.body
      refute sess.response.headers["Location"].present?
      assert_includes sess.response.body, "Заказ отменён"
    end
  end

  test "pay route rejects a stored form after redirect_due_at" do
    open_session do |sess|
      sess.post "/shop/api/cart/add",
        headers: shop_tenant_headers(@tenant.id),
        params: { product_id: @product.id, quantity: 1, selected_modifiers: [] },
        as: :json
      assert_equal 200, sess.response.status, sess.response.body
      verify_shop_email!(tenant_id: @tenant.id, email: @email, session: sess)

      sess.post "/shop/api/orders",
        headers: shop_tenant_headers(@tenant.id),
        params: shop_order_params(email: @email, name: "ExpiredPay", payment_method: "card"),
        as: :json
      body = JSON.parse(sess.response.body)
      assert_equal 200, sess.response.status, body.inspect
      order_id = body["order_id"]

      payment = Order.find(order_id).payments.order(created_at: :desc).first
      payment.update!(
        provider_data: payment.provider_data.merge("redirect_due_at" => 1.minute.ago.iso8601)
      )

      sess.get "/pay/#{order_id}?tenant_id=#{@tenant.id}"
      assert_equal 410, sess.response.status, sess.response.body
      refute sess.response.headers["Location"].present?
      assert_includes sess.response.body, "Время оплаты истекло"
    end
  end

  test "authorized or paid order goes to payment-result not the bank form" do
    open_session do |sess|
      sess.post "/shop/api/cart/add",
        headers: shop_tenant_headers(@tenant.id),
        params: { product_id: @product.id, quantity: 1, selected_modifiers: [] },
        as: :json
      assert_equal 200, sess.response.status, sess.response.body
      verify_shop_email!(tenant_id: @tenant.id, email: @email, session: sess)

      sess.post "/shop/api/orders",
        headers: shop_tenant_headers(@tenant.id),
        params: shop_order_params(email: @email, name: "PaidPay", payment_method: "card"),
        as: :json
      body = JSON.parse(sess.response.body)
      assert_equal 200, sess.response.status, body.inspect
      order_id = body["order_id"]

      payment = Order.find(order_id).payments.order(created_at: :desc).first
      payment.update!(status: :processing)

      sess.get "/pay/#{order_id}?tenant_id=#{@tenant.id}"
      assert_equal 302, sess.response.status
      location = sess.response.headers["Location"].to_s
      assert_includes location, "#/payment-result"
      assert_includes location, "order_id=#{order_id}"
      refute_includes location, "pay.switched.example"
    end
  end

  test "when every api address is down the buyer gets a retry and only real alternatives" do
    failing = Object.new
    failing.define_singleton_method(:call!) do |*|
      raise Payments::TbankAdapter::Unavailable.new(reason: "DNS", message: "down")
    end
    original = Shop::OrderCreator.method(:new)
    Shop::OrderCreator.define_singleton_method(:new) { |*_args, **_kwargs| failing }
    begin
      post "/shop/api/orders?tenant_id=#{@tenant.id}",
        params: shop_order_params(email: @email, name: "Down", payment_method: "card"),
        as: :json

      assert_response :service_unavailable
      body = response.parsed_body
      assert_equal "Не удалось связаться с банком. Повторите попытку.", body["error"]
      assert_equal "payment_gateway_unavailable", body["kind"]
      assert_equal "DNS", body["reason"]
      assert_includes body["alternatives"], "sbp"
      refute_includes body["alternatives"], "cash"

      ENV["SHOP_SBP_ENABLED"] = "0"
      post "/shop/api/orders?tenant_id=#{@tenant.id}",
        params: shop_order_params(email: @email, name: "Down", payment_method: "card"),
        as: :json
      assert_empty response.parsed_body["alternatives"]
    ensure
      Shop::OrderCreator.define_singleton_method(:new, original)
    end
  end

  private

  def with_new_host_sink(calls)
    singleton = class << Payments::PaymentFormHosts; self; end
    singleton.alias_method :report_new_original_for_test!, :report_new!
    singleton.define_method(:report_new!) { |**kwargs| calls << kwargs }
    yield
  ensure
    singleton.alias_method :report_new!, :report_new_original_for_test!
  end
end
