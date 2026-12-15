# frozen_string_literal: true

module Payments
  # Единственное чтение PAYMENT_FORM_ALLOWED_HOSTS.
  # Точные хосты, без масок. Пустое значение = DEFAULT_HOSTS.
  # Заданное значение заменяет список целиком.
  module PaymentFormHosts
    ENV_KEY = "PAYMENT_FORM_ALLOWED_HOSTS"

    # Хосты, которые форма уже отдавала или которые пропускал прежний список.
    # pay.tbank-online.com — текущая форма; остальные — чтобы текущая оплата не оборвалась.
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
    COMPONENTS = %w[shopCardBankPay tbankPayment].freeze
    SENTRY_MESSAGE = "Payment form unavailable"

    module_function

    def hosts
      parsed = parse(ENV[ENV_KEY])
      (parsed.empty? ? DEFAULT_HOSTS : parsed).freeze
    end

    def csp_origins
      hosts.map { |host| "https://#{host}" }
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
      safe_host = sanitize_host(host)
      safe_reason = REASONS.include?(reason.to_s) ? reason.to_s : "host_rejected"
      safe_component = COMPONENTS.include?(component.to_s) ? component.to_s : "shopCardBankPay"

      Rails.logger.warn(
        "[PaymentForm] #{safe_reason} component=#{safe_component} host=#{safe_host}"
      )

      sink = sentry
      if sink.nil? && defined?(Sentry) && Sentry.respond_to?(:initialized?) && Sentry.initialized?
        sink = Sentry
      end
      return unless sink

      sink.capture_message(
        SENTRY_MESSAGE,
        level: :error,
        tags: { component: safe_component, host: safe_host },
        extra: { reason: safe_reason },
        fingerprint: [ "payment-form-unavailable", safe_component, safe_host ]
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
    private_class_method :parse, :normalize_token, :sanitize_host
  end
end
