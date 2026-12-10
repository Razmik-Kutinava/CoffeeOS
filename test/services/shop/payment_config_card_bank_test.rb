# frozen_string_literal: true

require "test_helper"

class Shop::PaymentConfigCardBankTest < ActiveSupport::TestCase
  setup do
    @old_form = ENV["SHOP_NEW_CARD_BANK_FORM"]
    @old_due = ENV["SHOP_PAYMENT_REDIRECT_DUE_MINUTES"]
  end

  teardown do
    ENV["SHOP_NEW_CARD_BANK_FORM"] = @old_form
    ENV["SHOP_PAYMENT_REDIRECT_DUE_MINUTES"] = @old_due
  end

  test "new_card_bank_form defaults to true" do
    ENV.delete("SHOP_NEW_CARD_BANK_FORM")
    assert_equal true, Shop::PaymentConfig.new_card_bank_form?
  end

  test "redirect_due_minutes defaults to 30" do
    ENV.delete("SHOP_PAYMENT_REDIRECT_DUE_MINUTES")
    assert_equal 30, Shop::PaymentConfig.redirect_due_minutes
  end

  test "format_redirect_due_date matches bank pattern with offset" do
    t = Time.utc(2016, 8, 31, 12, 28, 0)
    formatted = Shop::PaymentConfig.format_redirect_due_date(t)
    assert_match(/\A2016-08-31T\d{2}:28:00[+-]\d{2}:\d{2}\z/, formatted)
  end

  test "client_json exposes bank form flag and due minutes" do
    ENV["SHOP_NEW_CARD_BANK_FORM"] = "1"
    ENV["SHOP_PAYMENT_REDIRECT_DUE_MINUTES"] = "30"
    json = Shop::PaymentConfig.client_json
    assert_equal true, json[:new_card_bank_form]
    assert_equal 30, json[:redirect_due_minutes]
  end
end
