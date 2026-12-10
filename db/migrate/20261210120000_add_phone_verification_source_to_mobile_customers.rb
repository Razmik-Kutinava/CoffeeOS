# frozen_string_literal: true

# Промо 11₽ по подтверждённому телефону: когда и каким способом подтверждён номер.
# Уже подтверждённым клиентам значения не выдумываем — остаются NULL (без бэкфилла).
class AddPhoneVerificationSourceToMobileCustomers < ActiveRecord::Migration[8.0]
  def change
    add_column :mobile_customers, :phone_verified_at, :datetime
    add_column :mobile_customers, :phone_verified_via, :string, limit: 16
    add_check_constraint :mobile_customers,
                         "phone_verified_via IS NULL OR phone_verified_via IN ('callcheck', 'sms')",
                         name: "chk_mobile_customers_phone_verified_via",
                         validate: false
  end
end
