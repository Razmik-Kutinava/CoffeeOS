# frozen_string_literal: true

require "test_helper"

class Shop::PhoneVerifiedCustomerLinkerTest < ActiveSupport::TestCase
  include TestFactories

  setup do
    @tenant = create_tenant!
    @session = {}
    @phone = "+79005556677"
  end

  test "creates customer by phone" do
    cid = Shop::PhoneVerifiedCustomerLinker.link!(
      session: @session,
      tenant_id: @tenant.id,
      phone: @phone,
      via: "sms"
    )
    assert cid.present?
    customer = MobileCustomer.find(cid)
    assert_equal @phone, customer.phone
    assert_equal cid, Shop::CustomerSession.customer_id(@session, @tenant.id)
  end

  test "callcheck records phone_verified_via=callcheck and phone_verified_at" do
    freeze_time do
      cid = Shop::PhoneVerifiedCustomerLinker.link!(
        session: @session, tenant_id: @tenant.id, phone: "8 (900) 555-66-77", via: "callcheck"
      )
      customer = MobileCustomer.find(cid)
      assert customer.phone_verified?
      assert customer.verified?
      assert_equal "callcheck", customer.phone_verified_via
      assert_equal Time.current, customer.phone_verified_at
      assert_equal @phone, customer.phone
    end
  end

  test "sms records phone_verified_via=sms and refreshes phone_verified_at on re-verify" do
    cid = Shop::PhoneVerifiedCustomerLinker.link!(
      session: @session, tenant_id: @tenant.id, phone: @phone, via: "callcheck"
    )
    travel 1.day do
      Shop::PhoneVerifiedCustomerLinker.link!(session: {}, tenant_id: @tenant.id, phone: @phone, via: "sms")
      customer = MobileCustomer.find(cid)
      assert_equal "sms", customer.phone_verified_via
      assert_in_delta Time.current, customer.phone_verified_at, 1.second
    end
  end

  test "rejects unknown verification method" do
    assert_raises(Shop::PhoneVerifiedCustomerLinker::Error) do
      Shop::PhoneVerifiedCustomerLinker.link!(session: @session, tenant_id: @tenant.id, phone: @phone, via: "email")
    end
  end

  test "attaches phone to session customer that has email" do
    email = "link-phone-#{SecureRandom.hex(3)}@example.com"
    existing = MobileCustomer.create!(email: email, first_name: "Гость", is_active: true)
    Shop::CustomerSession.set_customer_id!(@session, @tenant.id, existing.id)

    cid = Shop::PhoneVerifiedCustomerLinker.link!(
      session: @session,
      tenant_id: @tenant.id,
      phone: @phone,
      via: "sms"
    )
    assert_equal existing.id, cid
    assert_equal @phone, existing.reload.phone
    assert_equal email, existing.email
    assert_equal "sms", existing.phone_verified_via
  end

  # V3-SEC-OTP-MERGE: switch to OTP profile — do NOT absorb donor cards into guest session.
  test "switches session to existing phone customer instead of absorbing into guest" do
    guest = MobileCustomer.create!(email: "guest-#{SecureRandom.hex(3)}@example.com", first_name: "Гость", is_active: true)
    Shop::CustomerSession.set_customer_id!(@session, @tenant.id, guest.id)

    phone_customer = MobileCustomer.create!(
      phone: @phone,
      first_name: "Phone",
      is_active: true,
      phone_verified: true
    )
    card = MobilePaymentMethod.create!(
      customer_id: phone_customer.id,
      payment_type: "card",
      card_token: "rebill-otp-#{SecureRandom.hex(4)}",
      card_masked: "4300****0777",
      card_brand: "MIR",
      is_active: true,
      is_default: true
    )

    cid = Shop::PhoneVerifiedCustomerLinker.link!(
      session: @session,
      tenant_id: @tenant.id,
      phone: @phone,
      via: "callcheck"
    )

    assert_equal phone_customer.id, cid
    assert_equal phone_customer.id, Shop::CustomerSession.customer_id(@session, @tenant.id)
    assert_equal phone_customer.id, card.reload.customer_id
    assert_equal 0, MobilePaymentMethod.where(customer_id: guest.id).count
    assert Payments::BindingStepUp.requires_step_up?(
      phone_customer.reload,
      session: @session,
      tenant_id: @tenant.id
    )
  end

  # TASK_123 Subtask 2: новый телефон при занятой verified-сессии не перезаписывает A.
  test "TASK_123 new phone on occupied verified session creates a separate customer" do
    phone_a = "+7900#{rand(1_000_000..9_999_999)}"
    phone_b = "+7901#{rand(1_000_000..9_999_999)}"
    a_id = Shop::PhoneVerifiedCustomerLinker.link!(
      session: @session, tenant_id: @tenant.id, phone: phone_a, via: "sms"
    )
    3.times do |i|
      MobilePaymentMethod.create!(
        customer_id: a_id,
        payment_type: "card",
        card_token: "rebill-a-#{i}-#{SecureRandom.hex(3)}",
        card_masked: "*200#{i}",
        card_brand: "MIR",
        is_active: true,
        is_default: i.zero?
      )
    end

    b_id = Shop::PhoneVerifiedCustomerLinker.link!(
      session: @session, tenant_id: @tenant.id, phone: phone_b, via: "sms"
    )

    refute_equal a_id, b_id, "[TDD] B должен получить собственный customer_id"
    assert_equal phone_a, MobileCustomer.find(a_id).phone
    assert_equal phone_b, MobileCustomer.find(b_id).phone
    assert_equal b_id, Shop::CustomerSession.customer_id(@session, @tenant.id)
    assert_equal 3, MobilePaymentMethod.where(customer_id: a_id, is_active: true).count
    assert_equal 0, MobilePaymentMethod.where(customer_id: b_id, is_active: true).count
  end

  test "TASK_123 switch to existing phone customer keeps both card lists" do
    phone_a = "+7902#{rand(1_000_000..9_999_999)}"
    phone_b = "+7903#{rand(1_000_000..9_999_999)}"
    a = MobileCustomer.create!(phone: phone_a, first_name: "A", is_active: true, phone_verified: true)
    b = MobileCustomer.create!(phone: phone_b, first_name: "B", is_active: true, phone_verified: true)
    card_a = MobilePaymentMethod.create!(
      customer_id: a.id, payment_type: "card", card_token: "rebill-keep-a-#{SecureRandom.hex(3)}",
      card_masked: "*1111", card_brand: "MIR", is_active: true, is_default: true
    )
    card_b = MobilePaymentMethod.create!(
      customer_id: b.id, payment_type: "card", card_token: "rebill-keep-b-#{SecureRandom.hex(3)}",
      card_masked: "*2222", card_brand: "MIR", is_active: true, is_default: true
    )
    Shop::CustomerSession.set_customer_id!(@session, @tenant.id, a.id)

    cid = Shop::PhoneVerifiedCustomerLinker.link!(
      session: @session, tenant_id: @tenant.id, phone: phone_b, via: "callcheck"
    )

    assert_equal b.id, cid
    assert_equal a.id, card_a.reload.customer_id
    assert_equal b.id, card_b.reload.customer_id
    assert_equal 1, MobileCustomer.where(phone: phone_b).count
  end
end
