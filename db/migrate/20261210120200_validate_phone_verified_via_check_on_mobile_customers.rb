# frozen_string_literal: true

# Отдельная транзакция: VALIDATE берёт SHARE UPDATE EXCLUSIVE и не блокирует запись в mobile_customers,
# тогда как в миграции с add_column ACCESS EXCLUSIVE держался бы до конца проверки.
class ValidatePhoneVerifiedViaCheckOnMobileCustomers < ActiveRecord::Migration[8.0]
  def change
    validate_check_constraint :mobile_customers, name: "chk_mobile_customers_phone_verified_via"
  end
end
