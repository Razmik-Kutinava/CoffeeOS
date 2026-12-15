# frozen_string_literal: true

module Payments
  # PaymentURL уже получен сервером от API банка. Хост не блокируем,
  # кроме ручного PAYMENT_FORM_STRICT. Новый хост — предупреждение в Sentry.
  class PaymentFormRedirect
    MAX_LENGTH = 2048
    Result = Struct.new(:status, :url, :host, :reason, :new_host, keyword_init: true)

    def self.call(url, sentry: nil)
      new(url, sentry: sentry).call
    end

    def initialize(url, sentry:)
      @raw = url.to_s.strip
      @sentry = sentry
    end

    def call
      if @raw.blank? || @raw.length > MAX_LENGTH
        return reject("invalid", nil)
      end

      host = PaymentFormHosts.host_of(@raw)
      return reject("invalid", host) if host.blank?

      seen = PaymentFormHostSeen.record!(host)
      new_host = seen.newly_recorded && !PaymentFormHosts.hosts.include?(host)

      if PaymentFormHosts.strict? && !PaymentFormHosts.hosts.include?(host)
        PaymentFormHosts.report!(
          host: host,
          reason: "host_rejected",
          component: "shopCardBankPay",
          sentry: @sentry
        )
        return Result.new(status: :reject, reason: "strict", host: host, new_host: new_host)
      end

      PaymentFormHosts.report_new!(host: host, sentry: @sentry) if new_host
      Result.new(status: :redirect, url: @raw, host: host, new_host: new_host)
    end

    private

    def reject(reason, host)
      Result.new(status: :reject, reason: reason, host: host, new_host: false)
    end
  end
end
