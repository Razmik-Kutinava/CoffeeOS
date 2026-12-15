# frozen_string_literal: true

module Shop
  module PaymentConfig
    module_function

    TBANK_SCRIPT_URL = "https://integrationjs.tbank.ru/integration.js"
    DEFAULT_REDIRECT_DUE_MINUTES = 30

    # Публичная витрина /shop/api — только онлайн-методы; cash только через barista POS.
    ONLINE_PAYMENT_METHODS = %w[card sbp apple_pay google_pay].freeze
    CASH_ONLINE_ERROR = "cash payment not available online"

    def online_payment_method_allowed?(raw)
      ONLINE_PAYMENT_METHODS.include?(raw.to_s.downcase)
    end

    def validate_online_payment_method!(raw)
      method = raw.to_s.downcase
      raise Shop::OrderCreator::Error, CASH_ONLINE_ERROR if method == "cash"
      return if method.blank?
      return if online_payment_method_allowed?(method)

      raise Shop::OrderCreator::Error, "Unsupported payment method: #{method}"
    end

    def simulate?
      value = ActiveModel::Type::Boolean.new.cast(ENV.fetch("SHOP_SIMULATE_PAYMENT", "0"))
      if value && Rails.env.production?
        raise "SHOP_SIMULATE_PAYMENT must not be enabled in production"
      end

      value
    end

    def iframe_enabled?
      return false if simulate?

      ActiveModel::Type::Boolean.new.cast(ENV.fetch("SHOP_PAYMENT_IFRAME", "1"))
    end

    # Новая карта: полный редирект на форму банка (PaymentURL). 0 → legacy FinishAuthorize.
    def new_card_bank_form?
      ActiveModel::Type::Boolean.new.cast(ENV.fetch("SHOP_NEW_CARD_BANK_FORM", "1"))
    end

    def redirect_due_minutes
      minutes = Integer(ENV.fetch("SHOP_PAYMENT_REDIRECT_DUE_MINUTES", DEFAULT_REDIRECT_DUE_MINUTES.to_s))
      minutes.clamp(1, 90 * 24 * 60)
    rescue ArgumentError, TypeError
      DEFAULT_REDIRECT_DUE_MINUTES
    end

    def redirect_due_at(from: Time.current)
      from + redirect_due_minutes.minutes
    end

    # Т-Банк: YYYY-MM-DDTHH:MM:SS+HH:MM
    def format_redirect_due_date(time = redirect_due_at)
      time.in_time_zone(Time.zone).strftime("%Y-%m-%dT%H:%M:%S%z").sub(/(\d{2})(\d{2})\z/, '\1:\2')
    end

    def terminal_key
      ENV["TBANK_TERMINAL_KEY"].presence
    end

    # СБП есть в договоре витрины. Оплата при получении онлайн не подключена.
    def sbp_connected?
      ActiveModel::Type::Boolean.new.cast(ENV.fetch("SHOP_SBP_ENABLED", "1"))
    end

    def connected_alternatives
      methods = []
      methods << "sbp" if sbp_connected?
      methods
    end

    def client_json
      {
        simulate: simulate?,
        iframe: iframe_enabled?,
        terminal_key: terminal_key,
        integration_script_url: TBANK_SCRIPT_URL,
        new_card_bank_form: new_card_bank_form?,
        redirect_due_minutes: redirect_due_minutes
      }
    end
  end
end
