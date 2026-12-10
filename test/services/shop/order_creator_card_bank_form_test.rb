# frozen_string_literal: true

require "test_helper"

class Shop::OrderCreatorCardBankFormTest < ActiveSupport::TestCase
  include TestFactories

  setup do
    @tenant = create_tenant!
    Current.tenant_id = @tenant.id
    category = create_category!
    @product = create_product!(category: category)
    enable_product_for_tenant!(tenant: @tenant, product: @product, price: 200)

    @old_simulate = ENV["SHOP_SIMULATE_PAYMENT"]
    @old_tax = ENV["TBANK_TAXATION"]
    @old_vat = ENV["TBANK_TAX"]
    ENV["SHOP_SIMULATE_PAYMENT"] = "0"
    ENV["TBANK_TAXATION"] = "usn_income"
    ENV["TBANK_TAX"] = "none"
    ENV["TBANK_TERMINAL_KEY"] ||= "TestTerminal"
    ENV["TBANK_PASSWORD"] ||= "TestPassword"

    @init_calls = []
    @fail_recurrent = false
    @fake = Object.new
    owner = self
    @fake.define_singleton_method(:init_payment) do |**kwargs|
      calls = owner.instance_variable_get(:@init_calls)
      calls << kwargs
      if kwargs[:recurrent] && owner.instance_variable_get(:@fail_recurrent)
        raise Payments::TbankAdapter::ApiError.new(error_code: "3013", message: "Recurrent unavailable")
      end
      {
        provider_payment_id: "pid-card-#{calls.size}",
        payment_url: "https://pay.tbank.ru/form-#{calls.size}"
      }
    end
    @bank_status = "NEW"
    @state_error = false
    @cancel_calls = []
    @fake.define_singleton_method(:get_payment_state) do |payment_id:|
      raise Payments::TbankAdapter::Error, "timeout" if owner.instance_variable_get(:@state_error)

      { "Success" => true, "Status" => owner.instance_variable_get(:@bank_status),
        "PaymentId" => payment_id.to_s, "Amount" => 20_000 }
    end
    @fake.define_singleton_method(:cancel_payment) do |payment_id:|
      owner.instance_variable_get(:@cancel_calls) << payment_id.to_s
      { "Success" => true, "Status" => "CANCELED", "PaymentId" => payment_id.to_s }
    end
    @fake.define_singleton_method(:confirm_payment) do |payment_id:|
      { "Success" => true, "Status" => "CONFIRMED", "PaymentId" => payment_id.to_s, "Amount" => 20_000 }
    end
    @original_new = Payments::TbankAdapter.method(:new)
    fake = @fake
    Payments::TbankAdapter.define_singleton_method(:new) { |*_a, **_k| fake }
  end

  teardown do
    Payments::TbankAdapter.define_singleton_method(:new, @original_new)
    ENV["SHOP_SIMULATE_PAYMENT"] = @old_simulate
    ENV["TBANK_TAXATION"] = @old_tax
    ENV["TBANK_TAX"] = @old_vat
    Current.reset
  end

  def session_with_cart
    {
      shop_cart: [
        { "product_id" => @product.id, "quantity" => 1, "selected_modifiers" => [] }
      ]
    }
  end

  def create_order!(save_card:)
    email = "card-bank-#{SecureRandom.hex(3)}@example.com"
    session = session_with_cart
    Shop::EmailVerificationSession.mark_verified!(session, @tenant.id, email)
    creator = Shop::OrderCreator.new(session, tenant: @tenant)
    order = creator.call!({
      payment_method: "card",
      email: email,
      name: "Card Bank",
      save_card: save_card
    })
    [ order, creator, session ]
  end

  test "card + save_card Init sends Recurrent=Y RedirectDueDate and returns payment_url" do
    order, creator, = create_order!(save_card: true)

    assert order.pending_payment?
    assert_equal "https://pay.tbank.ru/form-1", creator.payment_url
    assert_equal 1, @init_calls.size
    call = @init_calls.first
    assert_equal true, call[:recurrent]
    assert call[:customer_key].present?
    assert_match(/\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}[+-]\d{2}:\d{2}\z/, call[:redirect_due_date].to_s)

    payment = order.payments.order(created_at: :desc).first
    assert_equal true, ActiveModel::Type::Boolean.new.cast(payment.provider_data["save_card"])
    assert_equal "https://pay.tbank.ru/form-1", payment.provider_data["payment_url"]
    assert payment.provider_data["redirect_due_at"].present?
  end

  test "reuse pending keeps first save_card and returns stored payment_url without new Init" do
    order, creator, session = create_order!(save_card: true)
    payment = order.payments.order(created_at: :desc).first
    assert_equal true, ActiveModel::Type::Boolean.new.cast(payment.provider_data["save_card"])

    # Корзина снова (после первого заказа clear не было — pending)
    session[:shop_cart] = [
      { "product_id" => @product.id, "quantity" => 1, "selected_modifiers" => [] }
    ]
    Shop::PendingOrderSession.set!(session, @tenant.id, order.id)

    creator2 = Shop::OrderCreator.new(session, tenant: @tenant)
    reused = creator2.call!({
      payment_method: "card",
      email: order.customer.email,
      name: "Card Bank",
      save_card: false # гость снял чекбокс — игнорируем
    })

    assert_equal order.id, reused.id
    assert_equal 1, @init_calls.size, "must not re-Init when pid+url present"
    assert_equal "https://pay.tbank.ru/form-1", creator2.payment_url
    payment.reload
    assert_equal true, ActiveModel::Type::Boolean.new.cast(payment.provider_data["save_card"]),
                 "first Init save_card must stick"
  end

  def reuse!(order, session)
    session[:shop_cart] = [
      { "product_id" => @product.id, "quantity" => 1, "selected_modifiers" => [] }
    ]
    Shop::PendingOrderSession.set!(session, @tenant.id, order.id)
    creator = Shop::OrderCreator.new(session, tenant: @tenant)
    reused = creator.call!({
      payment_method: "card",
      email: order.customer.email,
      name: "Card Bank",
      save_card: false
    })
    [ reused, creator ]
  end

  def expire_form!(payment)
    payment.update_columns(
      provider_data: payment.provider_data.merge("redirect_due_at" => 5.minutes.ago.iso8601)
    )
  end

  test "expired form + bank NEW cancels old pid and re-Inits with first save_card" do
    order, _creator, session = create_order!(save_card: true)
    payment = order.payments.order(created_at: :desc).first
    expire_form!(payment)

    reused, creator2 = reuse!(order, session)

    assert_equal order.id, reused.id
    assert_equal [ "pid-card-1" ], @cancel_calls
    assert_equal 2, @init_calls.size
    assert_equal true, @init_calls.last[:recurrent], "first Init save_card must stick"
    assert_equal "https://pay.tbank.ru/form-2", creator2.payment_url
    assert_equal "pid-card-2", payment.reload.provider_payment_id
  end

  test "expired form + bank CONFIRMED does not cancel, does not re-Init, keeps order" do
    order, _creator, session = create_order!(save_card: true)
    payment = order.payments.order(created_at: :desc).first
    expire_form!(payment)
    @bank_status = "CONFIRMED"

    assert_raises(Shop::OrderCreator::PreviousPaymentLive) { reuse!(order, session) }

    assert_empty @cancel_calls
    assert_equal 1, @init_calls.size
    assert_not_equal "cancelled", order.reload.status
  end

  test "expired form + GetState error is fail-closed: no cancel, order stays pending" do
    order, _creator, session = create_order!(save_card: true)
    payment = order.payments.order(created_at: :desc).first
    expire_form!(payment)
    @state_error = true

    assert_raises(Shop::OrderCreator::PreviousPaymentLive) { reuse!(order, session) }

    assert_empty @cancel_calls
    assert_equal 1, @init_calls.size
    assert_equal "pending_payment", order.reload.status
    assert_equal "pid-card-1", payment.reload.provider_payment_id
  end

  test "pid without stored PaymentURL (e.g. SBP Init) re-Inits for card bank form" do
    order, _creator, session = create_order!(save_card: false)
    payment = order.payments.order(created_at: :desc).first
    payment.update_columns(
      provider_payment_id: "pid-sbp",
      provider_data: { "save_card" => false }
    )

    _reused, creator2 = reuse!(order, session)

    assert_equal [ "pid-sbp" ], @cancel_calls
    assert_equal 2, @init_calls.size
    assert creator2.payment_url.present?, "card bank form must get a PaymentURL"
  end

  test "Init Recurrent ApiError retries without Recurrent and stamps save_card false" do
    @fail_recurrent = true
    order, creator, = create_order!(save_card: true)

    assert_equal 2, @init_calls.size
    assert_equal true, @init_calls[0][:recurrent]
    assert_equal false, @init_calls[1][:recurrent]
    assert_equal "https://pay.tbank.ru/form-2", creator.payment_url

    payment = order.payments.order(created_at: :desc).first
    assert_equal false, ActiveModel::Type::Boolean.new.cast(payment.provider_data["save_card"])
  end
end
