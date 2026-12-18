# frozen_string_literal: true

require "test_helper"

class Payments::TbankCallbackRebillBindTest < ActiveSupport::TestCase
  include TestFactories

  setup do
    @tenant = create_tenant!
    Current.tenant_id = @tenant.id
    @customer = create_mobile_customer!(email: "rebill-#{SecureRandom.hex(3)}@example.com")
    @order = Order.create!(
      tenant_id: @tenant.id,
      customer_id: @customer.id,
      customer_name: "RB",
      order_number: "RB-1",
      source: :mobile,
      status: :accepted,
      total_amount: 300,
      discount_amount: 0,
      final_amount: 300
    )
    @payment = Payment.create!(
      order: @order,
      tenant: @tenant,
      amount: 300,
      method: :card,
      provider: "tbank",
      status: :succeeded,
      provider_payment_id: "pid-rebill-1",
      provider_data: { "save_card" => true }
    )
    ENV["TBANK_TERMINAL_KEY"] ||= "TestTerminal"
    ENV["TBANK_PASSWORD"] ||= "TestPassword"
  end

  teardown { Current.reset }

  test "delayed RebillId+CardId on already succeeded payment creates MobilePaymentMethod" do
    payload = {
      "TerminalKey" => "TestTerminal",
      "OrderId" => @order.id.to_s,
      "PaymentId" => "pid-rebill-1",
      "Status" => "CONFIRMED",
      "Amount" => 30_000,
      "RebillId" => "rebill-late-1",
      "CardId" => "card-late-1",
      "Pan" => "430000******0777",
      "ExpDate" => "1228"
    }

    assert_difference -> { MobilePaymentMethod.where(customer_id: @customer.id).count }, 1 do
      Payments::TbankCallbackJob.perform_now(payload)
    end

    card = MobilePaymentMethod.find_by(customer_id: @customer.id, card_token: "rebill-late-1")
    assert card
    assert_equal "card-late-1", card.bank_card_id
  end

  test "save_card=false does not create card even with RebillId" do
    @payment.update_columns(provider_data: { "save_card" => false })
    payload = {
      "TerminalKey" => "TestTerminal",
      "OrderId" => @order.id.to_s,
      "PaymentId" => "pid-rebill-1",
      "Status" => "CONFIRMED",
      "Amount" => 30_000,
      "RebillId" => "rebill-nosave",
      "CardId" => "card-nosave"
    }

    assert_no_difference -> { MobilePaymentMethod.where(customer_id: @customer.id).count } do
      Payments::TbankCallbackJob.perform_now(payload)
    end
  end

  test "CONFIRMED without RebillId keeps payment succeeded but does not save card" do
    original_new = Payments::TbankPaymentSync.method(:new)
    Payments::TbankPaymentSync.define_singleton_method(:new) do |**_kwargs|
      sync = Object.new
      sync.define_singleton_method(:sync_for_rebill!) { |**| false }
      sync
    end

    payload = {
      "TerminalKey" => "TestTerminal",
      "OrderId" => @order.id.to_s,
      "PaymentId" => "pid-rebill-1",
      "Status" => "CONFIRMED",
      "Amount" => 30_000
    }

    assert_no_difference -> { MobilePaymentMethod.where(customer_id: @customer.id).count } do
      Payments::TbankCallbackJob.perform_now(payload)
    end

    @payment.reload
    assert_equal "succeeded", @payment.status.to_s
    assert_nil MobilePaymentMethod.find_by(customer_id: @customer.id)
  ensure
    Payments::TbankPaymentSync.define_singleton_method(:new, original_new)
  end
end

