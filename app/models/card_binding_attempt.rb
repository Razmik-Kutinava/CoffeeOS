# frozen_string_literal: true

# #75: журнал попыток привязки card/sbp (method_hash — основной идентификатор).
class CardBindingAttempt < ApplicationRecord
  METHOD_TYPES = %w[card sbp].freeze
  RETENTION = 90.days
  # Legacy TASK_102: «сохранено без промо» — не считается использованным промо.
  NON_PROMO_GROWTH_SOURCES = %w[saved_without_promo backfill_pre_promo].freeze

  validates :method_type, inclusion: { in: METHOD_TYPES }
  validates :result, presence: true

  scope :promo_used, -> {
    where(is_growth_event: true).where("source IS NULL OR source NOT IN (?)", NON_PROMO_GROWTH_SOURCES)
  }

  # Digest от канона +7XXXXXXXXXX: «8 (999) …», «+7 999 …» дают один ключ.
  def self.phone_digest_for(phone)
    raw = normalized_phone_digits(phone)
    return if raw.blank?

    OpenSSL::HMAC.hexdigest(
      "SHA256",
      Payments::SavedCardStore.card_hash_pepper,
      "card_binding_attempts.phone.v1:#{raw}"
    )
  end

  def self.normalized_phone_digits(phone)
    Shop::PhoneNormalizer.normalize!(phone).delete("+")
  rescue Shop::PhoneNormalizer::Error
    phone.to_s.gsub(/\D/, "")
  end

  def self.record!(attrs)
    phone = attrs[:phone]
    create!(
      method_type: attrs.fetch(:method_type),
      method_hash: attrs[:method_hash],
      phone: nil,
      phone_digest: phone_digest_for(phone) || attrs[:phone_digest],
      account_id: attrs[:account_id],
      device_fingerprint: attrs[:device_fingerprint],
      ip: attrs[:ip],
      bin: attrs[:bin],
      point_id: attrs[:point_id],
      result: attrs.fetch(:result, "ok"),
      reason: attrs[:reason],
      verification_charge_required: attrs.fetch(:verification_charge_required, false),
      is_growth_event: attrs.fetch(:is_growth_event, false),
      source: attrs[:source]
    )
  end

  # account_id покрывает legacy-записи без phone_digest (гость без телефона на момент промо).
  def self.promo_used_for?(phone_digest:, account_id:)
    return true if phone_digest.present? && promo_used.where(phone_digest: phone_digest).exists?
    return true if account_id.present? && promo_used.where(account_id: account_id).exists?

    false
  end

  # #76: счётчик точки — все method_type (card+SBP), только реально выданные промо.
  def self.growth_count_for_point(point_id)
    return 0 if point_id.blank?

    promo_used.where(point_id: point_id).count
  end

  # PII retention: обычные попытки — 90д. Записи о промо не удаляются (право — навсегда).
  def self.purge_expired!
    where(is_growth_event: false).where("created_at < ?", RETENTION.ago).delete_all
  end
end
