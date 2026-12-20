# frozen_string_literal: true

class PaymentAlertMailer < ApplicationMailer
  def host_alert(to:, subject:, host:, reasons:)
    @host = host
    @reasons = Array(reasons)
    mail(
      to: to,
      subject: subject,
      from: ENV["MAIL_FROM"].presence || "noreply@coffee.local"
    )
  end
end
