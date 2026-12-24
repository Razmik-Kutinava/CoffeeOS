# frozen_string_literal: true

module Shop
  # После phone OTP: find/create MobileCustomer по phone; конфликт → switch на OTP-профиль (не absorb карт).
  class PhoneVerifiedCustomerLinker
    class Error < StandardError; end

    def self.link!(session:, tenant_id:, phone:, via:)
      new(session: session, tenant_id: tenant_id, phone: phone, via: via).link!
    end

    # via: callcheck | sms — способ, которым номер подтверждён в этом запросе.
    def initialize(session:, tenant_id:, phone:, via:)
      @session = session
      @tenant_id = tenant_id
      @phone = PhoneNormalizer.normalize!(phone)
      @via = via.to_s
    end

    def link!
      session_cid = CustomerSession.customer_id(@session, @tenant_id)
      session_customer = session_cid.present? ? MobileCustomer.find_by(id: session_cid) : nil
      phone_customer = MobileCustomer.find_by(phone: @phone)
      action = "attach"
      payment_methods_moved = 0

      customer =
        if phone_customer && session_customer && phone_customer.id != session_customer.id
          deactivate_empty_guest!(session_customer)
          action = "switch"
          phone_customer
        elsif phone_customer
          phone_customer
        elsif occupied_verified_phone?(session_customer)
          # TASK_123: новый телефон не перезаписывает уже подтверждённый аккаунт сессии.
          MobileCustomer.new
        else
          session_customer || MobileCustomer.new
        end

      action = "create" if customer.new_record?

      customer.phone = @phone
      customer.mark_phone_verified!(via: @via)
      customer.first_name = "Гость" if customer.first_name.blank?
      customer.is_active = true
      customer.save!

      previous_cid = session_cid.to_s
      CustomerSession.set_customer_id!(@session, @tenant_id, customer.id)

      if has_active_payment_methods?(customer) && previous_cid.present? && previous_cid != customer.id.to_s
        Payments::BindingStepUp.lock_payments!(@session, @tenant_id)
      end

      log_link!(
        session_customer_id: session_cid,
        otp_customer_id: customer.id,
        action: action,
        payment_methods_moved: payment_methods_moved
      )

      customer.id
    rescue PhoneNormalizer::Error => e
      raise Error, e.message
    rescue CustomerProfileMerger::Error => e
      raise Error, e.message
    rescue ActiveRecord::RecordInvalid => e
      raise Error, e.record.errors.full_messages.to_sentence.presence || e.message
    end

    private

    def occupied_verified_phone?(customer)
      return false if customer.blank?
      return false if customer.phone.blank?
      return false unless customer.phone_verified? || customer.verified?

      customer.phone != @phone
    end

    def has_active_payment_methods?(customer)
      MobilePaymentMethod.where(customer_id: customer.id, is_active: true).exists?
    end

    def deactivate_empty_guest!(customer)
      return if has_active_payment_methods?(customer)
      return if Order.where(customer_id: customer.id).exists?

      customer.update_columns(is_active: false)
    end

    def log_link!(session_customer_id:, otp_customer_id:, action:, payment_methods_moved:)
      Rails.logger.info(
        {
          event: "shop.otp_profile_link",
          session_customer_id: session_customer_id,
          otp_customer_id: otp_customer_id,
          action: action,
          payment_methods_moved: payment_methods_moved
        }.to_json
      )
    end
  end
end
