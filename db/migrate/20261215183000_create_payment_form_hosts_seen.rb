# frozen_string_literal: true

class CreatePaymentFormHostsSeen < ActiveRecord::Migration[8.1]
  def change
    # Хост формы банка один на весь эквайринг, не данные точки.
    # Колонки tenant_id нет, RLS не включаем.
    create_table :payment_form_hosts_seen, id: :uuid, default: -> { "gen_random_uuid()" } do |t|
      t.string :host, null: false
      t.datetime :first_seen_at, null: false
      t.datetime :last_seen_at, null: false
      t.integer :count, null: false, default: 0
    end
    add_index :payment_form_hosts_seen, :host, unique: true
  end
end
