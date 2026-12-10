# frozen_string_literal: true

require "test_helper"

# GREEN [TDD] Шаг 3: SbpPaymentInitiator — Init+Receipt → GetQr → payment_url.
class Shop::SbpPaymentInitiatorTest < ActiveSupport::TestCase
  include TestFactories

  setup do
    @tenant = create_tenant!
    Current.tenant_id = @tenant.id
    category = create_category!
    @product = create_product!(category: category)
    enable_product_for_tenant!(tenant: @tenant, product: @product, price: 200)

    @old_simulate = ENV["SHOP_SIMULATE_PAYMENT"]
    @old_tax = ENV["TBANK_TAXATION"]
    @old_vat = ENV["TBANK_TAX"]
    ENV["TBANK_TAXATION"] = "usn_income"
    ENV["TBANK_TAX"] = "none"
    ENV["TBANK_TERMINAL_KEY"] ||= "TestTerminal"
    ENV["TBANK_PASSWORD"] ||= "TestPassword"
  end

  teardown do
    Current.reset
    ENV["SHOP_SIMULATE_PAYMENT"] = @old_simulate
    restore_env("TBANK_TAXATION", @old_tax)
    restore_env("TBANK_TAX", @old_vat)
  end

  def restore_env(key, value)
    if value.nil?
      ENV.delete(key)
    else
      ENV[key] = value
    end
  end

  def run_live_sbp_with_promo!(save_sbp_account:)
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    PointCampaignSetting.create!(
      point_id: @tenant.id, campaign_type: PointCampaignSetting::CAMPAIGN_CARD_BINDING_PROMO,
      enabled: true, threshold: 1000, counter: 0, config: { "promo_amount_rub" => 11 }
    )
    customer = create_mobile_customer!(phone: "+7900#{rand(1_000_000..9_999_999)}", email: nil, phone_verified: true)
    order = build_pending_order!
    order.update_columns(customer_id: customer.id)

    captured = {}
    adapter = Payments::TbankAdapter.new
    adapter.define_singleton_method(:init_payment) do |**kwargs|
      captured.merge!(kwargs)
      { payment_url: "https://pay.tbank.ru/unused", provider_payment_id: "pay-sbp-promo" }
    end
    qr = Object.new
    qr.define_singleton_method(:call!) do |payment_id:, adapter: nil|
      { payment_url: "https://qr.nspk.ru/AS1PROMO", data: "https://qr.nspk.ru/AS1PROMO" }
    end

    Shop::SbpPaymentInitiator.new(tenant: @tenant, adapter: adapter, qr_fetcher: qr).call!(
      order_id: order.id,
      return_base_url: "https://example.com",
      notification_url: "https://example.com/callbacks/tbank",
      save_sbp_account: save_sbp_account
    )
    [ Order.includes(:payments).find(order.id), customer, captured ]
  end

  def build_pending_order!
    order = Order.create!(
      tenant_id: @tenant.id,
      customer_name: "SBP Guest",
      order_number: "",
      source: :mobile,
      status: :pending_payment,
      total_amount: 200,
      discount_amount: 0,
      final_amount: 200
    )
    OrderItem.create!(
      order_id: order.id,
      product_id: @product.id,
      product_name: "Капучино",
      quantity: 1,
      unit_price: 200,
      total_price: 200
    )
    Payment.create!(
      order_id: order.id,
      tenant_id: @tenant.id,
      amount: 200,
      method: :sbp,
      provider: "tbank",
      status: :pending
    )
    order
  end

  test "call! in simulate mode returns fictional nspk payment_url without bank" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "1"
    order = build_pending_order!

    result = Shop::SbpPaymentInitiator.new(tenant: @tenant).call!(order_id: order.id)

    assert result[:payment_url].start_with?("https://qr.nspk.ru/")
    assert_includes result[:payment_url], "SIMULATE"
    assert_equal order.id, result[:order_id]
  end

  test "call! live mode runs Init with Receipt then GetQr and returns nspk url" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    customer = create_mobile_customer!(phone: "+79001110001", email: nil)
    order = build_pending_order!
    order.update_columns(customer_id: customer.id)
    order = Order.includes(:order_items, :payments, :customer).find(order.id)

    captured_init = nil
    captured_qr_payment_id = nil
    adapter = Payments::TbankAdapter.new
    adapter.define_singleton_method(:init_payment) do |**kwargs|
      captured_init = kwargs
      { payment_url: "https://pay.tbank.ru/unused", provider_payment_id: "pay-sbp-1" }
    end

    qr = Object.new
    qr.define_singleton_method(:call!) do |payment_id:, adapter: nil|
      captured_qr_payment_id = payment_id
      { payment_url: "https://qr.nspk.ru/AS10000SBP", data: "https://qr.nspk.ru/AS10000SBP" }
    end

    result = Shop::SbpPaymentInitiator.new(
      tenant: @tenant,
      adapter: adapter,
      qr_fetcher: qr
    ).call!(
      order_id: order.id,
      return_base_url: "https://example.com",
      notification_url: "https://example.com/callbacks/tbank"
    )

    assert_equal "https://qr.nspk.ru/AS10000SBP", result[:payment_url]
    assert_equal "pay-sbp-1", result[:provider_payment_id]
    assert_equal "pay-sbp-1", captured_qr_payment_id
    assert captured_init[:receipt].is_a?(Hash), "Init должен получить Receipt 54-ФЗ"
    assert_equal "usn_income", captured_init[:receipt]["Taxation"]
    assert_equal "+79001110001", captured_init[:receipt]["Phone"]
    assert order.payments.reload.first.provider_payment_id == "pay-sbp-1"
  end

  test "call! live puts customer email into Receipt for 54-ФЗ" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    customer = create_mobile_customer!(email: "aram-sbp@example.com")
    order = build_pending_order!
    order.update_columns(customer_id: customer.id)
    order = Order.includes(:order_items, :payments, :customer).find(order.id)

    captured_init = nil
    adapter = Payments::TbankAdapter.new
    adapter.define_singleton_method(:init_payment) do |**kwargs|
      captured_init = kwargs
      { payment_url: "https://pay.tbank.ru/unused", provider_payment_id: "pay-sbp-mail" }
    end
    qr = Object.new
    qr.define_singleton_method(:call!) do |payment_id:, adapter: nil|
      { payment_url: "https://qr.nspk.ru/AS10000MAIL", data: "https://qr.nspk.ru/AS10000MAIL" }
    end

    Shop::SbpPaymentInitiator.new(tenant: @tenant, adapter: adapter, qr_fetcher: qr).call!(
      order_id: order.id,
      return_base_url: "https://example.com",
      notification_url: "https://example.com/callbacks/tbank"
    )

    assert_equal "aram-sbp@example.com", captured_init[:receipt]["Email"]
  end

  test "#72 live puts phone into Receipt when customer has no email" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    customer = create_mobile_customer!(phone: "+79005554433", email: nil)
    order = build_pending_order!
    order.update_columns(customer_id: customer.id)
    order = Order.includes(:order_items, :payments, :customer).find(order.id)

    captured_init = nil
    adapter = Payments::TbankAdapter.new
    adapter.define_singleton_method(:init_payment) do |**kwargs|
      captured_init = kwargs
      { payment_url: "https://pay.tbank.ru/unused", provider_payment_id: "pay-sbp-phone" }
    end
    qr = Object.new
    qr.define_singleton_method(:call!) do |payment_id:, adapter: nil|
      { payment_url: "https://qr.nspk.ru/AS10000PHONE", data: "https://qr.nspk.ru/AS10000PHONE" }
    end

    Shop::SbpPaymentInitiator.new(tenant: @tenant, adapter: adapter, qr_fetcher: qr).call!(
      order_id: order.id,
      return_base_url: "https://example.com",
      notification_url: "https://example.com/callbacks/tbank"
    )

    assert_equal "+79005554433", captured_init[:receipt]["Phone"]
    refute captured_init[:receipt].key?("Email")
  end

  test "#72 live prefers Email over Phone in Receipt" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    customer = create_mobile_customer!(phone: "+79005554433", email: "both@example.com")
    order = build_pending_order!
    order.update_columns(customer_id: customer.id)
    order = Order.includes(:order_items, :payments, :customer).find(order.id)

    captured_init = nil
    adapter = Payments::TbankAdapter.new
    adapter.define_singleton_method(:init_payment) do |**kwargs|
      captured_init = kwargs
      { payment_url: "https://pay.tbank.ru/unused", provider_payment_id: "pay-sbp-both" }
    end
    qr = Object.new
    qr.define_singleton_method(:call!) do |payment_id:, adapter: nil|
      { payment_url: "https://qr.nspk.ru/AS10000BOTH", data: "https://qr.nspk.ru/AS10000BOTH" }
    end

    Shop::SbpPaymentInitiator.new(tenant: @tenant, adapter: adapter, qr_fetcher: qr).call!(
      order_id: order.id,
      return_base_url: "https://example.com",
      notification_url: "https://example.com/callbacks/tbank"
    )

    assert_equal "both@example.com", captured_init[:receipt]["Email"]
    refute captured_init[:receipt].key?("Phone")
  end

  test "growth promo: SBP with save_sbp_account gets promo price and reservation" do
    order, customer, captured = run_live_sbp_with_promo!(save_sbp_account: true)

    assert_equal 11.to_d, order.final_amount
    assert_equal 11.to_d, order.payments.first.amount
    assert ActiveModel::Type::Boolean.new.cast(order.payments.first.provider_data["growth_promo_intent"])
    assert captured[:recurrent], "Init с отметкой — recurrent для привязки СБП"
    assert_equal order.id, GrowthPromoClaim.find_by!(customer_id: customer.id).order_id
  end

  test "growth promo: SBP without save_sbp_account keeps regular price, no reservation" do
    order, customer, = run_live_sbp_with_promo!(save_sbp_account: false)

    assert_equal 200.to_d, order.final_amount
    assert_equal 200.to_d, order.payments.first.amount
    refute ActiveModel::Type::Boolean.new.cast(order.payments.first.provider_data&.dig("growth_promo_intent"))
    refute GrowthPromoClaim.exists?(customer_id: customer.id)
  end

  test "call! raises Error when order is missing" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "1"
    assert_raises(Shop::SbpPaymentInitiator::Error) do
      Shop::SbpPaymentInitiator.new(tenant: @tenant).call!(order_id: SecureRandom.uuid)
    end
  end

  test "call! raises Error when order is not pending_payment" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "1"
    order = build_pending_order!
    order.update_columns(status: "accepted")

    assert_raises(Shop::SbpPaymentInitiator::Error) do
      Shop::SbpPaymentInitiator.new(tenant: @tenant).call!(order_id: order.id)
    end
  end

  test "call! raises on bank transport failure" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    customer = create_mobile_customer!(phone: "+79002220002", email: nil)
    order = build_pending_order!
    order.update_columns(customer_id: customer.id)

    adapter = Payments::TbankAdapter.new
    adapter.define_singleton_method(:init_payment) do |**_kwargs|
      raise Payments::TbankAdapter::Error, "Таймаут запроса к Т-Банку"
    end

    assert_raises(Shop::SbpPaymentInitiator::Error) do
      Shop::SbpPaymentInitiator.new(tenant: @tenant, adapter: adapter).call!(
        order_id: order.id,
        return_base_url: "https://example.com",
        notification_url: "https://example.com/callbacks/tbank"
      )
    end
  end

  test "call! maps bank 3001 into friendly sbp unavailable message" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    customer = create_mobile_customer!(phone: "+79003330003", email: nil)
    order = build_pending_order!
    order.update_columns(customer_id: customer.id)

    adapter = Payments::TbankAdapter.new
    adapter.define_singleton_method(:init_payment) do |**_kwargs|
      raise Payments::TbankAdapter::ApiError.new(
        error_code: "3001",
        message: "Оплата через СБП недоступна"
      )
    end

    error = assert_raises(Shop::SbpPaymentInitiator::Error) do
      Shop::SbpPaymentInitiator.new(tenant: @tenant, adapter: adapter).call!(
        order_id: order.id,
        return_base_url: "https://example.com",
        notification_url: "https://example.com/callbacks/tbank"
      )
    end

    assert_equal "3001", error.error_code
    assert_equal :unprocessable_entity, error.http_status
    assert_match(/СБП сейчас недоступна.*оплату картой.*попробуйте позже/i, error.message)
  end

  test "call! live resumes GetQr when provider_payment_id already set (no re-Init)" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    order = build_pending_order!
    order.payments.first.update_columns(provider_payment_id: "pay-existing-sbp")

    init_called = false
    adapter = Payments::TbankAdapter.new
    adapter.define_singleton_method(:init_payment) do |**_kwargs|
      init_called = true
      raise "Init must not be called on resume"
    end
    captured_qr_payment_id = nil
    qr = Object.new
    qr.define_singleton_method(:call!) do |payment_id:, adapter: nil|
      captured_qr_payment_id = payment_id
      { payment_url: "https://qr.nspk.ru/AS10000RESUME", data: "https://qr.nspk.ru/AS10000RESUME" }
    end

    result = Shop::SbpPaymentInitiator.new(
      tenant: @tenant,
      adapter: adapter,
      qr_fetcher: qr
    ).call!(
      order_id: order.id,
      return_base_url: "https://example.com",
      notification_url: "https://example.com/callbacks/tbank"
    )

    refute init_called
    assert_equal "pay-existing-sbp", captured_qr_payment_id
    assert_equal "https://qr.nspk.ru/AS10000RESUME", result[:payment_url]
    assert_equal "pay-existing-sbp", result[:provider_payment_id]
    assert_equal "pay-existing-sbp", order.payments.first.reload.provider_payment_id,
      "T-E1b: resume must not overwrite live provider_payment_id"
  end

  test "call! live rejects final_amount below 10 rubles before Init" do
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    order = build_pending_order!
    order.update_columns(total_amount: 2, discount_amount: 0, final_amount: 2)
    order.payments.first.update_columns(amount: 2)

    init_called = false
    adapter = Payments::TbankAdapter.new
    adapter.define_singleton_method(:init_payment) do |**_kwargs|
      init_called = true
      raise "Init must not run under min charge"
    end

    error = assert_raises(Shop::SbpPaymentInitiator::Error) do
      Shop::SbpPaymentInitiator.new(tenant: @tenant, adapter: adapter).call!(
        order_id: order.id,
        return_base_url: "https://example.com",
        notification_url: "https://example.com/callbacks/tbank"
      )
    end

    refute init_called
    assert_equal "amount_too_small", error.error_code
    assert_match(/Минимальная сумма оплаты — 10/i, error.message)
  end
end
