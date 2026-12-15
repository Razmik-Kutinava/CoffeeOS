# frozen_string_literal: true

module Payments
  # Встроенный список плюс PAYMENT_FORM_EXTRA_HOSTS.
  # Extra добавляется, а не заменяет список: опечатка не гасит оплату.
  # PAYMENT_FORM_STRICT=true блокирует незнакомый хост. По умолчанию выключен.
  module PaymentFormHosts
    EXTRA_ENV_KEY = "PAYMENT_FORM_EXTRA_HOSTS"
    ENV_KEY = EXTRA_ENV_KEY

    DEFAULT_HOSTS = %w[
      pay.tbank-online.com
      pay.tbank.ru
      securepay.tinkoff.ru
      www.tbank.ru
      tcsbank.ru
      tbank-online.com
    ].freeze

    HOST_RE = /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+\z/
    REASONS = %w[host_rejected form_load_failed].freeze
    COMPONENTS = %w[shopCardBankPay tbankPayment paymentFormCanary].freeze
    SENTRY_MESSAGE = "Payment form unavailable"
    NEW_HOST_MESSAGE = "New payment form host"

    module_function

    def hosts
      (DEFAULT_HOSTS + parse(ENV[EXTRA_ENV_KEY])).uniq.freeze
    end

    # Форма открывается полным переходом, не в iframe. В CSP эти хосты не добавляем.
    def csp_origins
      []
    end

    def strict?
      ActiveModel::Type::Boolean.new.cast(ENV["PAYMENT_FORM_STRICT"])
    end

    def allowed?(url)
      host = host_of(url)
      !host.nil? && hosts.include?(host)
    end

    def host_of(url)
      uri = URI.parse(url.to_s.strip)
      return nil unless uri.is_a?(URI::HTTPS)
      return nil if uri.userinfo.present?

      host = uri.host.to_s.downcase
      return nil if host.blank? || host.include?("..")
      return nil unless HOST_RE.match?(host)

      host
    rescue URI::InvalidURIError
      nil
    end

    def report!(host:, reason:, component:, sentry: nil)
      safe_reason = REASONS.include?(reason.to_s) ? reason.to_s : "host_rejected"
      capture(
        SENTRY_MESSAGE,
        host: host,
        reason: safe_reason,
        component: component,
        sentry: sentry,
        level: :error,
        fingerprint_prefix: "payment-form-unavailable"
      )
    end

    def report_new!(host:, sentry: nil)
      capture(
        NEW_HOST_MESSAGE,
        host: host,
        reason: "new_host",
        component: "shopCardBankPay",
        sentry: sentry,
        level: :warning,
        fingerprint_prefix: "new-payment-form-host"
      )
    end

    def capture(message, host:, reason:, component:, sentry:, level:, fingerprint_prefix:)
      safe_host = sanitize_host(host)
      safe_reason = reason.to_s
      safe_component = COMPONENTS.include?(component.to_s) ? component.to_s : "shopCardBankPay"
      Rails.logger.warn("[PaymentForm] #{message} component=#{safe_component} host=#{safe_host}")

      sink = sentry
      if sink.nil? && defined?(Sentry) && Sentry.respond_to?(:initialized?) && Sentry.initialized?
        sink = Sentry
      end
      return unless sink

      sink.capture_message(
        message,
        level: level,
        tags: { component: safe_component, host: safe_host },
        extra: { reason: safe_reason },
        fingerprint: [ fingerprint_prefix, safe_component, safe_host ]
      )
    rescue StandardError => e
      Rails.logger.warn("[PaymentForm] sentry report failed: #{e.class}")
    end

    def parse(raw)
      raw.to_s.split(",").filter_map { |token| normalize_token(token) }.uniq
    end

    def normalize_token(token)
      host = token.to_s.strip.downcase
      host = host.sub(%r{\Ahttps?://}i, "")
      host = host.sub(%r{[/?#].*\z}, "")
      host = host.sub(/:\d+\z/, "")
      host = host.delete_suffix(".")
      return nil if host.blank? || host.include?("*")
      return nil unless HOST_RE.match?(host)

      host
    end

    def sanitize_host(host)
      normalized = normalize_token(host)
      normalized.presence || "unknown"
    end
    private_class_method :parse, :normalize_token, :sanitize_host, :capture
  end
end
