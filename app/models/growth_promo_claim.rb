# frozen_string_literal: true

# Промо 11₽: одно право на подтверждённый телефон (phone_digest уникален во всей системе).
# reserved — заказ создан по цене промо; consumed — платёж succeeded.
class GrowthPromoClaim < ApplicationRecord
  RESERVATION_GRACE_MINUTES = 5

  enum :status, { reserved: "reserved", consumed: "consumed" }

  validates :phone_digest, :customer_id, :order_id, presence: true

  # Атомарный резерв: свободный digest, истёкший резерв или повтор для того же заказа.
  # Чужой активный резерв или consumed → nil (второй параллельный заказ промо не получает).
  def self.reserve!(phone_digest:, customer_id:, order_id:, point_id:)
    return if phone_digest.blank?

    sql = sanitize_sql_array([ <<~SQL.squish, phone_digest, customer_id, order_id, point_id, reservation_minutes ])
      INSERT INTO growth_promo_claims
        (phone_digest, customer_id, order_id, point_id, status, expires_at, created_at, updated_at)
      VALUES (?, ?, ?, ?, 'reserved', now() + make_interval(mins => ?), now(), now())
      ON CONFLICT (phone_digest) DO UPDATE
        SET customer_id = EXCLUDED.customer_id,
            order_id = EXCLUDED.order_id,
            point_id = EXCLUDED.point_id,
            expires_at = EXCLUDED.expires_at,
            updated_at = now()
        WHERE growth_promo_claims.status = 'reserved'
          AND (growth_promo_claims.expires_at < now() OR growth_promo_claims.order_id = EXCLUDED.order_id)
      RETURNING id
    SQL
    connection.select_value(sql)
  end

  # Платёж без резерва (заказ до выкатки / резерв истёк и перехвачен): consumed, если digest свободен.
  def self.insert_consumed!(phone_digest:, customer_id:, order_id:, point_id:, payment_id:)
    sql = sanitize_sql_array([ <<~SQL.squish, phone_digest, customer_id, order_id, point_id, payment_id ])
      INSERT INTO growth_promo_claims
        (phone_digest, customer_id, order_id, point_id, payment_id, status, consumed_at, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, 'consumed', now(), now(), now())
      ON CONFLICT (phone_digest) DO NOTHING
      RETURNING id
    SQL
    connection.select_value(sql)
  end

  def self.release_for_order!(order_id)
    return if order_id.blank?

    reserved.where(order_id: order_id).delete_all
  end

  def self.reservation_minutes
    Shop::PaymentConfig.redirect_due_minutes + RESERVATION_GRACE_MINUTES
  end
end
