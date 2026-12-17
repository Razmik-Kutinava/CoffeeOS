# frozen_string_literal: true

module Payments
  # Клиентский след оплаты до/вокруг POST /orders. Без PII и без БД.
  # Только whitelist stage/reason/ua_class; лишние поля игнорируются.
  module PayAttempts
    STAGES = %w[tap gate_blocked request_sent response redirect].freeze
    REASONS = %w[
      ok
      error
      not_identity_ready
      shop_closed
      submitting
      fsm_busy
      cards_loading
      no_selection
    ].freeze
    UA_CLASSES = %w[android ios desktop other].freeze
    BUNDLE_MAX = 64
    BUNDLE_RE = /\A[A-Za-z0-9._-]{1,64}\z/
    SENTRY_MESSAGE = "checkout_pay_attempt"

    module_function

    # @return [Boolean] true если ушли в Sentry
    def report!(stage:, reason: nil, http_status: nil, bundle: nil, ua_class: nil, inapp: nil, sentry: nil)
      safe_stage = stage.to_s.strip
      return false unless STAGES.include?(safe_stage)

      safe_reason = reason.nil? || reason.to_s.strip.empty? ? nil : reason.to_s.strip
      return false if safe_reason && !REASONS.include?(safe_reason)

      safe_http = sanitize_http_status(http_status)
      safe_bundle = sanitize_bundle(bundle)
      safe_ua = sanitize_ua_class(ua_class)
      safe_inapp = sanitize_inapp(inapp)

      payload = {
        stage: safe_stage,
        reason: safe_reason,
        http_status: safe_http,
        bundle: safe_bundle,
        ua_class: safe_ua,
        inapp: safe_inapp
      }.compact

      Rails.logger.warn(
        "[PayAttempt] #{SENTRY_MESSAGE} " \
        "stage=#{safe_stage} reason=#{safe_reason || '-'} " \
        "http_status=#{safe_http || '-'} bundle=#{safe_bundle || '-'} " \
        "ua_class=#{safe_ua || '-'} inapp=#{safe_inapp.nil? ? '-' : safe_inapp}"
      )

      sink = sentry
      if sink.nil? && defined?(Sentry) && Sentry.respond_to?(:initialized?) && Sentry.initialized?
        sink = Sentry
      end
      return false unless sink

      tags = {
        pay_attempt_stage: safe_stage,
        pay_gate_reason: safe_reason,
        pay_attempt_ua: safe_ua,
        pay_attempt_bundle: safe_bundle
      }.compact

      sink.capture_message(
        SENTRY_MESSAGE,
        level: safe_stage == "gate_blocked" ? :warning : :info,
        tags: tags,
        extra: payload,
        fingerprint: [ "checkout-pay-attempt", safe_stage, safe_reason || "none" ]
      )
      true
    rescue StandardError => e
      Rails.logger.warn("[PayAttempt] sentry report failed: #{e.class}")
      false
    end

    def sanitize_http_status(value)
      return nil if value.nil? || value.to_s.strip.empty?

      n = Integer(value)
      return nil unless n.between?(100, 599)

      n
    rescue ArgumentError, TypeError
      nil
    end

    def sanitize_bundle(value)
      raw = value.to_s.strip.slice(0, BUNDLE_MAX)
      return nil if raw.blank?
      return nil unless BUNDLE_RE.match?(raw)

      raw
    end

    def sanitize_ua_class(value)
      raw = value.to_s.strip.downcase
      UA_CLASSES.include?(raw) ? raw : nil
    end

    def sanitize_inapp(value)
      case value
      when true, false then value
      when "true", "1", "yes" then true
      when "false", "0", "no" then false
      else nil
      end
    end
    private_class_method :sanitize_http_status, :sanitize_bundle, :sanitize_ua_class, :sanitize_inapp
  end
end
