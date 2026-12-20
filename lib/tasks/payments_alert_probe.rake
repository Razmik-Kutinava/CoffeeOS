# frozen_string_literal: true

namespace :payments do
  desc "Probe: тестовый payment-alert на PAYMENT_ALERT_EMAIL через Brevo (не canary Init)"
  task alert_probe: :environment do
    to = ENV["PAYMENT_ALERT_EMAIL"].to_s.strip
    abort "PAYMENT_ALERT_EMAIL не задан — no-op/abort" if to.blank?

    Payments::PaymentAlertEmailDelivery.deliver!(
      to: to,
      subject: "[probe] CoffeeOS payment alert",
      host: "probe.coffeeos.local",
      reasons: [ "probe" ]
    )
    puts "OK — payment alert probe sent (PAYMENT_ALERT_EMAIL set)"
  rescue Shop::BrevoClient::Error => e
    abort "FAIL: #{e.message}"
  end
end
