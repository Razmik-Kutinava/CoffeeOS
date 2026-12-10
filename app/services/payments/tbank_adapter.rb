# frozen_string_literal: true

module Payments
  # Адаптер интернет-эквайринга Т-Банк (API v2).
  # Docs: https://www.tbank.ru/kassa/dev/payments/
  #
  # ENV:
  #   TBANK_TERMINAL_KEY  — TerminalKey (тест: 1719235292292DEMO, прод: 1719235292309)
  #   TBANK_PASSWORD      — Password терминала
  #   TBANK_RETURN_URL    — базовый URL приложения для SuccessURL/FailURL
  class TbankAdapter
    class Error < StandardError; end
    class ApiError < Error
      attr_reader :error_code, :api_message
      def initialize(error_code:, message:)
        @error_code = error_code
        @api_message = message
        super("Т-Банк API error #{error_code}: #{message}")
      end
    end

    BASE_URL = "https://securepay.tinkoff.ru/v2"

    # Circuit Breaker — SolidCache (read/write, без increment)
    CB_FAILURES_KEY  = "tbank:cb:failures"
    CB_OPEN_KEY      = "tbank:cb:open"
    CB_THRESHOLD     = 5   # ошибок подряд перед открытием
    CB_OPEN_TTL      = 60  # секунд в открытом состоянии

    # Статусы Т-Банка → наши статусы Payment
    TBANK_STATUS_MAP = {
      "CONFIRMED"        => "succeeded",
      "AUTHORIZED"       => "processing",
      "REJECTED"         => "failed",
      "REVERSED"         => "failed",
      "CANCELED"         => "failed",
      "DEADLINE_EXPIRED" => "failed",
      "AUTH_FAIL"        => "failed",
      "REFUNDED"         => "refunded",
      "PARTIAL_REFUNDED" => "partially_refunded"
    }.freeze

    # Инициализирует платёж в Т-Банке.
    # recurrent + customer_key — привязка карты (RebillId в webhook).
    # receipt — опциональный объект 54-ФЗ (вложенный; в Token не входит).
    # redirect_due_date — срок жизни формы (YYYY-MM-DDTHH:MM:SS±HH:MM); в Token входит.
    # Возвращает { payment_url:, provider_payment_id: }
    def init_payment(order:, return_base_url:, notification_url:, customer_key: nil, recurrent: false, receipt: nil, pay_type: nil, data: nil, redirect_due_date: nil)
      if Payments::AmountLimits.below_minimum?(order.final_amount)
        raise Error, "Минимальная сумма оплаты — #{Payments::AmountLimits::MIN_CHARGE_RUB} ₽"
      end
      amount_kopecks = (order.final_amount * 100).to_i
      return_query = shop_return_query(order)

      payload = {
        "TerminalKey"    => terminal_key,
        "Amount"         => amount_kopecks,
        "OrderId"        => order.id.to_s,
        "Description"    => "Заказ ##{order.id}",
        "SuccessURL"     => "#{return_base_url}/payment/success?#{return_query}",
        "FailURL"        => "#{return_base_url}/payment/fail?#{return_query}",
        "NotificationURL" => notification_url
      }
      payload["CustomerKey"] = customer_key.to_s if customer_key.present?
      payload["Recurrent"] = "Y" if recurrent
      payload["PayType"] = pay_type.to_s if pay_type.present?
      payload["RedirectDueDate"] = redirect_due_date.to_s if redirect_due_date.present?
      payload["Receipt"] = receipt if receipt.present?
      payload["DATA"] = data if data.is_a?(Hash) && data.present?
      payload["Token"] = build_token(payload)

      response = with_circuit_breaker { post_json("#{BASE_URL}/Init", payload) }
      unless response.is_a?(Hash)
        raise Error, "Некорректный ответ Т-Банка"
      end
      raise ApiError.new(
        error_code: response["ErrorCode"],
        message: [ response["Message"], response["Details"] ].compact_blank.join(" — ")
      ) unless response["Success"]

      {
        payment_url: response["PaymentURL"],
        provider_payment_id: response["PaymentId"].to_s
      }
    end

    # Статус платежа в Т-Банке (GetState) — для finalize после 3DS, если webhook опоздал.
    def get_payment_state(payment_id:)
      payload = {
        "TerminalKey" => terminal_key,
        "PaymentId"   => payment_id.to_s
      }
      payload["Token"] = build_token(payload)

      response = with_circuit_breaker { post_json("#{BASE_URL}/GetState", payload) }
      unless response.is_a?(Hash)
        raise Error, "Некорректный ответ Т-Банка (GetState)"
      end
      raise ApiError.new(
        error_code: response["ErrorCode"],
        message: [ response["Message"], response["Details"] ].compact_blank.join(" — ")
      ) unless response["Success"]

      response
    end

    # Списание по PaymentId после AUTHORIZED (двухстадийная оплата).
    def confirm_payment(payment_id:)
      payload = {
        "TerminalKey" => terminal_key,
        "PaymentId"   => payment_id.to_s
      }
      payload["Token"] = build_token(payload)

      response = with_circuit_breaker { post_json("#{BASE_URL}/Confirm", payload) }
      unless response.is_a?(Hash)
        raise Error, "Некорректный ответ Т-Банка (Confirm)"
      end

      raise ApiError.new(
        error_code: response["ErrorCode"],
        message: [ response["Message"], response["Details"] ].compact_blank.join(" — ")
      ) unless response["Success"]

      response
    end

    # Полный возврат по PaymentId (Cancel). Receipt не передаём — Т-Банк формирует чек сам (#40).
    def cancel_payment(payment_id:)
      payload = {
        "TerminalKey" => terminal_key,
        "PaymentId"   => payment_id.to_s
      }
      payload["Token"] = build_token(payload)

      response = with_circuit_breaker { post_json("#{BASE_URL}/Cancel", payload) }
      unless response.is_a?(Hash)
        raise Error, "Некорректный ответ Т-Банка (Cancel)"
      end

      raise ApiError.new(
        error_code: response["ErrorCode"],
        message: [ response["Message"], response["Details"] ].compact_blank.join(" — ")
      ) unless response["Success"]

      response
    end

    # Рекуррент: Init → Charge по RebillId (Шаг 4 ТЗ).
    def charge_recurrent(order:, rebill_id:, return_base_url:, notification_url:, customer_key: nil)
      receipt = TbankReceiptBuilder.for_order!(order)
      init_result = init_payment(
        order: order,
        return_base_url: return_base_url,
        notification_url: notification_url,
        customer_key: customer_key,
        recurrent: false,
        receipt: receipt
      )

      charge_response = charge(
        payment_id: init_result[:provider_payment_id],
        rebill_id: rebill_id
      )
      result = TbankPaymentResult.new(charge_response)
      unless result.success?
        raise ApiError.new(error_code: result.error_code, message: result.message)
      end

      init_result.merge(
        charged: true,
        charge_response: charge_response,
        status: result.status,
        three_ds: result.three_ds?
      )
    end

    # Списание по RebillId после Init.
    def charge(payment_id:, rebill_id:)
      charge_payload = {
        "TerminalKey" => terminal_key,
        "PaymentId"   => payment_id.to_s,
        "RebillId"    => rebill_id.to_s
      }
      charge_payload["Token"] = build_token(charge_payload)

      response = with_circuit_breaker { post_json("#{BASE_URL}/Charge", charge_payload) }
      unless response.is_a?(Hash)
        raise Error, "Некорректный ответ Т-Банка (Charge)"
      end
      response
    end

    # nonPCI: зашифрованный CardData после Init (Шаг 2 ТЗ).
    def finish_authorize(payment_id:, card_data:)
      payload = {
        "TerminalKey" => terminal_key,
        "PaymentId"   => payment_id.to_s,
        "CardData"    => card_data.to_s
      }
      payload["Token"] = build_token(payload)

      response = with_circuit_breaker { post_json("#{BASE_URL}/FinishAuthorize", payload) }
      unless response.is_a?(Hash)
        raise Error, "Некорректный ответ Т-Банка (FinishAuthorize)"
      end
      response
    end

    # Верифицирует webhook от Т-Банка.
    # Принимает params (Hash со строковыми ключами).
    # Возвращает true/false.
    def self.verify_notification(params)
      received_token = params["Token"].to_s
      return false if received_token.blank?

      expected = new.build_token(params.except("Token"))
      ActiveSupport::SecurityUtils.secure_compare(expected, received_token)
    end

    # Переводит статус Т-Банка в наш статус Payment.
    def self.map_status(tbank_status)
      TBANK_STATUS_MAP[tbank_status.to_s.upcase]
    end

    # Webhook/GetState Amount — копейки. Пустой Amount на CONFIRMED/succeeded — mismatch.
    def self.notification_amount_matches?(payment, payload)
      raw = payload["Amount"]
      return false if raw.blank?

      callback_kopecks = raw.to_i
      expected_payment_kopecks = (BigDecimal(payment.amount.to_s) * 100).to_i
      expected_order_kopecks = (BigDecimal(payment.order.final_amount.to_s) * 100).to_i

      callback_kopecks == expected_payment_kopecks || callback_kopecks == expected_order_kopecks
    end

    # Публичный метод для использования в верификации (в т.ч. из self-методов).
    # Вложенные объекты (Receipt, DATA, …) в расчёт Token не входят — канон Т-Кассы.
    def build_token(params)
      values = params
        .merge("Password" => password)
        .reject { |k, v| k.to_s == "Token" || v.is_a?(Hash) || v.is_a?(Array) }
        .sort_by { |k, _| k.to_s }
        .map { |_, v| v.to_s }
        .join
      Digest::SHA256.hexdigest(values)
    end

    private

    def shop_return_query(order)
      base = "order_id=#{order.id}"
      return base unless order.respond_to?(:customer_id) && order.respond_to?(:tenant_id)

      token = CGI.escape(Shop::GuestOrderReconnect.token_for(order))
      "#{base}&reconnect_token=#{token}"
    end

    def with_circuit_breaker
      if Payments::CacheCounter.present?(CB_OPEN_KEY)
        raise Error, "Т-Банк временно недоступен (circuit open). Попробуйте позже."
      end

      result = yield
      Payments::CacheCounter.delete(CB_FAILURES_KEY)
      result
    rescue ApiError
      raise
    rescue Error, Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED,
           Errno::EHOSTUNREACH, EOFError, OpenSSL::SSL::SSLError => e
      failures = Payments::CacheCounter.increment(CB_FAILURES_KEY, expires_in: 5.minutes)
      if failures >= CB_THRESHOLD
        Payments::CacheCounter.write(CB_OPEN_KEY, 1, expires_in: CB_OPEN_TTL.seconds)
        Rails.logger.error("[TbankAdapter] Circuit opened after #{failures} failures")
      end
      raise Error, e.message if e.is_a?(SocketError) || e.is_a?(Errno::ECONNREFUSED) ||
        e.is_a?(Errno::EHOSTUNREACH) || e.is_a?(EOFError) || e.is_a?(OpenSSL::SSL::SSLError)

      raise
    end

    def terminal_key
      ENV.fetch("TBANK_TERMINAL_KEY") { raise Error, "TBANK_TERMINAL_KEY не задан" }
    end

    def password
      ENV.fetch("TBANK_PASSWORD") { raise Error, "TBANK_PASSWORD не задан" }
    end

    def post_json(url, payload)
      uri = URI.parse(url)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      http.read_timeout = 10
      http.open_timeout = 5

      request = Net::HTTP::Post.new(uri.path, "Content-Type" => "application/json")
      request.body = payload.to_json

      response = http.request(request)
      JSON.parse(response.body)
    rescue JSON::ParserError => e
      raise Error, "Не удалось разобрать ответ Т-Банка: #{e.message}"
    rescue Net::OpenTimeout, Net::ReadTimeout => e
      raise Error, "Таймаут запроса к Т-Банку: #{e.message}"
    rescue SocketError, Errno::ECONNREFUSED, Errno::EHOSTUNREACH, EOFError, OpenSSL::SSL::SSLError => e
      raise Error, "Ошибка связи с Т-Банком: #{e.message}"
    end
  end
end
