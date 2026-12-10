# frozen_string_literal: true

module Payments
  # Автоотмена зависших pending_payment после RedirectDueDate.
  # Перед отменой всегда GetState: AUTHORIZED/CONFIRMED → settle, не cancel.
  # Cancel банка для статусов до оплаты (NEW, FORM_SHOWED, …) — soft (лог, не fatal).
  class PendingPaymentExpirer
    PRE_PAYMENT_STATUSES = %w[
      NEW
      FORM_SHOWING
      FORM_SHOWED
      3DS_CHECKING
      AUTHORIZING
      PREAUTHORIZING
    ].freeze

    Result = Struct.new(
      :payment_id,
      :action,
      :bank_status,
      :dry_run,
      :error,
      keyword_init: true
    )

    def self.enabled?
      ActiveModel::Type::Boolean.new.cast(ENV.fetch("SHOP_PENDING_PAYMENT_EXPIRE", "0"))
    end

    def self.dry_run?
      ActiveModel::Type::Boolean.new.cast(ENV.fetch("SHOP_PENDING_PAYMENT_EXPIRE_DRY_RUN", "1"))
    end

    def initialize(adapter: nil, dry_run: nil)
      @adapter = adapter
      @dry_run = dry_run.nil? ? self.class.dry_run? : dry_run
    end

    def call!(limit: 50)
      return [] unless self.class.enabled?

      expired_payments(limit).filter_map { |payment| process!(payment) }
    end

    private

    def expired_payments(limit)
      threshold = Shop::PaymentConfig.redirect_due_minutes.minutes.ago
      Payment
        .pending_or_processing
        .where(provider: "tbank")
        .where("payments.created_at < ?", threshold)
        .includes(:order)
        .limit(limit)
    end

    def process!(payment)
      order = payment.order
      return nil unless order&.pending_payment?
      # created_at не сдвигается при повторном Init — дедлайн берём из provider_data.
      return nil if redirect_due_in_future?(payment)

      provider_id = payment.provider_payment_id.to_s.presence
      if provider_id.blank?
        return expire_local!(payment, order, bank_status: nil, note: "no provider_payment_id")
      end

      state = fetch_state(provider_id)
      # Fail-closed: без ответа GetState не отменяем (риск сорвать живой платёж).
      if state.blank?
        Rails.logger.warn(
          "[PendingPaymentExpirer] skip cancel payment=#{payment.id}: GetState unavailable"
        )
        return Result.new(
          payment_id: payment.id,
          action: "skipped_getstate",
          bank_status: nil,
          dry_run: @dry_run
        )
      end

      bank_status = state["Status"].to_s.upcase

      if bank_status == "AUTHORIZED" || bank_status == "CONFIRMED"
        settle_paid!(payment, bank_status)
        return Result.new(
          payment_id: payment.id,
          action: "settled",
          bank_status: bank_status,
          dry_run: @dry_run
        )
      end

      expire_local!(payment, order, bank_status: bank_status, state: state)
    rescue StandardError => e
      Rails.logger.error(
        "[PendingPaymentExpirer] payment=#{payment.id} failed: #{e.class}: #{e.message}"
      )
      Result.new(
        payment_id: payment.id,
        action: "error",
        bank_status: nil,
        dry_run: @dry_run,
        error: "#{e.class}: #{e.message}"
      )
    end

    def redirect_due_in_future?(payment)
      due = (payment.provider_data.is_a?(Hash) ? payment.provider_data : {})["redirect_due_at"]
      return false if due.blank?

      Time.zone.parse(due.to_s) > Time.current
    rescue ArgumentError, TypeError
      false
    end

    def fetch_state(provider_id)
      adapter.get_payment_state(payment_id: provider_id)
    rescue TbankAdapter::Error => e
      Rails.logger.warn("[PendingPaymentExpirer] GetState #{provider_id}: #{e.message}")
      nil
    end

    def settle_paid!(payment, bank_status)
      if @dry_run
        Rails.logger.info(
          "[PendingPaymentExpirer] dry-run settle payment=#{payment.id} status=#{bank_status}"
        )
        return
      end

      Payments::TbankPaymentSync.new(payment: payment, adapter: adapter).sync!
    end

    def expire_local!(payment, order, bank_status:, state: nil, note: nil)
      if @dry_run
        Rails.logger.info(
          "[PendingPaymentExpirer] dry-run cancel payment=#{payment.id} order=#{order.id} " \
          "bank_status=#{bank_status || 'n/a'} #{note}"
        )
        return Result.new(
          payment_id: payment.id,
          action: "would_cancel",
          bank_status: bank_status,
          dry_run: true
        )
      end

      cancel_at_bank_soft!(payment, bank_status: bank_status, state: state)

      Shop::PaymentFailureJournal.record!(
        order: order,
        payment: payment,
        reason: :pending_expired,
        source: :system,
        details: {
          trigger: "pending_payment_expirer",
          bank_status: bank_status,
          note: note
        }.compact
      )

      Result.new(
        payment_id: payment.id,
        action: "cancelled",
        bank_status: bank_status,
        dry_run: false
      )
    end

    def cancel_at_bank_soft!(payment, bank_status:, state:)
      provider_id = payment.provider_payment_id.to_s.presence
      return if provider_id.blank?

      adapter.cancel_payment(payment_id: provider_id)
    rescue TbankAdapter::ApiError => e
      status = bank_status.presence || state&.dig("Status").to_s.upcase
      if PRE_PAYMENT_STATUSES.include?(status) || status.blank?
        Rails.logger.info(
          "[PendingPaymentExpirer] Cancel soft-fail payment=#{payment.id} " \
          "bank_status=#{status || 'n/a'} code=#{e.error_code}: #{e.message}"
        )
      else
        Rails.logger.warn(
          "[PendingPaymentExpirer] Cancel failed payment=#{payment.id} " \
          "bank_status=#{status} code=#{e.error_code}: #{e.message}"
        )
      end
    rescue TbankAdapter::Error => e
      Rails.logger.warn(
        "[PendingPaymentExpirer] Cancel error payment=#{payment.id}: #{e.class}: #{e.message}"
      )
    end

    def adapter
      @adapter ||= TbankAdapter.new
    end
  end
end
