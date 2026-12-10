# frozen_string_literal: true

module Payments
  # Обрабатывает webhook от Т-Банка асинхронно.
  # Контроллер только проверяет подпись + idempotency + enqueue — быстро возвращает 200 Т-Банку.
  # Этот джоб делает реальную работу с retry.
  class TbankCallbackJob < ApplicationJob
    queue_as :critical

    class AmountMismatchError < StandardError; end

    retry_on StandardError, wait: :polynomially_longer, attempts: 5
    discard_on Callbacks::PaymentStatusUpdater::InvalidStatusError
    discard_on AmountMismatchError do |_job, error|
      raise error
    end

    def perform(payload)
      payload = payload.stringify_keys
      tbank_payment_id = payload["PaymentId"].to_s
      tbank_status     = payload["Status"].to_s
      order_id         = payload["OrderId"].to_s

      our_status = Payments::TbankAdapter.map_status(tbank_status)
      bind_only = our_status.blank? && (
        payload["RebillId"].to_s.present? || payload["CardId"].to_s.present?
      )
      return unless our_status || bind_only

      payment = Payment
        .joins(:order)
        .where(orders: { id: order_id })
        .where(provider_payment_id: tbank_payment_id)
        .first

      payment ||= Payment
        .joins(:order)
        .where(orders: { id: order_id }, provider: "tbank", status: :pending)
        .where(provider_payment_id: [ nil, "" ])
        .order(created_at: :desc)
        .first

      unless payment
        Rails.logger.warn("[TbankCallbackJob] Payment not found, OrderId=#{order_id}, PaymentId=#{tbank_payment_id}")
        return
      end

      order = payment.order
      return unless order

      with_order_tenant!(order) do
        if our_status == "succeeded" && !Payments::TbankAdapter.notification_amount_matches?(payment, payload)
          Rails.logger.error(
            "[TbankCallbackJob] amount mismatch OrderId=#{order_id} PaymentId=#{tbank_payment_id} " \
            "payload_amount=#{payload['Amount']} payment=#{payment.amount} order_final=#{order.final_amount}"
          )
          raise AmountMismatchError,
                "amount mismatch OrderId=#{order_id} PaymentId=#{tbank_payment_id}"
        end

        if our_status
          Callbacks::PaymentStatusUpdater.new(
            payment:             payment,
            new_status:          our_status,
            provider_data:       payload.except("Token", "Password"),
            provider_payment_id: tbank_payment_id,
            note:                "Т-Банк: #{tbank_status}"
          ).call!
        else
          merge_bind_payload!(payment, payload, tbank_payment_id)
        end

        payment = payment.reload
        maybe_persist_saved_card!(payment, payload, tbank_status)

        if tbank_status.to_s.upcase == "CONFIRMED" && payload["RequestKey"].to_s.present?
          begin
            Payments::SbpAccountTokenFromWebhook.new.call!(payment: payment, payload: payload)
          rescue StandardError => e
            Rails.logger.error("[TbankCallbackJob] SBP AccountToken persist failed: #{e.class}: #{e.message}")
            raise
          end
        end

        Rails.logger.info(
          "[TbankCallbackJob] Processed OrderId=#{order_id}, status=#{tbank_status}" \
          "#{our_status ? "→#{our_status}" : " (bind-only)"}"
        )
      end
    end

    private

    def merge_bind_payload!(payment, payload, tbank_payment_id)
      data = (payment.provider_data.is_a?(Hash) ? payment.provider_data.deep_dup : {})
      save_card = data["save_card"]
      merged = data.merge(payload.except("Token", "Password"))
      merged["save_card"] = save_card unless save_card.nil?
      attrs = { provider_data: merged }
      attrs[:provider_payment_id] = tbank_payment_id if tbank_payment_id.present? && payment.provider_payment_id.blank?
      payment.update_columns(attrs)
    end

    def maybe_persist_saved_card!(payment, payload, tbank_status)
      rebill = payload["RebillId"].to_s.presence
      status_up = tbank_status.to_s.upcase
      allowed = Payments::SavedCardStore.allowed_for?(payment)

      if rebill.present?
        unless allowed
          Rails.logger.info("[TbankCallbackJob] skip UserCards: save_card=false OrderId=#{payment.order_id}")
          return
        end

        # Карту пишем только после успешной оплаты: CONFIRMED в payload или payment уже succeeded.
        # Не подставляем CONFIRMED для bind-only notify на неоплаченном платеже.
        unless status_up == "CONFIRMED" || payment.status.to_s == "succeeded"
          Rails.logger.info(
            "[TbankCallbackJob] skip UserCards: payment not succeeded yet " \
            "OrderId=#{payment.order_id} status=#{status_up.presence || 'blank'}"
          )
          merge_bind_payload!(payment, payload, payload["PaymentId"].to_s)
          return
        end

        begin
          Payments::SavedCardStore.persist_from_tbank!(
            payment: payment,
            payload: payload.merge("Status" => "CONFIRMED")
          )
        rescue StandardError => e
          Rails.logger.error("[TbankCallbackJob] UserCards persist failed: #{e.class}: #{e.message}")
        end
        return
      end

      # CONFIRMED без RebillId — дожим GetState (как раньше).
      return unless status_up == "CONFIRMED"
      return unless allowed

      Payments::TbankPaymentSync.new(payment: payment).sync_for_rebill!
    end
  end
end
