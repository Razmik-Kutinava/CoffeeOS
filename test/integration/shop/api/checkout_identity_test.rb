# frozen_string_literal: true

require "test_helper"

# TASK_93-B — Checkout identity phone-first (T-B4 / T-B5)
class Shop::Api::CheckoutIdentityTest < ActionDispatch::IntegrationTest
  include TestFactories

  module FakeTbankIdentity
    mattr_accessor :enabled, default: false
    mattr_accessor :last_charge, default: nil

    module Override
      def charge_recurrent(**kwargs)
        return super unless FakeTbankIdentity.enabled

        FakeTbankIdentity.last_charge = kwargs[:rebill_id]
        pid = "pay-id-#{SecureRandom.hex(3)}"
        {
          payment_url: nil,
          provider_payment_id: pid,
          charged: true,
          charge_response: {
            "Success" => true,
            "ErrorCode" => "0",
            "Status" => "CONFIRMED",
            "PaymentId" => pid
          },
          status: "CONFIRMED",
          three_ds: false
        }
      end
    end

    def self.install!
      return if @prepended

      Payments::TbankAdapter.prepend(Override)
      @prepended = true
    end
  end

  setup do
    @tenant = create_tenant!
    category = create_category!
    @product = create_product!(category: category)
    enable_product_for_tenant!(tenant: @tenant, product: @product, price: 179)
    ENV["SHOP_SIMULATE_PAYMENT"] = "1"
    ENV["SHOP_OTP_LOG_FALLBACK"] = "true"
    FakeTbankIdentity.install!
    FakeTbankIdentity.enabled = false
    FakeTbankIdentity.last_charge = nil
  end

  teardown do
    ENV.delete("SHOP_OTP_LOG_FALLBACK")
  end

  def add_cart!(sess)
    sess.post "/shop/api/cart/add",
      headers: shop_tenant_headers(@tenant.id),
      params: { product_id: @product.id, quantity: 1, selected_modifiers: [] },
      as: :json
    assert_equal 200, sess.response.status, sess.response.body
  end

  def verify_shop_phone!(sess, phone:)
    sess.post "/shop/api/phone_otp/send_sms",
      headers: shop_tenant_headers(@tenant.id),
      params: { phone: phone },
      as: :json
    assert_equal 200, sess.response.status, sess.response.body

    record = MobileOtpCode.where(phone: phone, is_used: false).order(created_at: :desc).first
    assert record, "expected OTP for #{phone}"

    sess.post "/shop/api/phone_otp/verify_sms",
      headers: shop_tenant_headers(@tenant.id),
      params: { phone: phone, code: record.code },
      as: :json
    assert_equal 200, sess.response.status, sess.response.body
    assert_equal true, sess.response.parsed_body["verified"]
  end

  def unique_phone
    "+7900#{rand(1000000..9999999)}"
  end

  # T-B5a
  test "phone verified POST orders succeeds without email confirm error" do
    phone = unique_phone

    open_session do |sess|
      add_cart!(sess)
      verify_shop_phone!(sess, phone: phone)
      customer = MobileCustomer.find_by!(phone: phone)
      assert customer.phone_verified

      sess.post "/shop/api/orders",
        headers: shop_tenant_headers(@tenant.id),
        params: { name: "Phone Pay", email: "", payment_method: "card" },
        as: :json

      body = JSON.parse(sess.response.body)
      assert_equal 200, sess.response.status, body.inspect
      refute_match(/подтвердите email|укажите email/i, body["error"].to_s)
      order_id = body["id"] || body["order_id"]
      assert order_id.present?, body.inspect
      assert_equal customer.id, Order.find(order_id).customer_id
    end
  end

  # T-B5b
  test "email verified without phone POST orders succeeds" do
    email = "id-b5b-#{SecureRandom.hex(3)}@example.com"

    open_session do |sess|
      add_cart!(sess)
      verify_shop_email!(tenant_id: @tenant.id, email: email, session: sess)

      sess.post "/shop/api/orders",
        headers: shop_tenant_headers(@tenant.id),
        params: shop_order_params(email: email, name: "Email Pay", payment_method: "card"),
        as: :json

      assert_equal 200, sess.response.status, sess.response.body
    end
  end

  # T-B5c
  test "no identity POST orders returns 422 about phone or email" do
    open_session do |sess|
      add_cart!(sess)

      sess.post "/shop/api/orders",
        headers: shop_tenant_headers(@tenant.id),
        params: { name: "Anon", email: "", payment_method: "card" },
        as: :json

      assert_equal 422, sess.response.status
      err = sess.response.parsed_body["error"].to_s
      assert_match(/телефон|email/i, err)
      refute_equal "Укажите email", err
    end
  end

  # T-B4a
  test "GET user/cards with phone session customer no email returns 200" do
    phone = unique_phone

    open_session do |sess|
      verify_shop_phone!(sess, phone: phone)
      assert Shop::CustomerSession.customer_id(sess.session, @tenant.id).present?

      sess.get "/shop/api/user/cards",
        headers: shop_tenant_headers(@tenant.id),
        as: :json

      assert_equal 200, sess.response.status, sess.response.body
      json = JSON.parse(sess.response.body)
      assert json.key?("cards")
      assert json.key?("sbp_accounts")
      assert_kind_of Array, json["cards"]
      assert_kind_of Array, json["sbp_accounts"]
    end
  end

  # T-B5d
  test "phone verified one_click with foreign card returns ownership 422" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    ENV["TBANK_TERMINAL_KEY"] ||= "TestTerminal"
    ENV["TBANK_PASSWORD"] ||= "TestPassword"
    FakeTbankIdentity.enabled = true

    owner_phone = unique_phone
    thief_phone = unique_phone
    owner = MobileCustomer.create!(
      phone: owner_phone,
      email: nil,
      first_name: "Owner",
      is_active: true,
      phone_verified: true,
      phone_status: :verified
    )
    foreign_card = MobilePaymentMethod.create!(
      customer_id: owner.id,
      payment_type: "card",
      card_token: "rebill-foreign-#{SecureRandom.hex(3)}",
      card_masked: "*9999",
      card_brand: "MIR",
      is_active: true,
      is_default: true
    )

    open_session do |sess|
      add_cart!(sess)
      verify_shop_phone!(sess, phone: thief_phone)
      thief = MobileCustomer.find_by!(phone: thief_phone)
      clear_shop_payment_step_up!(customer: thief, tenant_id: @tenant.id, session: sess)

      sess.post "/shop/api/payments/one_click",
        headers: shop_tenant_headers(@tenant.id),
        params: {
          name: "Thief",
          email: "",
          payment_method: "card",
          card_id: foreign_card.id,
          amount: 179
        },
        as: :json

      assert_equal 422, sess.response.status, sess.response.body
      err = sess.response.parsed_body["error"].to_s
      assert_match(/не принадлежит|карта/i, err)
      refute_match(/подтвердите email|укажите email/i, err)
    end
  ensure
    ENV["SHOP_SIMULATE_PAYMENT"] = "1"
    FakeTbankIdentity.enabled = false
  end

  # T-B5e
  test "phone verified one_click with own card is not identity 422" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    ENV["TBANK_TERMINAL_KEY"] ||= "TestTerminal"
    ENV["TBANK_PASSWORD"] ||= "TestPassword"
    FakeTbankIdentity.enabled = true

    phone = unique_phone
    customer = MobileCustomer.create!(
      phone: phone,
      email: nil,
      first_name: "Owner",
      is_active: true,
      phone_verified: true,
      phone_status: :verified
    )
    card = MobilePaymentMethod.create!(
      customer_id: customer.id,
      payment_type: "card",
      card_token: "rebill-own-#{SecureRandom.hex(3)}",
      card_masked: "*1111",
      card_brand: "MIR",
      is_active: true,
      is_default: true
    )

    open_session do |sess|
      add_cart!(sess)
      verify_shop_phone!(sess, phone: phone)
      linked = MobileCustomer.find_by!(phone: phone)
      assert_equal customer.id, linked.id
      clear_shop_payment_step_up!(customer: linked, tenant_id: @tenant.id, session: sess)

      sess.post "/shop/api/payments/one_click",
        headers: shop_tenant_headers(@tenant.id),
        params: {
          name: "Owner",
          email: "",
          payment_method: "card",
          card_id: card.id,
          amount: 179
        },
        as: :json

      body = JSON.parse(sess.response.body)
      err = body["error"].to_s
      refute_match(/подтвердите email|укажите email/i, err)
      if sess.response.status == 422
        refute_match(/email/i, err)
      else
        assert_equal 200, sess.response.status, body.inspect
      end
    end
  ensure
    ENV["SHOP_SIMULATE_PAYMENT"] = "1"
    FakeTbankIdentity.enabled = false
  end

  test "TASK_123 GET user/cards after switching to new phone hides previous account cards" do
    phone_a = unique_phone
    phone_b = unique_phone

    open_session do |sess|
      verify_shop_phone!(sess, phone: phone_a)
      customer_a = MobileCustomer.find_by!(phone: phone_a)
      3.times do |i|
        MobilePaymentMethod.create!(
          customer_id: customer_a.id,
          payment_type: "card",
          card_token: "rebill-http-a-#{i}-#{SecureRandom.hex(3)}",
          card_masked: "*300#{i}",
          card_brand: "MIR",
          is_active: true,
          is_default: i.zero?
        )
      end

      sess.get "/shop/api/user/cards", headers: shop_tenant_headers(@tenant.id), as: :json
      assert_equal 200, sess.response.status
      assert_equal 3, sess.response.parsed_body["cards"].size

      verify_shop_phone!(sess, phone: phone_b)
      customer_b = MobileCustomer.find_by!(phone: phone_b)
      refute_equal customer_a.id, customer_b.id
      assert_equal customer_b.id, Shop::CustomerSession.customer_id(sess.session, @tenant.id)

      sess.get "/shop/api/user/cards", headers: shop_tenant_headers(@tenant.id), as: :json
      assert_equal 200, sess.response.status, sess.response.body
      assert_equal [], sess.response.parsed_body["cards"]
      assert_equal 3, MobilePaymentMethod.where(customer_id: customer_a.id, is_active: true).count
    end
  end

  test "TASK_123 GET user/cards email of A does not leak A cards into session B" do
    phone_a = unique_phone
    phone_b = unique_phone
    email_a = "cards-a-#{SecureRandom.hex(3)}@example.com"

    open_session do |sess|
      verify_shop_phone!(sess, phone: phone_a)
      customer_a = MobileCustomer.find_by!(phone: phone_a)
      customer_a.update!(email: email_a)
      MobilePaymentMethod.create!(
        customer_id: customer_a.id, payment_type: "card",
        card_token: "rebill-email-a-#{SecureRandom.hex(3)}",
        card_masked: "*4444", card_brand: "MIR", is_active: true, is_default: true
      )
    end

    open_session do |sess|
      verify_shop_phone!(sess, phone: phone_b)
      customer_b = MobileCustomer.find_by!(phone: phone_b)
      MobilePaymentMethod.create!(
        customer_id: customer_b.id, payment_type: "card",
        card_token: "rebill-email-b-#{SecureRandom.hex(3)}",
        card_masked: "*5555", card_brand: "MIR", is_active: true, is_default: true
      )

      sess.get "/shop/api/user/cards",
        headers: shop_tenant_headers(@tenant.id),
        params: { email: email_a },
        as: :json
      assert_equal 200, sess.response.status, sess.response.body
      masks = sess.response.parsed_body["cards"].map { |c| c["pan"] || c["card_masked"] || c["masked"] }
      refute_includes masks.join, "4444"
      assert_equal 1, sess.response.parsed_body["cards"].size
    end
  end

  test "TASK_123 silent refresh after switch restores account B not A cards" do
    phone_a = unique_phone
    phone_b = unique_phone
    token_b = nil
    customer_b_id = nil

    open_session do |sess|
      verify_shop_phone!(sess, phone: phone_a)
      customer_a = MobileCustomer.find_by!(phone: phone_a)
      MobilePaymentMethod.create!(
        customer_id: customer_a.id, payment_type: "card",
        card_token: "rebill-ref-a-#{SecureRandom.hex(3)}",
        card_masked: "*6666", card_brand: "MIR", is_active: true, is_default: true
      )
      verify_shop_phone!(sess, phone: phone_b)
      token_b = sess.response.parsed_body["refresh_token"]
      customer_b_id = MobileCustomer.find_by!(phone: phone_b).id
      refute_equal customer_a.id, customer_b_id
    end

    open_session do |sess|
      sess.post "/shop/api/session/refresh",
        headers: shop_tenant_headers(@tenant.id),
        params: { refresh_token: token_b },
        as: :json
      assert_equal 200, sess.response.status, sess.response.body
      assert_equal customer_b_id, sess.response.parsed_body.dig("profile", "id")
      assert_equal customer_b_id, Shop::CustomerSession.customer_id(sess.session, @tenant.id)

      sess.get "/shop/api/user/cards", headers: shop_tenant_headers(@tenant.id), as: :json
      assert_equal 200, sess.response.status
      assert_equal [], sess.response.parsed_body["cards"]
    end
  end
end
