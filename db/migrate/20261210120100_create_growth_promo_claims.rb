# frozen_string_literal: true

# Промо 11₽: одно право на подтверждённый телефон во всей системе.
# reserved — заказ создан по цене промо (истекает после окна оплаты); consumed — платёж succeeded.
# Глобальная таблица без RLS (как card_binding_attempts): телефон — сквозной ключ между точками.
class CreateGrowthPromoClaims < ActiveRecord::Migration[8.0]
  def change
    create_table :growth_promo_claims, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.string :phone_digest, limit: 64, null: false
      t.uuid :customer_id, null: false
      t.uuid :order_id, null: false
      t.uuid :point_id
      t.uuid :payment_id
      t.string :status, limit: 16, null: false, default: "reserved"
      t.datetime :expires_at
      t.datetime :consumed_at
      t.timestamps null: false
    end

    add_index :growth_promo_claims, :phone_digest, unique: true, name: "idx_growth_promo_claims_phone_digest"
    add_index :growth_promo_claims, :order_id, name: "idx_growth_promo_claims_order_id"
    add_check_constraint :growth_promo_claims,
                         "status IN ('reserved', 'consumed')",
                         name: "chk_growth_promo_claims_status"
  end
end
