# frozen_string_literal: true

require "test_helper"

# #75 / Вариант А: промо 11₽ — одно на подтверждённый телефон во всей системе; карта/СБП не ограничивают.
class Payments::GrowthPromoTest < ActiveSupport::TestCase
  include TestFactories

  setup do
    @tenant = create_tenant!
    Current.tenant_id = @tenant.id
    enable_promo!(@tenant)
    @phone = "+7900#{format('%07d', rand(10_000_000))}"
    @customer = create_mobile_customer!(
      phone: @phone, email: "growth-#{SecureRandom.hex(3)}@example.com", phone_verified: true
    )
  end

  teardown do
    Current.reset
  end

  test "GROWTH_AMOUNT_RUB aliases PointCampaignSetting default" do
    assert_equal PointCampaignSetting::DEFAULT_PROMO_AMOUNT_RUB, Payments::GrowthPromo::AMOUNT_RUB
    assert_equal 11, Payments::GrowthPromo::AMOUNT_RUB
  end

  test "price! and charge_amount use promo_amount_rub from point config (15)" do
    PointCampaignSetting.card_binding_promo_for(@tenant.id).update!(config: { "promo_amount_rub" => 15 })

    priced = price(450)
    amount = Payments::GrowthPromo.charge_amount(cart_total: 450, tenant: @tenant, customer: @customer, bind_requested: true)

    assert priced[:growth_intent]
    assert_equal 15.to_d, priced[:final_amount]
    assert_equal 15.to_d, amount
  end

  test "price! falls back to 11 when promo_amount_rub missing" do
    PointCampaignSetting.card_binding_promo_for(@tenant.id).update!(config: {})

    assert_equal PointCampaignSetting::DEFAULT_PROMO_AMOUNT_RUB.to_d, price(450)[:final_amount]
  end

  test "promo amount below bank minimum is raised to MIN_CHARGE_RUB" do
    PointCampaignSetting.card_binding_promo_for(@tenant.id).update!(config: { "promo_amount_rub" => 1 })

    assert_equal Payments::AmountLimits::MIN_CHARGE_RUB, Payments::GrowthPromo.promo_amount_rub(@tenant)
  end

  test "price! keeps chk_order_amounts identity when growth applies" do
    priced = price(450)
    assert priced[:growth_intent]
    assert_equal 11, priced[:final_amount]
    assert_equal 439, priced[:discount_amount]
    assert_equal priced[:final_amount], 450 - priced[:discount_amount]
  end

  test "price! without bind keeps full cart" do
    priced = price(450, bind: false)
    refute priced[:growth_intent]
    assert_equal 450, priced[:final_amount]
    assert_equal 0, priced[:discount_amount]
  end

  test "promo never exceeds regular price: cart at or below promo keeps cart" do
    [ 10, 11 ].each do |cart|
      priced = price(cart)
      refute priced[:growth_intent], "cart=#{cart}"
      assert_equal cart.to_d, priced[:final_amount]
      assert_equal 0.to_d, priced[:discount_amount]
    end
    priced = price(12)
    assert priced[:growth_intent]
    assert priced[:final_amount] < 12
  end

  test "eligible for verified phone with bind requested" do
    assert eligible?(@customer)
  end

  test "not eligible when phone not verified" do
    unverified = create_mobile_customer!(email: "unv-#{SecureRandom.hex(3)}@example.com")
    refute eligible?(unverified)
    refute Payments::GrowthPromo.available?(unverified, @tenant)
  end

  test "not eligible when only email verified (no phone)" do
    email_only = MobileCustomer.create!(
      email: "email-only-#{SecureRandom.hex(3)}@example.com", email_verified: true, first_name: "Гость", is_active: true
    )
    refute eligible?(email_only)
  end

  test "not eligible for recycled_risk phone" do
    @customer.update_columns(phone_status: "recycled_risk")
    refute eligible?(@customer.reload)
  end

  test "not eligible when bind_requested is false (checkbox off keeps right)" do
    refute eligible?(@customer, bind: false)
    assert Payments::GrowthPromo.available?(@customer, @tenant)
  end

  test "available? is false when campaign disabled or blank args" do
    PointCampaignSetting.card_binding_promo_for(@tenant.id).update!(enabled: false)
    refute Payments::GrowthPromo.available?(@customer, @tenant)
    refute Payments::GrowthPromo.available?(nil, @tenant)
    refute Payments::GrowthPromo.available?(@customer, nil)
  end

  test "phone digest is identical for +7, 8, spaces and brackets" do
    digests = [ "+79001234567", "89001234567", "8 (900) 123-45-67", "+7 900 123 45 67", "9001234567" ]
      .map { |p| CardBindingAttempt.phone_digest_for(p) }
    assert_equal 1, digests.uniq.size
    assert digests.first.present?
  end

  test "digest for canonical phone is unchanged (legacy ledger rows still match)" do
    legacy = OpenSSL::HMAC.hexdigest(
      "SHA256", Payments::SavedCardStore.card_hash_pepper, "card_binding_attempts.phone.v1:79001234567"
    )
    assert_equal legacy, CardBindingAttempt.phone_digest_for("+79001234567")
  end

  test "promo once per phone: second order of same phone at another point has no promo" do
    order = pending_growth_order!(@customer)
    succeed!(order)

    other_point = create_tenant!(slug: "net-b-#{SecureRandom.hex(3)}")
    enable_promo!(other_point)
    refute Payments::GrowthPromo.available?(@customer, other_point)
    refute Payments::GrowthPromo.price!(
      subtotal: 450, discount: 0, tenant: other_point, customer: @customer, bind_requested: true
    )[:growth_intent]
  end

  test "legacy growth ledger row by phone or account blocks promo" do
    CardBindingAttempt.record!(method_type: "card", phone: @phone, point_id: @tenant.id, is_growth_event: true)
    refute eligible?(@customer)

    other = create_mobile_customer!(phone: "+7901#{format('%07d', rand(10_000_000))}", phone_verified: true)
    CardBindingAttempt.record!(method_type: "sbp", account_id: other.id, point_id: @tenant.id, is_growth_event: true)
    refute eligible?(other)
  end

  test "TASK_102 saved_without_promo / backfill_pre_promo rows do not count as used promo" do
    %w[saved_without_promo backfill_pre_promo].each do |source|
      CardBindingAttempt.record!(
        method_type: "card", method_hash: "h-#{source}", phone: @phone, account_id: @customer.id,
        is_growth_event: true, source: source
      )
    end
    assert eligible?(@customer)
  end

  test "same card hash on another account does not block promo (method_hash ignored)" do
    CardBindingAttempt.record!(
      method_type: "card", method_hash: "shared-card", phone: "+79019998877", point_id: @tenant.id, is_growth_event: true
    )
    assert eligible?(@customer)
  end

  test "failed attempt does not consume promo right" do
    CardBindingAttempt.record!(
      method_type: "card", method_hash: "hash-fail-1", phone: @phone, account_id: @customer.id,
      result: "payment_failed", is_growth_event: false, point_id: @tenant.id
    )
    assert eligible?(@customer)
  end

  test "reserve! blocks a second pending order of the same phone" do
    first = create_order!(@customer)
    second = create_order!(@customer)

    assert Payments::GrowthPromo.reserve!(customer: @customer, order: first)
    assert Payments::GrowthPromo.reserve!(customer: @customer, order: first), "повтор для того же заказа"
    refute Payments::GrowthPromo.reserve!(customer: @customer, order: second)
  end

  test "expired reservation can be taken over by a new order" do
    first = create_order!(@customer)
    second = create_order!(@customer)
    Payments::GrowthPromo.reserve!(customer: @customer, order: first)
    GrowthPromoClaim.find_by!(order_id: first.id).update_columns(expires_at: 1.minute.ago)

    assert Payments::GrowthPromo.reserve!(customer: @customer, order: second)
    assert_equal second.id, GrowthPromoClaim.find_by!(phone_digest: digest).order_id
  end

  test "release! frees reservation of a cancelled order" do
    first = create_order!(@customer)
    Payments::GrowthPromo.reserve!(customer: @customer, order: first)
    Payments::GrowthPromo.release!(first)

    assert Payments::GrowthPromo.reserve!(customer: @customer, order: create_order!(@customer))
  end

  test "reservation of an order cancelled elsewhere (bank reject / guest cancel) is freed" do
    first = create_order!(@customer)
    Payments::GrowthPromo.reserve!(customer: @customer, order: first)
    first.update_columns(status: "cancelled")
    second = create_order!(@customer)

    assert Payments::GrowthPromo.reserve!(customer: @customer, order: second)
    assert_equal second.id, GrowthPromoClaim.find_by!(customer_id: @customer.id).order_id
  end

  test "reservation of a still pending order is not freed" do
    first = create_order!(@customer)
    Payments::GrowthPromo.reserve!(customer: @customer, order: first)
    first.update_columns(status: "accepted")

    refute Payments::GrowthPromo.reserve!(customer: @customer, order: create_order!(@customer))
  end

  test "parallel reservations of one phone: exactly one wins" do
    orders = Array.new(2) { create_order!(@customer) }
    results = Array.new(2)
    threads = orders.each_with_index.map do |order, i|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          ActiveRecord::Base.transaction do
            results[i] = Payments::GrowthPromo.reserve!(customer: @customer, order: order)
            sleep 0.2
          end
        end
      end
    end
    threads.each(&:join)

    assert_equal [ false, true ], results.sort_by { |r| r ? 1 : 0 }
    assert_equal 1, GrowthPromoClaim.where(phone_digest: digest).count
  end

  test "succeeded consumes promo without card binding (no RebillId)" do
    order = pending_growth_order!(@customer)
    assert_difference -> { CardBindingAttempt.promo_used.where(phone_digest: digest).count }, 1 do
      succeed!(order)
    end

    claim = GrowthPromoClaim.find_by!(phone_digest: digest)
    assert claim.consumed?
    assert_equal order.id, claim.order_id
    assert_equal 1, PointCampaignSetting.card_binding_promo_for(@tenant.id).counter
    refute Payments::GrowthPromo.available?(@customer, @tenant)
  end

  test "repeated succeeded webhook consumes once" do
    order = pending_growth_order!(@customer)
    succeed!(order)
    assert_no_difference -> { CardBindingAttempt.where(is_growth_event: true).count } do
      succeed!(order)
    end
  end

  test "failed payment before CONFIRMED does not consume promo" do
    order = pending_growth_order!(@customer)
    Callbacks::PaymentStatusUpdater.new(payment: order.payments.first, new_status: "failed").call!

    refute GrowthPromoClaim.consumed.exists?(phone_digest: digest)
    assert Payments::GrowthPromo.available?(@customer, @tenant)
  end

  test "payment without growth intent does not consume promo" do
    order = create_order!(@customer)
    Payment.create!(order: order, tenant: @tenant, amount: 450, method: "card", provider: "tbank", status: "pending",
                    provider_data: { "growth_promo_intent" => false })
    succeed!(order)

    assert Payments::GrowthPromo.available?(@customer, @tenant)
  end

  test "late payment after reservation takeover consumes and reports double consumption" do
    late = pending_growth_order!(@customer, method: "sbp")
    GrowthPromoClaim.find_by!(order_id: late.id).update_columns(expires_at: 1.minute.ago)
    winner = pending_growth_order!(@customer)
    succeed!(winner)

    reports = []
    subscriber = Class.new do
      define_method(:report) { |error, **ctx| reports << [ error, ctx ] }
    end.new
    Rails.error.subscribe(subscriber)
    begin
      succeed!(late)
    ensure
      Rails.error.unsubscribe(subscriber)
    end

    report = reports.find { |(e, _)| e.message.include?("growth promo consumed twice") }
    assert report, "ожидался алерт о двойном потреблении"
    assert_equal late.id, report[1][:context][:order_id]
    assert_equal digest, report[1][:context][:phone_digest]
    assert_equal 2, CardBindingAttempt.promo_used.where(phone_digest: digest).count
  end

  test "takeover between claim lookup and consume: late payment reports, winner keeps its claim" do
    late = pending_growth_order!(@customer, method: "sbp")
    stale_claim = GrowthPromoClaim.find_by!(order_id: late.id)
    stale_claim.update_columns(expires_at: 1.minute.ago)
    winner = pending_growth_order!(@customer)

    reports = []
    subscriber = Class.new do
      define_method(:report) { |error, **ctx| reports << [ error, ctx ] }
    end.new
    Rails.error.subscribe(subscriber)
    begin
      GrowthPromoClaim.define_singleton_method(:find_by) { |*| stale_claim }
      succeed!(late)
    ensure
      GrowthPromoClaim.singleton_class.send(:remove_method, :find_by)
      Rails.error.unsubscribe(subscriber)
    end

    assert reports.any? { |(e, _)| e.message.include?("growth promo consumed twice") }
    claim = GrowthPromoClaim.find_by!(phone_digest: digest)
    assert claim.reserved?
    assert_equal winner.id, claim.order_id

    succeed!(winner)
    assert claim.reload.consumed?
  end

  test "growth order created before deploy (no claim) consumes on success" do
    order = create_order!(@customer)
    Payment.create!(order: order, tenant: @tenant, amount: 11, method: "card", provider: "tbank", status: "pending",
                    provider_data: { "growth_promo_intent" => true })
    succeed!(order)

    assert GrowthPromoClaim.consumed.exists?(phone_digest: digest, order_id: order.id)
  end

  private

  def enable_promo!(tenant)
    PointCampaignSetting.create!(
      point_id: tenant.id,
      campaign_type: PointCampaignSetting::CAMPAIGN_CARD_BINDING_PROMO,
      enabled: true,
      threshold: 1000,
      counter: 0,
      config: { "promo_amount_rub" => 11 }
    )
  end

  def digest
    CardBindingAttempt.phone_digest_for(@phone)
  end

  def price(subtotal, bind: true)
    Payments::GrowthPromo.price!(subtotal: subtotal, discount: 0, tenant: @tenant, customer: @customer, bind_requested: bind)
  end

  def eligible?(customer, bind: true)
    Payments::GrowthPromo.eligible?(tenant: @tenant, customer: customer, bind_requested: bind)
  end

  def create_order!(customer, final: 450, discount: 0)
    Order.create!(
      tenant_id: @tenant.id,
      customer_id: customer.id,
      customer_name: "Promo Guest",
      order_number: "",
      source: :mobile,
      status: :pending_payment,
      total_amount: 450,
      discount_amount: discount,
      final_amount: final
    )
  end

  def pending_growth_order!(customer, method: "card")
    order = create_order!(customer, final: 11, discount: 439)
    assert Payments::GrowthPromo.reserve!(customer: customer, order: order)
    Payment.create!(
      order: order, tenant: @tenant, amount: 11, method: method, provider: "tbank", status: "pending",
      provider_data: { "save_card" => true, "growth_promo_intent" => true }
    )
    order
  end

  def succeed!(order)
    Callbacks::PaymentStatusUpdater.new(
      payment: order.payments.order(:created_at).last,
      new_status: "succeeded",
      provider_data: { "Status" => "CONFIRMED" }
    ).call!
  end
end
