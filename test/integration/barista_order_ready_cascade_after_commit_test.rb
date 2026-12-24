# frozen_string_literal: true

require "test_helper"
require "pg"

# #39 Патч 2 — OrderReadyCascadeJob доступна воркеру только после COMMIT
# внешней транзакции запроса баристы. Transactional tests выключены:
# иначе фикстурная транзакция маскирует границу COMMIT.
class BaristaOrderReadyCascadeAfterCommitTest < ActionDispatch::IntegrationTest
  include TestFactories
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  setup do
    @tenant = create_tenant!(name: "CascadeCommit", slug: "cascade-commit-#{SecureRandom.hex(3)}")
    @barista = create_user!(
      tenant: @tenant,
      role_codes: %w[barista],
      email: "cascade-commit-#{SecureRandom.hex(3)}@test.local",
      name: "CascadeCommit"
    )
    @shift = open_cash_shift!(tenant: @tenant, opened_by: @barista)
    @customer = create_mobile_customer!(
      phone: "+79003992#{rand(1000..9999)}",
      email: "cascade-commit-#{SecureRandom.hex(3)}@example.com"
    )
    @order = Order.create!(
      tenant: @tenant,
      cash_shift: @shift,
      customer_id: @customer.id,
      customer_name: "Cascade Commit",
      order_number: "CC-#{SecureRandom.hex(3)}",
      source: :mobile,
      status: :preparing,
      total_amount: 200,
      discount_amount: 0,
      final_amount: 200
    )
    Rails.cache.clear
    ENV["SMS_RU_API_ID"] = "test-api-id"
    ENV["SMS_RU_FROM"] = "CoffeeOS"
    ENV["SHOP_OTP_LOG_FALLBACK"] = "true"
    ENV["FCM_SIMULATE"] = "1"
    ENV["WALLET_SIMULATE"] = "1"
  end

  teardown do
    restore_solid_queue_probe_state!
    Rails.cache.clear
    %w[SMS_RU_API_ID SMS_RU_FROM SHOP_OTP_LOG_FALLBACK FCM_SIMULATE WALLET_SIMULATE].each { |k| ENV.delete(k) }
    OrderNotificationLog.where(order_id: @order.id).delete_all if @order
    OrderStatusLog.where(order_id: @order.id).delete_all if @order
    Order.where(id: @order.id).delete_all if @order
    CashShift.where(id: @shift.id).delete_all if @shift
    UserRole.where(user_id: @barista.id).delete_all if @barista
    User.where(id: @barista.id).delete_all if @barista
    MobileCustomer.where(id: @customer.id).delete_all if @customer
    Tenant.where(id: @tenant.id).delete_all if @tenant
  end

  test "Patch 2 cascade job is not available to workers until outer COMMIT" do
    @order.update!(status: :ready)

    ActiveRecord::Base.transaction do
      Shop::GuestOrderBroadcaster.call(order: @order.reload, old_status: "preparing")
      assert_not cascade_enqueued_on_test_adapter?,
                 "cascade job must stay hidden until the outer transaction commits"
    end

    assert cascade_enqueued_on_test_adapter?,
           "cascade job must appear after the outer transaction commits"
    job = enqueued_jobs.reverse.find { |row| row[:job] == Shop::OrderReadyCascadeJob }
    assert_nil job[:at], "ready SMS must not regain a wait delay"
  end

  test "Patch 2 nested service commit is not enough while outer transaction stays open" do
    @order.update!(status: :ready)

    ActiveRecord::Base.transaction do
      ActiveRecord::Base.transaction do
        Shop::GuestOrderBroadcaster.call(order: @order.reload, old_status: "preparing")
      end
      assert_not cascade_enqueued_on_test_adapter?,
                 "inner COMMIT must not publish the cascade job while WithTenantPgContext is open"
    end

    assert cascade_enqueued_on_test_adapter?
  end

  test "Patch 2 rollback of outer transaction drops cascade job" do
    @order.update!(status: :ready)

    ActiveRecord::Base.transaction do
      Shop::GuestOrderBroadcaster.call(order: @order.reload, old_status: "preparing")
      raise ActiveRecord::Rollback
    end

    assert_not cascade_enqueued_on_test_adapter?,
               "rollback must not leave OrderReadyCascadeJob in the queue"
    assert_equal 0, OrderNotificationLog.where(order_id: @order.id, channel: "sms").count
  end

  test "Patch 2 Solid Queue second connection hides job until outer COMMIT" do
    prepare_solid_queue_second_pool!
    @order.update!(status: :ready)

    ActiveRecord::Base.transaction do
      Shop::GuestOrderBroadcaster.call(order: @order.reload, old_status: "preparing")
      assert_equal 0, solid_queue_cascade_count_from_other_connection,
                   "Solid Queue worker connection must not see the job before COMMIT"
    end

    assert_equal 1, solid_queue_cascade_count_from_other_connection,
                 "Solid Queue must see the job after COMMIT"
  end

  test "Patch 2 Solid Queue second connection drops job on rollback" do
    prepare_solid_queue_second_pool!
    @order.update!(status: :ready)

    ActiveRecord::Base.transaction do
      Shop::GuestOrderBroadcaster.call(order: @order.reload, old_status: "preparing")
      raise ActiveRecord::Rollback
    end

    assert_equal 0, solid_queue_cascade_count_from_other_connection
  end

  test "Patch 2 barista update_status commits ready then cascade sends SMS" do
    login_as!(@barista)

    patch "/barista/orders/#{@order.id}/update_status", params: { status: "ready" }
    assert_response :redirect
    assert_equal "ready", @order.reload.status

    perform_enqueued_jobs only: Shop::OrderReadyCascadeJob

    log = OrderNotificationLog.where(order_id: @order.id, channel: "sms").order(:created_at).last
    assert log, "ready SMS must be logged after barista COMMIT"
    assert_equal "sent", log.status
    assert_operator log.payload["msg"].to_s.length, :<=, 70
  end

  private

  def cascade_enqueued_on_test_adapter?
    enqueued_jobs.any? { |row| row[:job] == Shop::OrderReadyCascadeJob && row[:args] == [ @order.id ] }
  end

  def prepare_solid_queue_second_pool!
    ensure_queue_schema!
    @original_adapter = ActiveJob::Base.queue_adapter
    @original_solid_queue_connection = SolidQueue::Record.connection_db_config
    ActiveJob::Base.queue_adapter = :solid_queue
    SolidQueue::Record.establish_connection(ActiveRecord::Base.connection_db_config.configuration_hash)
    SolidQueue::Job.where(class_name: "Shop::OrderReadyCascadeJob").delete_all
    @solid_queue_probe = true
  end

  def restore_solid_queue_probe_state!
    return unless @solid_queue_probe

    SolidQueue::Job.where(class_name: "Shop::OrderReadyCascadeJob").delete_all if defined?(SolidQueue::Job)
    ActiveJob::Base.queue_adapter = @original_adapter if @original_adapter
    if @original_solid_queue_connection
      SolidQueue::Record.establish_connection(@original_solid_queue_connection)
    end
    @solid_queue_probe = false
  end

  def ensure_queue_schema!
    return if ActiveRecord::Base.connection.table_exists?("solid_queue_jobs")

    load Rails.root.join("db/queue_schema.rb")
  end

  def solid_queue_cascade_count_from_other_connection
    cfg = ActiveRecord::Base.connection_db_config.configuration_hash
    conn = PG.connect(
      host: cfg[:host] || "127.0.0.1",
      port: cfg[:port] || 5432,
      dbname: cfg[:database],
      user: cfg[:username],
      password: cfg[:password]
    )
    conn.exec_params(
      "SELECT COUNT(*) FROM solid_queue_jobs WHERE class_name = $1 AND arguments LIKE $2",
      [ "Shop::OrderReadyCascadeJob", "%#{@order.id}%" ]
    )[0]["count"].to_i
  ensure
    conn&.close
  end
end
