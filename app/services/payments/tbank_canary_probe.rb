# frozen_string_literal: true

module Payments
  # Init минимальной суммы и сразу Cancel. Деньги не списываются.
  class TbankCanaryProbe
    def call
      adapter = TbankAdapter.new
      amount = AmountLimits::MIN_CHARGE_KOPECKS
      response = adapter.post_signed("Init", {
        "Amount" => amount,
        "OrderId" => "canary-#{SecureRandom.hex(8)}",
        "Description" => "canary",
        "Receipt" => receipt(amount)
      })
      unless response.is_a?(Hash) && response["Success"] && response["PaymentURL"].present?
        raise TbankAdapter::Error, "canary init failed"
      end

      pid = response["PaymentId"].to_s
      cancel(adapter, pid)
      response["PaymentURL"].to_s
    end

    private

    def cancel(adapter, pid)
      return if pid.blank?

      adapter.cancel_payment(payment_id: pid)
    rescue TbankAdapter::Error => e
      Rails.logger.warn("[PaymentCanary] cancel failed: #{e.class}")
    end

    def receipt(amount)
      {
        "Email" => ENV["PAYMENT_ALERT_EMAIL"].presence || "canary@codeblack.coffee",
        "Taxation" => ENV.fetch("TBANK_TAXATION", "usn_income"),
        "Items" => [
          {
            "Name" => "Canary",
            "Price" => amount,
            "Quantity" => 1,
            "Amount" => amount,
            "Tax" => ENV.fetch("TBANK_TAX", "none"),
            "PaymentMethod" => "full_payment",
            "PaymentObject" => "service"
          }
        ]
      }
    end
  end
end
