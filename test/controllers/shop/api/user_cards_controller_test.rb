# frozen_string_literal: true

require "test_helper"

# Задача-2: amount_rub в GET /shop/api/user/cards = promo_amount_rub точки.
class Shop::Api::UserCardsControllerTest < ActionDispatch::IntegrationTest
  include TestFactories

  setup do
    @tenant = create_tenant!
    Current.tenant_id = @tenant.id
    @email = "promo-amount-#{SecureRandom.hex(3)}@example.com"
    @customer = create_mobile_customer!(email: @email)
    PointCampaignSetting.create!(
      point_id: @tenant.id,
      campaign_type: PointCampaignSetting::CAMPAIGN_CARD_BINDING_PROMO,
      enabled: true,
      threshold: 1000,
      counter: 0,
      config: { "promo_amount_rub" => 11 }
    )
  end

  teardown { Current.reset }

  def shop_headers
    { "X-Shop-Tenant" => @tenant.id.to_s }
  end

  def save_card!(customer)
    card_id = "api-card-#{SecureRandom.hex(3)}"
    MobilePaymentMethod.create!(
      customer_id: customer.id, payment_type: "card",
      card_token: "rebill-#{card_id}", bank_card_id: card_id,
      card_hash: Payments::SavedCardStore.card_hash_for(card_id),
      card_masked: "4300 **** 1111", card_expires_at: "12/30", is_active: true
    )
  end

  def cards_payload
    body = nil
    open_session do |sess|
      verify_shop_email!(tenant_id: @tenant.id, email: @email, session: sess)
      Shop::CustomerSession.set_customer_id!(sess.session, @tenant.id, @customer.id)
      sess.get "/shop/api/user/cards", headers: shop_headers, as: :json
      assert_equal 200, sess.response.status, sess.response.body
      body = JSON.parse(sess.response.body)
    end
    body
  end

  test "growth_promo.amount_rub follows promo_amount_rub=15 from point config" do
    setting = PointCampaignSetting.card_binding_promo_for(@tenant.id)
    setting.update!(config: { "promo_amount_rub" => 15 })

    open_session do |sess|
      verify_shop_email!(tenant_id: @tenant.id, email: @email, session: sess)
      Shop::CustomerSession.set_customer_id!(sess.session, @tenant.id, @customer.id)

      sess.get "/shop/api/user/cards", headers: shop_headers, as: :json

      assert_equal 200, sess.response.status, sess.response.body
      body = JSON.parse(sess.response.body)
      assert_equal 15, body.dig("growth_promo", "amount_rub")
    end
  end

  test "growth_promo.amount_rub defaults to 11 when promo_amount_rub absent" do
    setting = PointCampaignSetting.card_binding_promo_for(@tenant.id)
    setting.update!(config: {})

    open_session do |sess|
      verify_shop_email!(tenant_id: @tenant.id, email: @email, session: sess)
      Shop::CustomerSession.set_customer_id!(sess.session, @tenant.id, @customer.id)

      sess.get "/shop/api/user/cards", headers: shop_headers, as: :json

      assert_equal 200, sess.response.status, sess.response.body
      body = JSON.parse(sess.response.body)
      assert_equal PointCampaignSetting::DEFAULT_PROMO_AMOUNT_RUB, body.dig("growth_promo", "amount_rub")
    end
  end

  # Вариант А: сохранённая карта без использованного промо право не закрывает (TASK_102 снят).
  test "verified phone with saved card and unused promo: growth_promo.eligible true" do
    @customer.update!(phone_verified: true)
    save_card!(@customer)

    assert_equal true, cards_payload.dig("growth_promo", "eligible")
  end

  test "after promo used by phone: growth_promo.eligible false, also after re-login" do
    @customer.update!(phone_verified: true)
    CardBindingAttempt.record!(method_type: "card", phone: @customer.phone, point_id: @tenant.id, is_growth_event: true)

    2.times { assert_equal false, cards_payload.dig("growth_promo", "eligible") }
  end

  test "email-only verified guest: growth_promo.eligible false" do
    @customer.update!(phone: nil, email_verified: true)

    assert_equal false, cards_payload.dig("growth_promo", "eligible")
  end

  test "campaign disabled: growth_promo.eligible false even with verified phone" do
    @customer.update!(phone_verified: true)
    PointCampaignSetting.card_binding_promo_for(@tenant.id).update!(enabled: false)

    assert_equal false, cards_payload.dig("growth_promo", "eligible")
  end

  test "card with RebillId appears in cards list after save" do
    save_card!(@customer)
    body = cards_payload
    assert body["cards"].is_a?(Array)
    assert body["cards"].any? { |c| c["masked_pan"].to_s.include?("1111") || c["pan"].to_s.include?("1111") }
    assert body["cards"].none? { |c| c["card_token"].present? }, "API must not leak RebillId/card_token"
  end


  test "anonymous growth_promo.amount_rub uses tenant promo_amount_rub" do
    setting = PointCampaignSetting.card_binding_promo_for(@tenant.id)
    setting.update!(config: { "promo_amount_rub" => 15 })

    get "/shop/api/user/cards", headers: shop_headers, as: :json

    assert_response :success
    body = response.parsed_body
    assert_equal false, body.dig("growth_promo", "eligible")
    assert_equal 15, body.dig("growth_promo", "amount_rub")
  end
end
