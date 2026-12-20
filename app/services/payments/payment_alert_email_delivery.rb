# frozen_string_literal: true

module Payments
  # Payment canary alerts — через Brevo (как чек/OTP), не ActionMailer → localhost:25.
  class PaymentAlertEmailDelivery
    def self.deliver!(to:, subject:, host:, reasons:)
      mail = PaymentAlertMailer.host_alert(
        to: to,
        subject: subject,
        host: host,
        reasons: reasons
      )
      html = mail.html_part&.body&.decoded || mail.body.decoded
      text = mail.text_part&.body&.decoded

      Shop::BrevoClient.deliver_html!(
        to: to,
        subject: mail.subject,
        html_content: html,
        text_content: text
      )
    end
  end
end
