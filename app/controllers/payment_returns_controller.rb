# frozen_string_literal: true

require "cgi"

# Редирект с SuccessURL/FailURL Т-Банка в hash-SPA витрины.
class PaymentReturnsController < ApplicationController
  def success
    redirect_to_shop shop_payment_hash("success", params[:order_id], bound: card_binding?(params[:order_id]))
  end

  def fail
    outcome = record_shop_payment_fail_return!(params[:order_id])
    # Если банк уже AUTHORIZED/CONFIRMED — ведём на success, иначе SPA abandon отменит живой платёж.
    status = outcome == :paid_at_bank ? "success" : "fail"
    redirect_to_shop shop_payment_hash(status, params[:order_id], bound: outcome == :paid_at_bank && card_binding?(params[:order_id]))
  end

  private

  # Хост берётся только из ENV TBANK_RETURN_URL (не из params): запрос может прийти на другой домен точки.
  def redirect_to_shop(url)
    redirect_to url, allow_other_host: true
  end

  # @return [:paid_at_bank, :cancelled, :ignored]
  def record_shop_payment_fail_return!(order_id)
    order = Order.find_by(id: order_id)
    return :ignored unless order&.mobile?

    unless Shop::GuestOrderReconnect.owned_by_session?(
      session,
      order: order,
      reconnect_token: params[:reconnect_token]
    )
      Rails.logger.warn(
        "[PaymentReturns] fail redirect ignored: order #{order_id} not owned by session " \
        "(ip=#{request.remote_ip})"
      )
      return :ignored
    end

    payment = order.payments.find_by(status: [ :pending, :processing ]) ||
      order.payments.order(created_at: :desc).first

    # Сверка с банком перед отменой: гость мог оплатить, но попасть на FailURL.
    if payment_paid_at_bank?(payment)
      Rails.logger.info(
        "[PaymentReturns] fail URL but bank AUTHORIZED/CONFIRMED — skip cancel order=#{order.id}"
      )
      return :paid_at_bank
    end

    return :ignored unless order.pending_payment?

    Shop::PaymentFailureJournal.record!(
      order: order,
      payment: payment,
      reason: :bank_fail_return,
      source: :customer,
      details: { trigger: "tbank_fail_url" }
    )
    :cancelled
  rescue StandardError => e
    Rails.logger.error("[PaymentReturns] fail journal error: #{e.class}: #{e.message}")
    :ignored
  end

  def payment_paid_at_bank?(payment)
    return false if payment.blank?
    return true if payment.succeeded? || payment.order&.accepted?
    return false if payment.provider_payment_id.blank?

    Payments::TbankPaymentSync.new(payment: payment).sync!
    payment.reload
    order = payment.order&.reload
    payment.succeeded? || payment.processing? || order&.accepted?
  rescue StandardError => e
    Rails.logger.warn(
      "[PaymentReturns] GetState before fail-cancel failed payment=#{payment&.id}: #{e.class}: #{e.message}"
    )
    false
  end

  def shop_payment_hash(status, order_id, bound: false)
    order = Order.find_by(id: order_id)
    base = ENV.fetch("TBANK_RETURN_URL", request.base_url).to_s.chomp("/")
    tenant_q = order ? "?tenant_id=#{order.tenant_id}" : ""
    bound_q = bound ? "&bound=1" : ""
    token_q = params[:reconnect_token].present? ? "&reconnect_token=#{CGI.escape(params[:reconnect_token])}" : ""
    "#{base}/shop#{tenant_q}#/payment-result?status=#{status}&order_id=#{CGI.escape(order_id.to_s)}#{bound_q}#{token_q}"
  end

  def card_binding?(order_id)
    order = Order.find_by(id: order_id)
    return false unless order&.mobile?

    order.payments.where(provider: "tbank").exists? || order.customer_id.present?
  end
end
