# frozen_string_literal: true

module Platform
  # Переключатель промо 11₽ (card_binding_promo) точки в УК → admin_audit_logs: кто, когда, было → стало.
  # Новая запись с выключенной акцией — не изменение (промо и было выключено).
  # Вызывать в транзакции сохранения точки: откат формы откатывает и запись журнала.
  class PointCampaignSettingAudit
    ACTION = "point_campaign_setting_changed"

    def self.call(setting:, was_enabled:, was_threshold:, actor:, request_id: nil)
      new_record = was_enabled.nil?
      return if new_record && !setting.enabled?

      changes = {}
      changes["enabled"] = { "from" => was_enabled, "to" => setting.enabled } if was_enabled != setting.enabled
      changes["threshold"] = { "from" => was_threshold, "to" => setting.threshold } if was_threshold != setting.threshold
      return if changes.empty?

      AdminAuditLog.log(
        action: ACTION,
        actor: actor,
        entity: setting,
        tenant_id: setting.point_id,
        details: { "campaign_type" => setting.campaign_type }.merge(changes),
        request_id: request_id
      )
    end
  end
end
