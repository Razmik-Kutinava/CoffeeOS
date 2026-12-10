# frozen_string_literal: true

module Payments
  # Отдельный job автоотмены pending_payment (не смешивать со StuckPaymentsCheckJob).
  # Выключатель: SHOP_PENDING_PAYMENT_EXPIRE=1
  # Dry-run по умолчанию: SHOP_PENDING_PAYMENT_EXPIRE_DRY_RUN=1 (только логи).
  class PendingPaymentExpireJob < ApplicationJob
    queue_as :default

    def perform
      unless Payments::PendingPaymentExpirer.enabled?
        Rails.logger.debug("[PendingPaymentExpireJob] disabled (SHOP_PENDING_PAYMENT_EXPIRE≠1)")
        return
      end

      results = Payments::PendingPaymentExpirer.new.call!
      return if results.empty?

      summary = results.group_by(&:action).transform_values(&:size)
      Rails.logger.warn(
        "[PendingPaymentExpireJob] processed=#{results.size} dry_run=#{Payments::PendingPaymentExpirer.dry_run?} " \
        "summary=#{summary.inspect}"
      )
    end
  end
end
