# frozen_string_literal: true

module Payments
  # Раннее предупреждение: хост формы, DNS и TLS — до первого покупателя.
  # PAYMENT_CANARY_INTERVAL_MINUTES — как часто выполнять (по умолчанию 60).
  # Планировщик тикает каждые 15 минут и пропускает запуск, пока интервал не вышел.
  # PAYMENT_CANARY_LIGHT=1 — только DNS и сертификат известных хостов, без Init.
  class PaymentFormCanary
    LAST_RUN_KEY = "payment_form_canary:last_run"
    DEFAULT_INTERVAL_MINUTES = 60
    MIN_INTERVAL_MINUTES = 15
    HostCheck = Struct.new(:host, :new_host)

    def self.call(probe: nil, dns: nil, tls: nil, sentry: nil)
      new(probe: probe, dns: dns, tls: tls, sentry: sentry).call
    end

    def self.interval_minutes
      minutes = Integer(ENV.fetch("PAYMENT_CANARY_INTERVAL_MINUTES", DEFAULT_INTERVAL_MINUTES.to_s))
      minutes < MIN_INTERVAL_MINUTES ? MIN_INTERVAL_MINUTES : minutes
    rescue ArgumentError, TypeError
      DEFAULT_INTERVAL_MINUTES
    end

    def self.light?
      ActiveModel::Type::Boolean.new.cast(ENV.fetch("PAYMENT_CANARY_LIGHT", "0"))
    end

    def self.due?(now: Time.current)
      last = CacheCounter.read(LAST_RUN_KEY)
      return true if last.zero?

      now.to_i >= last + interval_minutes.minutes.to_i
    end

    def self.mark_ran!(now: Time.current)
      CacheCounter.write(LAST_RUN_KEY, now.to_i, expires_in: 2.days)
    end

    def initialize(probe:, dns:, tls:, sentry:)
      @probe = probe
      @dns = dns
      @tls = tls
      @sentry = sentry
    end

    def call
      return check_known_hosts if light_without_probe?

      result = nil
      begin
        url = probe_url
        result = PaymentFormRedirect.call(url, sentry: @sentry)
        form_reasons = problems_for(result.host)
        form_reasons.each { |reason| report_reason(reason, result.host) }
        deliver_mail(result, form_reasons) if result.new_host || form_reasons.any?
      rescue StandardError => e
        Rails.logger.warn("[PaymentCanary] probe/init failed: #{e.class}: #{e.message}")
        report_reason("Init", "probe")
      ensure
        # API-хосты проверяем даже когда Init упал — иначе mark_ran! глушит алерт на час.
        check_api_hosts
      end
      result
    end

    private

    def light_without_probe?
      @probe.nil? && self.class.light?
    end

    def check_known_hosts
      hosts.each do |host|
        reasons = problems_for(host)
        reasons.each { |reason| report_reason(reason, host) }
        deliver_mail(HostCheck.new(host, false), reasons) if reasons.any?
      end
      nil
    end

    def check_api_hosts
      api_hosts.each do |host|
        reasons = problems_for(host)
        reasons.each { |reason| report_reason(reason, host) }
        deliver_mail(HostCheck.new(host, false), reasons) if reasons.any?
      end
    end

    def hosts
      (PaymentFormHosts.hosts + api_hosts).uniq
    end

    def api_hosts
      TbankHttp.base_urls.filter_map { |base| URI.parse(base).host }
    end

    def probe_url
      return @probe.call if @probe
      return "" if ENV["TBANK_TERMINAL_KEY"].blank? || ENV["TBANK_PASSWORD"].blank?

      TbankCanaryProbe.new.call
    end

    def problems_for(host)
      return EndpointHealth.problems(host) if @dns.nil? && @tls.nil?

      found = []
      found << "DNS" if dns_check(host) == "DNS"
      found << "TLS" if tls_check(host) == "TLS"
      found
    end

    def dns_check(host)
      (@dns || EndpointHealth.method(:dns)).call(host)
    end

    def tls_check(host)
      (@tls || EndpointHealth.method(:tls)).call(host)
    end

    def report_reason(reason, host)
      sink = @sentry
      if sink.nil? && defined?(Sentry) && Sentry.respond_to?(:initialized?) && Sentry.initialized?
        sink = Sentry
      end
      return unless sink

      sink.capture_message(
        "Payment form canary",
        level: :error,
        tags: { component: "paymentFormCanary", reason: reason, host: host.to_s },
        fingerprint: [ "payment-form-canary", reason, host.to_s ]
      )
    rescue StandardError => e
      Rails.logger.warn("[PaymentCanary] sentry report failed: #{e.class}")
    end

    def deliver_mail(result, reasons)
      to = ENV["PAYMENT_ALERT_EMAIL"].to_s.strip
      return if to.blank?

      subject = if result.new_host && reasons.empty?
        "New payment form host"
      else
        "Payment canary: #{reasons.join(", ")}"
      end
      PaymentAlertEmailDelivery.deliver!(
        to: to,
        subject: subject,
        host: result.host,
        reasons: reasons
      )
    rescue Shop::BrevoClient::Error => e
      Rails.logger.warn("[PaymentCanary] alert mail failed: #{e.class}: #{e.message}")
    end
  end
end
