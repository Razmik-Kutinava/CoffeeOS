# frozen_string_literal: true

require "test_helper"

class Shop::CustomerProfileMergerTest < ActiveSupport::TestCase
  include TestFactories

  setup do
    @tenant = create_tenant!
    @phone = "+7900#{rand(1000000..9999999)}"
    @email = "merge-#{SecureRandom.hex(3)}@example.com"
  end

  test "soft-merges donor into survivor without moving cards unless allow_payment_methods" do
    survivor = MobileCustomer.create!(
      phone: @phone,
      first_name: "Phone",
      is_active: true,
      phone_verified: true
    )
    donor = MobileCustomer.create!(
      email: @email,
      first_name: "Mail",
      is_active: true,
      email_verified: true
    )

    order = Order.create!(
      tenant: @tenant,
      customer_id: donor.id,
      order_number: "MRG-#{SecureRandom.hex(3)}",
      source: :mobile,
      status: :accepted,
      total_amount: 100,
      discount_amount: 0,
      final_amount: 100
    )
    card = MobilePaymentMethod.create!(
      customer_id: donor.id,
      payment_type: "card",
      card_token: "rebill-merge-#{SecureRandom.hex(4)}",
      card_masked: "4300****0777",
      card_brand: "MIR",
      is_active: true,
      is_default: true
    )
    cart = MobileCart.create!(
      customer_id: donor.id,
      tenant_id: @tenant.id,
      items: [ { "product_id" => SecureRandom.uuid, "quantity" => 1 } ],
      total_amount: 100
    )

    result = Shop::CustomerProfileMerger.merge!(survivor: survivor, donor: donor)

    assert_equal survivor.id, result.id
    survivor.reload
    donor.reload

    assert_equal @email, survivor.email
    assert survivor.email_verified
    assert_equal @phone, survivor.phone
    assert survivor.phone_verified

    assert_equal false, donor.is_active
    assert_nil donor.email
    assert_nil donor.phone
    assert_equal false, donor.email_verified
    assert_equal false, donor.phone_verified

    assert_equal survivor.id, order.reload.customer_id
    # V3-SEC-OTP-MERGE: cards stay on donor unless allow_payment_methods: true
    assert_equal donor.id, card.reload.customer_id
    assert_equal survivor.id, cart.reload.customer_id
  end

  test "moves payment methods only when allow_payment_methods true" do
    survivor = MobileCustomer.create!(
      phone: @phone,
      first_name: "Phone",
      is_active: true,
      phone_verified: true
    )
    donor = MobileCustomer.create!(
      email: @email,
      first_name: "Mail",
      is_active: true,
      email_verified: true
    )
    card = MobilePaymentMethod.create!(
      customer_id: donor.id,
      payment_type: "card",
      card_token: "rebill-allow-#{SecureRandom.hex(4)}",
      card_masked: "4300****0999",
      card_brand: "MIR",
      is_active: true,
      is_default: true
    )

    Shop::CustomerProfileMerger.merge!(survivor: survivor, donor: donor, allow_payment_methods: true)

    assert_equal survivor.id, card.reload.customer_id
  end

  test "clean attach email without donor when email free" do
    survivor = MobileCustomer.create!(
      phone: @phone,
      first_name: "Phone",
      is_active: true,
      phone_verified: true
    )

    result = Shop::CustomerProfileMerger.link_email!(survivor: survivor, email: @email)

    assert_equal survivor.id, result.id
    assert_equal @email, survivor.reload.email
    assert survivor.email_verified
  end

  test "T-K4a reassign_optional_table! raises for non-whitelisted table" do
    survivor = MobileCustomer.create!(phone: @phone, first_name: "S", is_active: true, phone_verified: true)
    donor = MobileCustomer.create!(email: @email, first_name: "D", is_active: true, email_verified: true)
    merger = Shop::CustomerProfileMerger.new(survivor: survivor, donor: donor)

    err = assert_raises(ArgumentError) { merger.send(:reassign_optional_table!, "orders") }
    assert_match(/not allowed|whitelist|optional/i, err.message)
  end

  test "T-K4b allowed optional tables still merge" do
    survivor = MobileCustomer.create!(phone: @phone, first_name: "S", is_active: true, phone_verified: true)
    donor = MobileCustomer.create!(email: @email, first_name: "D", is_active: true, email_verified: true)
    merger = Shop::CustomerProfileMerger.new(survivor: survivor, donor: donor)

    assert_nothing_raised do
      merger.send(:reassign_optional_table!, "order_feedback")
      merger.send(:reassign_optional_table!, "promo_code_usages")
    end
  end

  test "#71 P2 merge carries donor receipt_email when survivor has none [TDD]" do
    receipt = "rcpt-#{SecureRandom.hex(3)}@example.com"
    survivor = MobileCustomer.create!(phone: @phone, first_name: "S", is_active: true, phone_verified: true)
    donor = MobileCustomer.create!(email: @email, first_name: "D", is_active: true, email_verified: true,
                                   receipt_email: receipt)

    Shop::CustomerProfileMerger.merge!(survivor: survivor, donor: donor)

    assert_equal receipt, survivor.reload.receipt_email
  end

  test "#71 P2 merge keeps survivor receipt_email over donor [TDD]" do
    mine = "mine-#{SecureRandom.hex(3)}@example.com"
    survivor = MobileCustomer.create!(phone: @phone, first_name: "S", is_active: true, phone_verified: true,
                                      receipt_email: mine)
    donor = MobileCustomer.create!(email: @email, first_name: "D", is_active: true, email_verified: true,
                                   receipt_email: "donor-#{SecureRandom.hex(3)}@example.com")

    Shop::CustomerProfileMerger.merge!(survivor: survivor, donor: donor)

    assert_equal mine, survivor.reload.receipt_email
  end

  test "link_phone! records phone_verified_via=sms" do
    survivor = MobileCustomer.create!(email: @email, first_name: "S", is_active: true, email_verified: true)

    Shop::CustomerProfileMerger.link_phone!(survivor: survivor, phone: @phone)

    survivor.reload
    assert survivor.phone_verified?
    assert_equal "sms", survivor.phone_verified_via
    assert survivor.phone_verified_at.present?
  end

  test "merge carries donor phone verification source; donor cleared" do
    verified_at = 2.days.ago.change(usec: 0)
    survivor = MobileCustomer.create!(email: @email, first_name: "S", is_active: true, email_verified: true)
    donor = MobileCustomer.create!(phone: @phone, first_name: "D", is_active: true, phone_verified: true,
                                   phone_verified_at: verified_at, phone_verified_via: "callcheck")

    Shop::CustomerProfileMerger.merge!(survivor: survivor, donor: donor)

    survivor.reload
    assert_equal @phone, survivor.phone
    assert_equal "callcheck", survivor.phone_verified_via
    assert_equal verified_at, survivor.phone_verified_at
    donor.reload
    assert_nil donor.phone_verified_via
    assert_nil donor.phone_verified_at
  end

  test "legacy verified donor without source keeps NULL source on survivor" do
    survivor = MobileCustomer.create!(email: @email, first_name: "S", is_active: true, email_verified: true)
    donor = MobileCustomer.create!(phone: @phone, first_name: "D", is_active: true, phone_verified: true)

    Shop::CustomerProfileMerger.merge!(survivor: survivor, donor: donor)

    survivor.reload
    assert survivor.phone_verified?
    assert_nil survivor.phone_verified_via
    assert_nil survivor.phone_verified_at
  end
end
