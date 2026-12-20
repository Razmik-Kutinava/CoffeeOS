# frozen_string_literal: true

require "test_helper"

class Payments::PaymentAlertEmailDeliveryTest < ActiveSupport::TestCase
  setup do
    @mail_from = ENV["MAIL_FROM"]
    ENV["MAIL_FROM"] = "alerts@example.com"
    @calls = []
    @original = Shop::BrevoClient.method(:deliver_html!)
    calls = @calls
    Shop::BrevoClient.define_singleton_method(:deliver_html!) do |**kwargs|
      calls << kwargs
      true
    end
  end

  teardown do
    if @mail_from.nil?
      ENV.delete("MAIL_FROM")
    else
      ENV["MAIL_FROM"] = @mail_from
    end
    Shop::BrevoClient.define_singleton_method(:deliver_html!, @original) if @original
  end

  test "renders host/reasons and sends via Brevo" do
    Payments::PaymentAlertEmailDelivery.deliver!(
      to: "ops@example.com",
      subject: "Payment canary: DNS",
      host: "pay.example.com",
      reasons: [ "DNS" ]
    )

    mail = @calls.last
    assert_equal "ops@example.com", mail[:to]
    assert_equal "Payment canary: DNS", mail[:subject]
    assert_match(/pay\.example\.com/, mail[:html_content].to_s)
    assert_match(/DNS/, mail[:html_content].to_s)
    assert_match(/pay\.example\.com/, mail[:text_content].to_s)
  end
end
