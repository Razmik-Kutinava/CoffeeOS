# frozen_string_literal: true

require "test_helper"
require "pg"

# TASK_122 — ReadyPushJob доступна воркеру только после COMMIT
# внешней транзакции запроса баристы. Transactional tests выключены:
# иначе фикстурная транзакция маскирует границу COMMIT.
class BaristaOrderReadyPushAfterCommitTest < ActionDispatch::IntegrationTest
  include TestFactories
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  setup do
    @tenant = create_tenant!(name: "ReadyPushCommit", slug: "ready-push-commit-#{SecureRandom.hex(3)}")
    @barista = create_user!(
      tenant: @tenant,
      role_codes: %w[barista],
      email: "ready-push-commit-#{SecureRandom.hex(3)}@test.local",
      name: "ReadyPushCommit"
    )
    @shift = open_cash_shift!(tenant: @tenant, opened_by: @barista)
    @customer = create_mobile_customer!(
      phone: "+79003993#{rand(1000..9999)}",
      email: "ready-push-commit-#{SecureRandom.hex(3)}@example.com"
    )
    @customer.update!(push_enabled: true, push_token: "fcm-ready-push-commit")
    @order = Order.create!(
      tenant: @tenant,
      cash_shift: @shift,
      customer_id: @customer.id,
      customer_name: "Ready Push Commit",
      order_number: "RP-#{SecureRandom.hex(3)}",
      source: :mobile,
      status: :preparing,
      total_amount: 200,
      discount_amount: 0,
      final_amount: 200,
      ready_notified_at: nil
    )
    Rails.cache.clear
    ENV["FCM_SIMULATE"] = "1"
    ENV["WALLET_SIMULATE"] = "1"
  end

  teardown do
    restore_solid_queue_probe_state!
    Rails.cache.clear
    %w[FCM_SIMULATE WALLET_SIMULATE].each { |k| ENV.delete(k) }
    PushNotification.where(customer_id: @customer.id).delete_all if @customer
    OrderWalletPass.where(order_id: @order.id).delete_all if @order
    OrderNotificationLog.where(order_id: @order.id).delete_all if @order
    OrderStatusLog.where(order_id: @order.id).delete_all if @order
    Order.where(id: @order.id).delete_all if @order
    CashShift.where(id: @shift.id).delete_all if @shift
    UserRole.where(user_id: @barista.id).delete_all if @barista
    User.where(id: @barista.id).delete_all if @barista
    MobileCustomer.where(id: @customer.id).delete_all if @customer
    Tenant.where(id: @tenant.id).delete_all if @tenant
  end

  test "TASK_122 ReadyPushJob is not available to workers until outer COMMIT" do
    @order.update!(status: :ready)

    ActiveRecord::Base.transaction do
      Shop::GuestOrderBroadcaster.call(order: @order.reload, old_status: "preparing")
      assert_not ready_push_enqueued_on_test_adapter?,
                 "ReadyPushJob must stay hidden until the outer transaction commits"
    end

    assert ready_push_enqueued_on_test_adapter?,
           "ReadyPushJob must appear after the outer transaction commits"
  end

  test "TASK_122 nested service commit is not enough while outer transaction stays open" do
    @order.update!(status: :ready)

    ActiveRecord::Base.transaction do
      ActiveRecord::Base.transaction do
        Shop::GuestOrderBroadcaster.call(order: @order.reload, old_status: "preparing")
      end
      assert_not ready_push_enqueued_on_test_adapter?,
                 "inner COMMIT must not publish ReadyPushJob while WithTenantPgContext is open"
    end

    assert ready_push_enqueued_on_test_adapter?
  end

  test "TASK_122 rollback of outer transaction drops ReadyPushJob" do
    @order.update!(status: :ready)

    ActiveRecord::Base.transaction do
      Shop::GuestOrderBroadcaster.call(order: @order.reload, old_status: "preparing")
      raise ActiveRecord::Rollback
    end

    assert_not ready_push_enqueued_on_test_adapter?,
               "rollback must not leave ReadyPushJob in the queue"
    assert_equal 0, PushNotification.where(customer_id: @customer.id).count
  end

  test "TASK_122 Solid Queue second connection hides ReadyPushJob until outer COMMIT" do
    prepare_solid_queue_second_pool!
    @order.update!(status: :ready)

    ActiveRecord::Base.transaction do
      Shop::GuestOrderBroadcaster.call(order: @order.reload, old_status: "preparing")
      assert_equal 0, solid_queue_ready_push_count_from_other_connection,
                   "Solid Queue worker connection must not see ReadyPushJob before COMMIT"
    end

    assert_equal 1, solid_queue_ready_push_count_from_other_connection,
                 "Solid Queue must see ReadyPushJob after COMMIT"
  end

  test "TASK_122 Solid Queue second connection drops ReadyPushJob on rollback" do
    prepare_solid_queue_second_pool!
    @order.update!(status: :ready)

    ActiveRecord::Base.transaction do
      Shop::GuestOrderBroadcaster.call(order: @order.reload, old_status: "preparing")
      raise ActiveRecord::Rollback
    end

    assert_equal 0, solid_queue_ready_push_count_from_other_connection
  end

  test "TASK_122 barista update_status commits ready then ReadyPushJob sends push" do
    login_as!(@barista)

    patch "/barista/orders/#{@order.id}/update_status", params: { status: "ready" }
    assert_response :redirect
    assert_equal "ready", @order.reload.status

    perform_enqueued_jobs only: Shop::ReadyPushJob

    note = PushNotification.where(customer_id: @customer.id).order(:created_at).last
    assert note, "ready push must be logged after barista COMMIT"
    assert_equal "sent", note.status
    assert_equal "Заказ готов", note.title
    assert_equal "ready", @order.reload.status
  end

  private

  def ready_push_enqueued_on_test_adapter?
    enqueued_jobs.any? do |row|
      row[:job] == Shop::ReadyPushJob && row[:args][0] == @order.id
    end
  end

  def prepare_solid_queue_second_pool!
    ensure_queue_schema!
    @original_adapter = ActiveJob::Base.queue_adapter
    @original_solid_queue_connection = SolidQueue::Record.connection_db_config
    ActiveJob::Base.queue_adapter = :solid_queue
    SolidQueue::Record.establish_connection(ActiveRecord::Base.connection_db_config.configuration_hash)
    SolidQueue::Job.where(class_name: "Shop::ReadyPushJob").delete_all
    @solid_queue_probe = true
  end

  def restore_solid_queue_probe_state!
    return unless @solid_queue_probe

    SolidQueue::Job.where(class_name: "Shop::ReadyPushJob").delete_all if defined?(SolidQueue::Job)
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

  def solid_queue_ready_push_count_from_other_connection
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
      [ "Shop::ReadyPushJob", "%#{@order.id}%" ]
    )[0]["count"].to_i
  ensure
    conn&.close
  end
end
