# frozen_string_literal: true

class PaymentAlertMailer < ApplicationMailer
  default from: "noreply@coffee.local"

  def host_alert(to:, subject:, host:, reasons:)
    @host = host
    @reasons = Array(reasons)
    mail(to: to, subject: subject)
  end
end
