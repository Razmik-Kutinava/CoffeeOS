# frozen_string_literal: true

module Payments
  # #75 / Вариант А: промо 11₽ — одно на подтверждённый телефон во всей системе.
  # Карта/СБП промо не ограничивают. Резерв при создании заказа, «съедание» при succeeded.
  # Сумма: point_campaign_settings.config["promo_amount_rub"], иначе DEFAULT_PROMO_AMOUNT_RUB.
  class GrowthPromo
    AMOUNT_RUB = PointCampaignSetting::DEFAULT_PROMO_AMOUNT_RUB

    def self.eligible?(tenant:, customer:, bind_requested:)
      return false unless ActiveModel::Type::Boolean.new.cast(bind_requested)

      available?(customer, tenant)
    end

    # Патч 1 22.09.2026: читаемый фасад «11₽ доступно на точке» для SubscriptionOfferEligibility и др.
    def self.available?(customer, point)
      return false if customer.blank? || point.blank?
      return false unless phone_verified?(customer)
      return false unless point_allows_promo?(point)
      return false if used_by?(customer)

      true
    end

    def self.phone_verified?(customer)
      customer.phone.present? && customer.phone_verified? && !customer.recycled_risk?
    end

    def self.used_by?(customer)
      digest = CardBindingAttempt.phone_digest_for(customer.phone)
      return true if digest.present? && GrowthPromoClaim.consumed.exists?(phone_digest: digest)

      CardBindingAttempt.promo_used_for?(phone_digest: digest, account_id: customer.id)
    end

    # Суммы заказа с учётом chk_order_amounts: final = total_amount - discount_amount.
    # Промо = скидка до promo_amount (не доплата): если cart ≤ promo — без growth.
    def self.price!(subtotal:, discount:, tenant:, customer:, bind_requested:)
      sub = BigDecimal(subtotal.to_s)
      disc = BigDecimal(discount.to_s)
      cart = (sub - disc).round(2)
      promo = promo_amount_rub(tenant).to_d

      if cart > promo && eligible?(tenant: tenant, customer: customer, bind_requested: bind_requested)
        {
          final_amount: promo,
          discount_amount: (sub - promo).round(2),
          growth_intent: true,
          cart_total_before: cart
        }
      else
        {
          final_amount: cart,
          discount_amount: disc,
          growth_intent: false,
          cart_total_before: cart
        }
      end
    end

    def self.charge_amount(cart_total:, tenant:, customer:, bind_requested:)
      total = cart_total.to_d
      return total unless eligible?(tenant: tenant, customer: customer, bind_requested: bind_requested)

      [ total, promo_amount_rub(tenant).to_d ].min
    end

    # Единый источник промо-суммы для price! / charge_amount / API amount_rub.
    # Не ниже минимального платежа банка.
    def self.promo_amount_rub(tenant)
      setting = PointCampaignSetting.card_binding_promo_for(tenant&.id)
      raw = setting&.config.is_a?(Hash) ? setting.config["promo_amount_rub"] : nil
      return AMOUNT_RUB if raw.nil? || raw == ""

      [ Integer(raw), Payments::AmountLimits::MIN_CHARGE_RUB ].max
    rescue ArgumentError, TypeError
      AMOUNT_RUB
    end

    # Вызывать в транзакции создания заказа с ценой промо. false → заказ по обычной цене.
    def self.reserve!(customer:, order:)
      digest = CardBindingAttempt.phone_digest_for(customer&.phone)
      return false if digest.blank?

      release_cancelled_holder!(digest, order)
      GrowthPromoClaim.reserve!(
        phone_digest: digest,
        customer_id: customer.id,
        order_id: order.id,
        point_id: order.tenant_id
      ).present?
    end

    def self.release!(order)
      GrowthPromoClaim.release_for_order!(order&.id)
    end

    # Callbacks::PaymentStatusUpdater: переход в succeeded. Привязка карты/СБП не требуется.
    def self.consume_on_success!(payment:)
      return if payment.blank?

      data = payment.provider_data
      data = {} unless data.is_a?(Hash)
      return unless ActiveModel::Type::Boolean.new.cast(data["growth_promo_intent"])

      order = payment.order
      return if order.blank?

      claim = GrowthPromoClaim.find_by(order_id: order.id)
      return if claim&.consumed?

      digest = claim&.phone_digest || CardBindingAttempt.phone_digest_for(order.customer&.phone)
      if digest.blank?
        Rails.logger.warn({ event: "growth_promo.consume_without_phone", order_id: order.id }.to_json)
        return
      end

      # Условный UPDATE: резерв мог быть перехвачен другим заказом между find_by и этой строкой.
      now = Time.current
      claimed = claim.present? && GrowthPromoClaim.reserved.where(id: claim.id, order_id: order.id)
        .update_all(status: "consumed", consumed_at: now, payment_id: payment.id, expires_at: nil, updated_at: now) == 1
      unless claimed
        inserted = GrowthPromoClaim.insert_consumed!(
          phone_digest: digest,
          customer_id: order.customer_id,
          order_id: order.id,
          point_id: order.tenant_id,
          payment_id: payment.id
        )
        report_double_consumption!(order: order, payment: payment, phone_digest: digest) unless inserted
      end

      CardBindingAttempt.record!(
        method_type: payment.sbp? ? "sbp" : "card",
        phone_digest: digest,
        account_id: order.customer_id,
        point_id: order.tenant_id,
        result: "ok",
        is_growth_event: true
      )
      PointCampaignSetting.card_binding_promo_for(order.tenant_id)&.refresh_counter!
    end

    # Поздняя оплата после перехвата истёкшего резерва: скидка уже выдана второй раз — только алерт.
    def self.report_double_consumption!(order:, payment:, phone_digest:)
      context = { order_id: order.id, payment_id: payment.id, phone_digest: phone_digest }
      Rails.logger.warn({ event: "growth_promo.double_consumption" }.merge(context).to_json)
      Rails.error.report(
        StandardError.new("growth promo consumed twice for one phone"),
        handled: true,
        severity: :warning,
        context: context
      )
    end
    private_class_method :report_double_consumption!

    # Отмена заказа идёт и мимо OrderCreator (банк отклонил, гость отменил) — резерв такого заказа свободен.
    # Заказ другой точки скрыт RLS: его резерв не трогаем, ждём expires_at.
    def self.release_cancelled_holder!(phone_digest, order)
      holder_id = GrowthPromoClaim.reserved.where(phone_digest: phone_digest).where.not(order_id: order.id).pick(:order_id)
      return if holder_id.blank?
      return unless Order.where(id: holder_id, status: :cancelled).exists?

      GrowthPromoClaim.release_for_order!(holder_id)
    end
    private_class_method :release_cancelled_holder!

    # #76: промо только при enabled campaign и counter < threshold (агрегат по point_id).
    def self.point_allows_promo?(tenant)
      return false if tenant.blank?

      setting = PointCampaignSetting.card_binding_promo_for(tenant.id)
      return false unless setting&.enabled?

      count = CardBindingAttempt.growth_count_for_point(tenant.id)
      setting.update_column(:counter, count) if setting.counter != count
      count < setting.threshold.to_i
    end
    private_class_method :point_allows_promo?
  end
end
