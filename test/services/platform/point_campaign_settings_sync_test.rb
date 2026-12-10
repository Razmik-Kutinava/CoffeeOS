# frozen_string_literal: true

require "test_helper"

# #76 [TDD][RED] upsert card_binding_promo для точки УК — без wipe counter, без наследования.
class Platform::PointCampaignSettingsSyncTest < ActiveSupport::TestCase
  include TestFactories

  setup do
    @tenant = create_tenant!
    @city_twin = create_tenant!(slug: "twin-#{SecureRandom.hex(3)}", city: @tenant.city)
  end

  test "upsert enables promo with threshold and counter zero" do
    ok = Platform::PointCampaignSettingsSync.call(
      tenant: @tenant,
      enabled: true,
      threshold: 25
    )
    assert ok

    setting = PointCampaignSetting.find_by!(point_id: @tenant.id, campaign_type: "card_binding_promo")
    assert setting.enabled?
    assert_equal 25, setting.threshold
    assert_equal 0, setting.counter
    assert_equal 11, setting.config["promo_amount_rub"]
  end

  test "disable keeps historical counter" do
    Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: true, threshold: 10)
    setting = PointCampaignSetting.find_by!(point_id: @tenant.id, campaign_type: "card_binding_promo")
    setting.update!(counter: 7)

    Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: false, threshold: 10)
    setting.reload
    refute setting.enabled?
    assert_equal 7, setting.counter
  end

  test "idempotent save does not duplicate rows" do
    2.times do
      Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: true, threshold: 40)
    end

    assert_equal 1, PointCampaignSetting.where(point_id: @tenant.id, campaign_type: "card_binding_promo").count
  end

  test "does not copy campaign to another point in same city" do
    Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: true, threshold: 15)

    assert_nil PointCampaignSetting.find_by(point_id: @city_twin.id, campaign_type: "card_binding_promo")
  end

  test "audit log: enabling promo records actor, point and from/to" do
    admin = create_uk_admin!(email: "uk-audit-#{SecureRandom.hex(3)}@test.local")

    assert_difference -> { audit_logs.count }, 1 do
      Platform::PointCampaignSettingsSync.call(
        tenant: @tenant, enabled: true, threshold: 25, actor: admin, request_id: "req-1"
      )
    end

    log = audit_logs.last
    setting = PointCampaignSetting.card_binding_promo_for(@tenant.id)
    assert_equal admin.id, log.actor_id
    assert_equal @tenant.id, log.tenant_id
    assert_equal setting.id, log.entity_id
    assert_equal "PointCampaignSetting", log.entity_type
    assert_equal "req-1", log.request_id
    assert_equal({ "from" => nil, "to" => true }, log.details["enabled"])
    assert_equal({ "from" => nil, "to" => 25 }, log.details["threshold"])
  end

  test "audit log on each change: disable and threshold change" do
    Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: true, threshold: 10)

    assert_difference -> { audit_logs.count }, 1 do
      Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: false, threshold: 10)
    end
    assert_equal({ "from" => true, "to" => false }, audit_logs.last.details["enabled"])
    refute audit_logs.last.details.key?("threshold")

    assert_difference -> { audit_logs.count }, 1 do
      Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: false, threshold: 30)
    end
    assert_equal({ "from" => 10, "to" => 30 }, audit_logs.last.details["threshold"])
    refute audit_logs.last.details.key?("enabled")
  end

  test "no audit log when values did not change" do
    Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: true, threshold: 40)

    assert_no_difference -> { audit_logs.count } do
      Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: true, threshold: 40)
      Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: "1", threshold: "40")
    end
  end

  test "no audit log when a new setting is created disabled" do
    assert_no_difference -> { audit_logs.count } do
      Platform::PointCampaignSettingsSync.call(tenant: @tenant, enabled: false, threshold: 100)
    end
  end

  private

  def audit_logs
    AdminAuditLog.where(action: Platform::PointCampaignSettingAudit::ACTION).order(:created_at)
  end
end
