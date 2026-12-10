# frozen_string_literal: true

require "test_helper"

class Payments::PendingPaymentExpirerTest < ActiveSupport::TestCase
  include TestFactories

  setup do
    @tenant = create_tenant!
    Current.tenant_id = @tenant.id
    @customer = create_mobile_customer!(email: "expire-#{SecureRandom.hex(3)}@example.com")
    @old_enabled = ENV["SHOP_PENDING_PAYMENT_EXPIRE"]
    @old_dry = ENV["SHOP_PENDING_PAYMENT_EXPIRE_DRY_RUN"]
    @old_due = ENV["SHOP_PAYMENT_REDIRECT_DUE_MINUTES"]
    ENV["SHOP_PENDING_PAYMENT_EXPIRE"] = "1"
    ENV["SHOP_PENDING_PAYMENT_EXPIRE_DRY_RUN"] = "0"
    ENV["SHOP_PAYMENT_REDIRECT_DUE_MINUTES"] = "30"
  end

  teardown do
    ENV["SHOP_PENDING_PAYMENT_EXPIRE"] = @old_enabled
    ENV["SHOP_PENDING_PAYMENT_EXPIRE_DRY_RUN"] = @old_dry
    ENV["SHOP_PAYMENT_REDIRECT_DUE_MINUTES"] = @old_due
    Current.reset
  end

  def build_pending!(created_at:, pid: "pid-exp-1", bank_status: "NEW")
    order = Order.create!(
      tenant_id: @tenant.id,
      customer_id: @customer.id,
      customer_name: "Exp",
      order_number: "EX-#{SecureRandom.hex(2)}",
      source: :mobile,
      status: :pending_payment,
      total_amount: 200,
      discount_amount: 0,
      final_amount: 200,
      created_at: created_at
    )
    payment = Payment.create!(
      order: order,
      tenant: @tenant,
      amount: 200,
      method: :card,
      provider: "tbank",
      status: :pending,
      provider_payment_id: pid,
      created_at: created_at,
      provider_data: { "save_card" => true }
    )
    [ order, payment, bank_status ]
  end

  def fake_adapter(status_by_pid)
    adapter = Object.new
    adapter.define_singleton_method(:get_payment_state) do |payment_id:|
      st = status_by_pid[payment_id.to_s] || "NEW"
      { "Success" => true, "Status" => st, "PaymentId" => payment_id.to_s, "Amount" => 20_000 }
    end
    adapter.define_singleton_method(:cancel_payment) do |payment_id:|
      @cancelled = (@cancelled || []) << payment_id.to_s
      { "Success" => true, "Status" => "CANCELED", "PaymentId" => payment_id.to_s }
    end
    adapter.define_singleton_method(:confirm_payment) do |payment_id:|
      { "Success" => true, "Status" => "CONFIRMED", "PaymentId" => payment_id.to_s, "Amount" => 20_000 }
    end
    adapter
  end

  test "disabled env skips work" do
    ENV["SHOP_PENDING_PAYMENT_EXPIRE"] = "0"
    order, payment, = build_pending!(created_at: 2.hours.ago)
    results = Payments::PendingPaymentExpirer.new(adapter: fake_adapter("pid-exp-1" => "NEW")).call!
    assert_empty results
    assert_equal "pending_payment", order.reload.status
    assert_equal "pending", payment.reload.status
  end

  test "dry-run logs would_cancel without mutating" do
    ENV["SHOP_PENDING_PAYMENT_EXPIRE_DRY_RUN"] = "1"
    order, payment, = build_pending!(created_at: 2.hours.ago)
    adapter = fake_adapter("pid-exp-1" => "FORM_SHOWED")
    results = Payments::PendingPaymentExpirer.new(adapter: adapter, dry_run: true).call!
    assert_equal [ "would_cancel" ], results.map(&:action)
    assert_equal "pending_payment", order.reload.status
    assert_equal "pending", payment.reload.status
  end

  test "CONFIRMED at bank settles and does not cancel" do
    order, payment, = build_pending!(created_at: 2.hours.ago, pid: "pid-paid")
    adapter = fake_adapter("pid-paid" => "CONFIRMED")
    results = Payments::PendingPaymentExpirer.new(adapter: adapter, dry_run: false).call!
    assert_equal [ "settled" ], results.map(&:action)
    assert_equal "accepted", order.reload.status
    assert_equal "succeeded", payment.reload.status
    assert_not_equal "cancelled", order.status
  end

  test "NEW at bank cancels locally; Cancel ApiError soft for pre-payment" do
    order, payment, = build_pending!(created_at: 2.hours.ago, pid: "pid-new")
    adapter = Object.new
    adapter.define_singleton_method(:get_payment_state) do |payment_id:|
      { "Success" => true, "Status" => "NEW", "PaymentId" => payment_id.to_s }
    end
    adapter.define_singleton_method(:cancel_payment) do |payment_id:|
      raise Payments::TbankAdapter::ApiError.new(error_code: "9999", message: "cannot cancel NEW")
    end

    results = Payments::PendingPaymentExpirer.new(adapter: adapter, dry_run: false).call!
    assert_equal [ "cancelled" ], results.map(&:action)
    assert_equal "cancelled", order.reload.status
    assert_equal "failed", payment.reload.status
  end

  test "re-Initialized form with future redirect_due_at is not cancelled despite old created_at" do
    order, payment, = build_pending!(created_at: 2.hours.ago, pid: "pid-reinit")
    payment.update_columns(
      provider_data: payment.provider_data.merge("redirect_due_at" => 20.minutes.from_now.iso8601)
    )
    adapter = fake_adapter("pid-reinit" => "FORM_SHOWED")

    results = Payments::PendingPaymentExpirer.new(adapter: adapter, dry_run: false).call!

    assert_empty results
    assert_equal "pending_payment", order.reload.status
    assert_equal "pending", payment.reload.status
  end

  test "GetState failure skips cancel (fail-closed)" do
    order, payment, = build_pending!(created_at: 2.hours.ago, pid: "pid-down")
    adapter = Object.new
    adapter.define_singleton_method(:get_payment_state) do |payment_id:|
      raise Payments::TbankAdapter::Error, "timeout"
    end

    results = Payments::PendingPaymentExpirer.new(adapter: adapter, dry_run: false).call!
    assert_equal [ "skipped_getstate" ], results.map(&:action)
    assert_equal "pending_payment", order.reload.status
    assert_equal "pending", payment.reload.status
  end
end
