# frozen_string_literal: true

module Payments
  # Раннее предупреждение: хост формы, DNS и TLS — до первого покупателя.
  class PaymentFormCanary
    def self.call(probe: nil, dns: nil, tls: nil, sentry: nil)
      new(probe: probe, dns: dns, tls: tls, sentry: sentry).call
    end

    def initialize(probe:, dns:, tls:, sentry:)
      @probe = probe
      @dns = dns || EndpointHealth.method(:dns)
      @tls = tls || EndpointHealth.method(:tls)
      @sentry = sentry
    end

    def call
      url = probe_url
      result = PaymentFormRedirect.call(url, sentry: @sentry)
      reasons = problems_for(result.host)
      TbankHttp.base_urls.each do |base|
        reasons.concat(problems_for(URI.parse(base).host))
      end
      reasons.uniq!
      reasons.each { |reason| report_reason(reason, result.host) }
      deliver_mail(result, reasons) if result.new_host || reasons.any?
      result
    end

    private

    def probe_url
      return @probe.call if @probe
      return "" if ENV["TBANK_TERMINAL_KEY"].blank? || ENV["TBANK_PASSWORD"].blank?

      TbankCanaryProbe.new.call
    end

    def problems_for(host)
      found = []
      found << "DNS" if @dns.call(host) == "DNS"
      found << "TLS" if @tls.call(host) == "TLS"
      found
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
      PaymentAlertMailer.host_alert(
        to: to,
        subject: subject,
        host: result.host,
        reasons: reasons
      ).deliver_now
    end
  end
end
