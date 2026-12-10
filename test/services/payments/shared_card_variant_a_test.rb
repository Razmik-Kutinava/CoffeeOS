# frozen_string_literal: true

require "test_helper"

# Вариант А: одна физическая карта в двух аккаунтах (разные номера). Банк выдаёт разные CardId/RebillId
# под разными CustomerKey (= customer_id) → у каждого аккаунта своя привязка, промо — по своему номеру.
class Payments::SharedCardVariantATest < ActiveSupport::TestCase
  include TestFactories

  setup do
    @tenant = create_tenant!
    Current.tenant_id = @tenant.id
    PointCampaignSetting.create!(
      point_id: @tenant.id, campaign_type: PointCampaignSetting::CAMPAIGN_CARD_BINDING_PROMO,
      enabled: true, threshold: 1000, counter: 0, config: { "promo_amount_rub" => 11 }
    )
    @a = create_mobile_customer!(phone: "+7911#{format('%07d', rand(10_000_000))}", phone_verified: true)
    @b = create_mobile_customer!(phone: "+7912#{format('%07d', rand(10_000_000))}", phone_verified: true)
  end

  teardown { Current.reset }

  test "both accounts pay and save the same physical card; each sees own token" do
    card_a = Payments::SavedCardStore.persist_from_tbank!(payment: paid_payment!(@a), payload: payload("card-a", "rebill-a"))
    card_b = Payments::SavedCardStore.persist_from_tbank!(payment: paid_payment!(@b), payload: payload("card-b", "rebill-b"))

    assert_kind_of MobilePaymentMethod, card_a
    assert_kind_of MobilePaymentMethod, card_b
    assert_equal "rebill-a", MobilePaymentMethod.primary_for(@a.id).rebill_id
    assert_equal "rebill-b", MobilePaymentMethod.primary_for(@b.id).rebill_id
    assert_equal [ card_a.id ], MobilePaymentMethod.for_customer(@a.id).pluck(:id)
    assert_equal [ card_b.id ], MobilePaymentMethod.for_customer(@b.id).pluck(:id)
  end

  test "promo is per own phone for each account sharing a card" do
    order_a = growth_order!(@a)
    Callbacks::PaymentStatusUpdater.new(payment: order_a.payments.first, new_status: "succeeded").call!
    Payments::SavedCardStore.persist_from_tbank!(payment: order_a.payments.first.reload, payload: payload("card-a", "rebill-a"))

    refute Payments::GrowthPromo.available?(@a, @tenant)
    assert Payments::GrowthPromo.available?(@b, @tenant)
    assert Payments::GrowthPromo.reserve!(customer: @b, order: growth_order!(@b, reserve: false))
  end

  test "bank notification with RebillId/CardId binds card to the payer of that order" do
    payment = paid_payment!(@b, status: :pending, final: 100)
    Payments::TbankCallbackJob.perform_now(
      "OrderId" => payment.order_id.to_s,
      "PaymentId" => payment.provider_payment_id,
      "Status" => "CONFIRMED",
      "Amount" => 10_000,
      "RebillId" => "rebill-notify-b",
      "CardId" => "card-notify-b",
      "Pan" => "430000******1234",
      "ExpDate" => "1230"
    )

    assert_equal @b.id, MobilePaymentMethod.find_by!(card_token: "rebill-notify-b").customer_id
    assert_equal 0, MobilePaymentMethod.where(customer_id: @a.id).count
  end

  test "SBP deactivation for account A does not touch account B" do
    sbp_a = MobilePaymentMethod.create!(customer_id: @a.id, payment_type: "sbp", card_token: "acc-a", is_active: true)
    sbp_b = MobilePaymentMethod.create!(customer_id: @b.id, payment_type: "sbp", card_token: "acc-b", is_active: true)

    Payments::SbpAccountTokenStore.handle_charge_outcome!(customer_id: @a.id, account_token: "acc-b", fatal: true)
    assert sbp_b.reload.is_active?, "чужой токен не деактивируется вызовом от имени A"

    Payments::SbpAccountTokenStore.handle_charge_outcome!(customer_id: @a.id, account_token: "acc-a", fatal: true)
    refute sbp_a.reload.is_active?
    assert sbp_b.reload.is_active?
  end

  test "duplicate of the same card inside one account is still impossible" do
    first = Payments::SavedCardStore.persist_from_tbank!(payment: paid_payment!(@a), payload: payload("card-dup", "rebill-1"))
    again = Payments::SavedCardStore.persist_from_tbank!(payment: paid_payment!(@a), payload: payload("card-dup", "rebill-2"))

    assert_equal first.id, again.id
    assert_equal 1, MobilePaymentMethod.where(customer_id: @a.id, is_active: true, payment_type: "card").count
    assert_raises(ActiveRecord::RecordNotUnique) do
      MobilePaymentMethod.create!(
        customer_id: @a.id, payment_type: "card", card_token: "rebill-3",
        card_hash: first.card_hash, is_active: true
      )
    end
  end

  private

  def payload(card_id, rebill)
    { "Status" => "CONFIRMED", "CardId" => card_id, "RebillId" => rebill, "Pan" => "430000******1234", "ExpDate" => "1230" }
  end

  def paid_payment!(customer, status: :succeeded, final: 100)
    order = Order.create!(
      tenant_id: @tenant.id, customer_id: customer.id, customer_name: "Guest", order_number: "",
      source: :mobile, status: status == :succeeded ? :accepted : :pending_payment,
      total_amount: final, discount_amount: 0, final_amount: final
    )
    Payment.create!(
      order_id: order.id, tenant_id: @tenant.id, amount: final, method: :card, provider: "tbank",
      status: status, provider_payment_id: "pay-#{SecureRandom.hex(4)}", provider_data: { "save_card" => true }
    )
  end

  def growth_order!(customer, reserve: true)
    order = Order.create!(
      tenant_id: @tenant.id, customer_id: customer.id, customer_name: "Guest", order_number: "",
      source: :mobile, status: :pending_payment, total_amount: 450, discount_amount: 439, final_amount: 11
    )
    Payments::GrowthPromo.reserve!(customer: customer, order: order) if reserve
    Payment.create!(
      order_id: order.id, tenant_id: @tenant.id, amount: 11, method: :card, provider: "tbank", status: :pending,
      provider_payment_id: "pay-#{SecureRandom.hex(4)}", provider_data: { "save_card" => true, "growth_promo_intent" => true }
    )
    order
  end
end
