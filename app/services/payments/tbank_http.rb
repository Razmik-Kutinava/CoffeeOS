# frozen_string_literal: true

module Payments
  # Запасные адреса API Т-Банка. Ошибка DNS, TLS, таймаут или 5xx — следующий адрес.
  # Проверка TLS не отключается. Корни Минцифры добавляются к системному хранилищу.
  class TbankHttp
    class Retryable < StandardError
      attr_reader :reason

      def initialize(reason:, message: nil)
        @reason = reason
        super(message || reason)
      end
    end

    VERIFY_MODE = OpenSSL::SSL::VERIFY_PEER
    DEFAULT_BASE_URLS = [ "https://securepay.tinkoff.ru/v2" ].freeze
    REASONS = %w[DNS TLS 5xx timeout].freeze
    CB_THRESHOLD = 3
    CB_OPEN_TTL = 60

    class << self
      def base_urls
        parsed = ENV["PAYMENT_API_BASE_URLS"].to_s.split(",").filter_map { |item| normalize_base(item) }
        (parsed.empty? ? DEFAULT_BASE_URLS : parsed).freeze
      end

      def deliver(url, payload, transport: nil, sentry: nil)
        action = action_name(url)
        reasons = []
        base_urls.each do |base|
          if circuit_open?(base)
            reasons << "circuit"
            next
          end

          begin
            body = (transport || method(:request)).call("#{base}/#{action}", payload)
            note_success(base)
            return body
          rescue Retryable => e
            note_failure(base)
            reasons << e.reason
          end
        end

        reason = reasons.reverse.find { |item| item != "circuit" } || "timeout"
        report_down(reason, sentry: sentry)
        raise TbankAdapter::Unavailable.new(reason: reason, message: "Т-Банк временно недоступен")
      end

      def probe_peer(url, store:)
        uri = URI.parse(url)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = true
        http.verify_mode = VERIFY_MODE
        http.cert_store = store
        http.open_timeout = 2
        http.read_timeout = 2
        response = http.request(Net::HTTP::Get.new(uri.request_uri))
        response.body
      end

      def cert_store(russian: true, extra_files: nil)
        store = OpenSSL::X509::Store.new
        store.set_default_paths
        files = extra_files
        files = Dir[Rails.root.join("config/certs/russian_trusted_*.crt").to_s] if files.nil? && russian
        Array(files).each do |path|
          store.add_file(path) if path.present? && File.file?(path)
        end
        store
      end

      def request(url, payload)
        uri = URI.parse(url)
        http = Net::HTTP.new(uri.host, uri.port)
        http.use_ssl = (uri.scheme == "https")
        if http.use_ssl?
          http.verify_mode = VERIFY_MODE
          http.cert_store = cert_store
        end
        http.open_timeout = 5
        http.read_timeout = 10
        req = Net::HTTP::Post.new(uri.request_uri, "Content-Type" => "application/json")
        req.body = payload.to_json
        response = http.request(req)
        raise Retryable.new(reason: "5xx", message: "HTTP #{response.code}") if response.code.to_i >= 500

        JSON.parse(response.body)
      rescue JSON::ParserError => e
        raise TbankAdapter::Error, "Не удалось разобрать ответ Т-Банка: #{e.message}"
      rescue Retryable
        raise
      rescue Net::OpenTimeout, Net::ReadTimeout => e
        raise Retryable.new(reason: "timeout", message: e.message)
      rescue OpenSSL::SSL::SSLError => e
        raise Retryable.new(reason: "TLS", message: e.message)
      rescue SocketError, Errno::ECONNREFUSED, Errno::EHOSTUNREACH, EOFError => e
        raise Retryable.new(reason: "DNS", message: e.message)
      end

      private

      def normalize_base(item)
        base = item.to_s.strip.delete_suffix("/")
        return nil unless base.start_with?("https://")

        base
      end

      def action_name(url)
        URI.parse(url.to_s).path.split("/").compact_blank.last
      end

      def circuit_key(kind, base)
        "tbank:http:#{kind}:#{base}"
      end

      def circuit_open?(base)
        CacheCounter.present?(circuit_key("open", base))
      end

      def note_failure(base)
        count = CacheCounter.increment(circuit_key("fail", base), expires_in: 5.minutes)
        return if count < CB_THRESHOLD

        CacheCounter.write(circuit_key("open", base), 1, expires_in: CB_OPEN_TTL.seconds)
      end

      def note_success(base)
        CacheCounter.delete(circuit_key("fail", base))
      end

      def report_down(reason, sentry:)
        safe = REASONS.include?(reason.to_s) ? reason.to_s : "timeout"
        sink = sentry
        if sink.nil? && defined?(Sentry) && Sentry.respond_to?(:initialized?) && Sentry.initialized?
          sink = Sentry
        end
        return unless sink

        sink.capture_message(
          "Payment API unavailable",
          level: :error,
          tags: { component: "tbankApi", reason: safe },
          fingerprint: [ "payment-api-unavailable", safe ]
        )
      rescue StandardError => e
        Rails.logger.warn("[TbankHttp] sentry report failed: #{e.class}")
      end
    end
  end
end
