# frozen_string_literal: true

module Shop
  class OrderCreator
    class Error < StandardError
      attr_reader :step_up_required

      def initialize(message = nil, step_up_required: false)
        @step_up_required = step_up_required
        super(message)
      end
    end

    # TASK_93-E: peer won the client_order_uuid race — return existing, do not create items/payment.
    class ClientOrderReused < StandardError
      attr_reader :order

      def initialize(order)
        @order = order
        super("client_order_uuid already exists")
      end
    end

    # Старый pid мог быть оплачен или статус неизвестен — заказ не отменяем, новый Init не делаем.
    class PreviousPaymentLive < Error; end

    PAID_AT_BANK_STATUSES = %w[AUTHORIZED CONFIRMED].freeze

    attr_reader :payment_url, :provider_payment_id, :card_binding

    def initialize(session, tenant:, request: nil)
      @session = session
      @tenant = tenant
      @request = request
      @order_source = :mobile
    end

    def call!(params, gateway: true)
      resolve_kiosk_channel!
      if params[:client_order_uuid].present?
        existing = find_client_order_duplicate!(params[:client_order_uuid])
        return existing if existing
      end

      cart_data = Shop::CartService.new(@session, @tenant.id).json_lines
      raise Error, "Корзина пуста" if cart_data[:items].empty?

      reused = find_reusable_pending_order!(cart_data, params)
      if reused
        attach_client_order_uuid!(reused, params[:client_order_uuid])
        return reused
      end

      subtotal = BigDecimal(cart_data[:total].to_s)
      discount = promo_discount(subtotal, params)
      total = (subtotal - discount).round(2)
      raise Error, "Сумма заказа некорректна" if total < 0

      payment_method = map_payment_method(params[:payment_method])
      PaymentConfig.validate_online_payment_method!(params[:payment_method])

      customer = find_or_create_customer!(params)

      save_card = ActiveModel::Type::Boolean.new.cast(params.fetch(:save_card, false))
      save_sbp = ActiveModel::Type::Boolean.new.cast(params.fetch(:save_sbp_account, false))
      bind_requested = save_card || save_sbp
      base_discount = discount
      priced = Payments::GrowthPromo.price!(
        subtotal: subtotal,
        discount: discount,
        tenant: @tenant,
        customer: customer,
        bind_requested: bind_requested
      )
      discount = priced[:discount_amount]
      total = priced[:final_amount]
      growth_intent = priced[:growth_intent]

      flow = payment_flow(payment_method)

      order = nil
      payment = nil
      begin
        ActiveRecord::Base.transaction do
          # В1 гибрид смены: витрина/shop не привязана к CashShift (cash_shift_id остаётся NULL).
          # Barista POS — только через OrderCreationService с открытой сменой. См. docs/operations/milestones/veha_1/reference/ORDER_ENTRY_AUDIT.md.
          order = create_shop_order!(
            customer: customer,
            params: params,
            flow: flow,
            subtotal: subtotal,
            discount: discount,
            total: total
          )

          if growth_intent && !Payments::GrowthPromo.reserve!(customer: customer, order: order)
            growth_intent = false
            discount = base_discount
            total = priced[:cart_total_before]
            order.update!(discount_amount: discount, final_amount: total)
          end

        product_ids = cart_data[:items].map { |line| line[:product_id] }.uniq
        products_by_id = Product.where(id: product_ids).index_by(&:id)
        available_product_ids = shop_available_product_ids(product_ids)

        cart_data[:items].each do |line|
          product = products_by_id[line[:product_id]]
          raise Error, "Товар не найден. Обновите корзину." unless product
          # BUG-020 FIX: Перепроверяем доступность товара внутри транзакции перед созданием заказа.
          unless available_product_ids.include?(product.id)
            raise Error, "Товар '#{product.name}' стал недоступен. Обновите корзину."
          end
          unit = BigDecimal(line[:unit_total].to_s)
          qty = line[:quantity].to_i
          OrderItem.create!(
            order_id: order.id,
            product_id: product.id,
            product_name: product.name,
            quantity: qty,
            unit_price: unit,
            total_price: unit * qty,
            modifier_options: {
              "selected_modifiers" => line[:selected_modifiers],
              "removed_modifiers" => line[:removed_modifiers] || []
            }
          )
        end

        OrderStatusLog.create!(
          order_id: order.id,
          status_from: :pending_payment,
          status_to: flow[:order_status],
          source: :customer,
          comment: flow[:comment]
        )

        payment = Payment.create!(
          order_id: order.id,
          tenant_id: @tenant.id,
          amount: total,
          method: payment_method,
          provider: "shop",
          status: flow[:payment_status],
          paid_at: flow[:paid_at],
          provider_data: {
            "save_card" => save_card,
            "save_sbp_account" => save_sbp,
            "growth_promo_intent" => growth_intent,
            "cart_total_before_growth" => priced[:cart_total_before].to_s
          }
        )

        begin
          Inventory::OrderRecipeDeduction.call!(order: order.reload) if flow[:order_status] == :accepted
        rescue Inventory::OrderRecipeDeduction::Error => e
          # TASK_93-A: склад не откатывает accepted/оплату (soft-fail + audit внутри deduction).
          Rails.logger.error("[Shop::OrderCreator] stock soft-fail: #{e.message}")
        end

        bind_customer!(customer.id)
        clear_cart! if flow[:order_status] == :accepted
      end
      rescue ClientOrderReused => e
        # TASK_93-E / bugbot: never Init inside the rolled-back outer txn.
        # Race path looked up the peer with init:false; Init (if needed) runs here, after commit/rollback.
        return finalize_reused_client_order!(e.order, params, gateway: gateway)
      end

      # Quick Repeat: новый заказ меняет частоту покупок — сбрасываем кэш секции «повторить»
      Shop::CustomerFrequentProductsService.bust_cache!(tenant_id: @tenant.id, customer_id: customer.id)

      begin
        save_card = ActiveModel::Type::Boolean.new.cast(params.fetch(:save_card, false))
        # SBP deep link: Init+GetQr делает Shop::SbpPaymentInitiator (не PaymentURL iframe).
        # defer_payment_init: заказ без Init — Init/Charge делает widget_init / one_click
        defer_init = ActiveModel::Type::Boolean.new.cast(params.fetch(:defer_payment_init, false))
        if gateway && flow[:order_status] == :pending_payment && payment_method != :sbp && !defer_init
          init_gateway_payment!(order, payment, save_card: save_card)
        end
      rescue Payments::TbankAdapter::Error, Error => e
        void_pending_online_order!(order, payment)
        raise e
      rescue StandardError => e
        Rails.logger.error("[Shop::OrderCreator] gateway init failed: #{e.class}: #{e.message}")
        void_pending_online_order!(order, payment)
        raise Error, "Не удалось инициировать оплату. Попробуйте позже."
      end

      if order.pending_payment?
        Shop::PendingOrderSession.set!(@session, @tenant.id, order.id)
      else
        Shop::PendingOrderSession.clear!(@session, @tenant.id)
      end

      if order.accepted?
        order = order.reload
        Barista::OrderBoardBroadcaster.call(order: order, old_status: "pending_payment")
        Shop::GuestOrderBroadcaster.call(order: order, old_status: "pending_payment")
      end

      order
    end

    private

    # Имитация оплаты только при SHOP_SIMULATE_PAYMENT=1 (default 0). Prod: raise если включена.
    def simulate_shop_payment?
      PaymentConfig.simulate?
    end

    def payment_flow(payment_method)
      # SBP: всегда pending_payment — deep link через POST .../sbp/init (даже при SIMULATE).
      if payment_method == :sbp
        return {
          order_status: :pending_payment,
          payment_status: :pending,
          paid_at: nil,
          comment: "Ожидание подтверждения оплаты СБП (deep link / GetQr)"
        }
      end

      if simulate_shop_payment?
        return {
          order_status: :accepted,
          payment_status: :succeeded,
          paid_at: Time.current,
          comment: "Имитация оплаты #{payment_method} на витрине /shop (реальный шлюз — веха 2)"
        }
      end

      {
        order_status: :pending_payment,
        payment_status: :pending,
        paid_at: nil,
        comment: "Ожидание подтверждения оплаты #{payment_method}"
      }
    end

    def map_payment_method(raw)
      case raw.to_s.downcase
      when "cash" then :cash
      when "sbp" then :sbp
      when "apple_pay" then :apple_pay
      when "google_pay" then :google_pay
      else :card
      end
    end

    def promo_discount(subtotal, params)
      # BUG-004 FIX: Промокоды не реализованы — не применяем скидку.
      # Заглушка "10% на любой код" отключена во избежание финансовых потерь.
      0
    end

    # BUG-020 FIX: один запрос на все позиции корзины (FOR SHARE внутри транзакции OrderCreator).
    def shop_available_product_ids(product_ids)
      active_ids = Product.where(id: product_ids, is_active: true).pluck(:id)
      return [] if active_ids.empty?

      ProductTenantSetting
        .lock("FOR SHARE")
        .where(
          product_id: active_ids,
          tenant_id: @tenant.id,
          is_enabled: true,
          is_sold_out: false
        )
        .pluck(:product_id)
        .to_set
    end

    def shop_available_for_order?(product)
      return false unless product.is_active?

      ProductTenantSetting
        .lock("FOR SHARE")
        .exists?(product_id: product.id, tenant_id: @tenant.id, is_enabled: true, is_sold_out: false)
    end

    def void_pending_online_order!(order, payment)
      return unless order.pending_payment?

      order.update!(status: :cancelled)
      payment.update!(status: :failed) if payment.pending?
      Payments::GrowthPromo.release!(order)
      Shop::PendingOrderSession.clear!(@session, @tenant.id)
    rescue ActiveRecord::RecordInvalid => e
      Rails.logger.error("[Shop::OrderCreator] void_pending_online_order failed: #{e.message}")
    end

    def create_shop_order!(customer:, params:, flow:, subtotal:, discount:, total:)
      # TASK_93-E: requires_new savepoint — RecordNotUnique must not poison outer txn
      # (InFailedSqlTransaction / pool left in failed state).
      order = nil
      begin
        ActiveRecord::Base.transaction(requires_new: true) do
          order = Order.create!(
            tenant_id: @tenant.id,
            customer_id: customer.id,
            customer_name: customer.full_name.presence || params[:name].presence || "Гость",
            order_number: "",
            source: @order_source,
            status: flow[:order_status],
            total_amount: subtotal,
            discount_amount: discount,
            final_amount: total,
            promo_code_id: nil,
            client_order_uuid: params[:client_order_uuid].presence
          )
        end
      rescue ActiveRecord::RecordNotUnique
        order = nil
      end
      return order if order

      # init:false — T‑Bank HTTP must not run inside outer txn that ClientOrderReused aborts.
      dup = find_client_order_duplicate!(params[:client_order_uuid], init: false) ||
        raise(Error, "Заказ с таким идентификатором уже создан")
      raise ClientOrderReused.new(dup)
    end

    def find_client_order_duplicate!(client_order_uuid, init: true)
      return nil if client_order_uuid.blank?

      order = Order.where(
        tenant_id: @tenant.id,
        client_order_uuid: client_order_uuid,
        source: @order_source
      ).includes(:payments).first
      return nil unless order

      payment = order.payments.order(created_at: :desc).first
      if init && order.pending_payment? && payment&.pending?
        # save_card из params не перезаписывает intent первого Init (см. init_gateway_payment!).
        init_gateway_payment!(order, payment, save_card: false)
      end

      order
    rescue PreviousPaymentLive
      raise
    rescue Payments::TbankAdapter::Error, Error => e
      Rails.logger.warn("[Shop::OrderCreator] client_order_uuid reuse failed: #{e.message}")
      nil
    end

    # After ClientOrderReused: Init (if still needed) outside any open AR txn.
    def finalize_reused_client_order!(order, params, gateway: true)
      payment = order.payments.order(created_at: :desc).first
      defer_init = ActiveModel::Type::Boolean.new.cast(params.fetch(:defer_payment_init, false))
      payment_method = map_payment_method(params[:payment_method])
      if gateway && order.pending_payment? && payment&.pending? && payment_method != :sbp && !defer_init
        begin
          save_card = ActiveModel::Type::Boolean.new.cast(params.fetch(:save_card, false))
          init_gateway_payment!(order, payment, save_card: save_card)
        rescue Payments::TbankAdapter::Error, Error => e
          Rails.logger.warn("[Shop::OrderCreator] reuse Init after race failed: #{e.message}")
        end
      end
      order
    end

    def attach_client_order_uuid!(order, client_order_uuid)
      return order if client_order_uuid.blank? || order.client_order_uuid == client_order_uuid

      begin
        ActiveRecord::Base.transaction(requires_new: true) do
          order.update!(client_order_uuid: client_order_uuid)
        end
        order
      rescue ActiveRecord::RecordNotUnique
        find_client_order_duplicate!(client_order_uuid) || order
      end
    end

    def find_reusable_pending_order!(cart_data, params)
      return nil if simulate_shop_payment?

      pending_id = Shop::PendingOrderSession.order_id(@session, @tenant.id)
      return nil if pending_id.blank?

      order = Order.where(id: pending_id, tenant_id: @tenant.id, source: @order_source, status: :pending_payment)
        .includes(:payments)
        .first
      return nil unless order

      subtotal = BigDecimal(cart_data[:total].to_s)
      discount = promo_discount(subtotal, params)
      total = (subtotal - discount).round(2)
      return nil unless order.final_amount == total

      payment = order.payments.find { |p| p.pending? }
      return nil unless payment

      # Повторный клик: не затираем save_card первого Init; отдаём сохранённый PaymentURL.
      save_card = ActiveModel::Type::Boolean.new.cast(params.fetch(:save_card, false))
      init_gateway_payment!(
        order,
        payment,
        save_card: save_card,
        require_payment_url: card_bank_form_request?(params)
      )
      order
    rescue PreviousPaymentLive => e
      Rails.logger.warn("[Shop::OrderCreator] reuse pending order #{pending_id} kept: #{e.message}")
      raise
    rescue Payments::TbankAdapter::Error, Error => e
      Rails.logger.warn("[Shop::OrderCreator] reuse pending order #{pending_id} failed: #{e.message}")
      void_pending_online_order!(order, payment) if defined?(order) && order&.pending_payment?
      nil
    rescue StandardError => e
      Rails.logger.error("[Shop::OrderCreator] reuse pending order #{pending_id} failed: #{e.class}: #{e.message}")
      void_pending_online_order!(order, payment) if defined?(order) && order&.pending_payment?
      nil
    end

    def bind_customer!(customer_id)
      Shop::CustomerSession.set_customer_id!(@session, @tenant.id, customer_id)
    end

    def clear_cart!
      @session[Shop::CartService::SESSION_KEY] = []
    end

    def card_bank_form_request?(params)
      PaymentConfig.new_card_bank_form? &&
        map_payment_method(params[:payment_method]) == :card &&
        !ActiveModel::Type::Boolean.new.cast(params.fetch(:defer_payment_init, false))
    end

    def init_gateway_payment!(order, payment, save_card: false, require_payment_url: false)
      requested_save = ActiveModel::Type::Boolean.new.cast(save_card)
      data = payment.provider_data.is_a?(Hash) ? payment.provider_data.deep_dup : {}

      # TASK_93-E / E1: never overwrite a live provider_payment_id (webhook would be lost).
      # Intent save_card первого Init сохраняем: смена чекбокса между попытками игнорируется.
      if payment.provider_payment_id.present?
        @provider_payment_id = payment.provider_payment_id.to_s
        stored_url = data["payment_url"].to_s.presence
        due_ok = redirect_due_still_valid?(data["redirect_due_at"])

        if stored_url.present? && due_ok
          @payment_url = stored_url
          return
        end

        # Живой pid без URL / до due — не пересоздаём Init (webhook бы потерялся).
        # Исключение: форме банка нужен PaymentURL (pid от СБП / до RedirectDueDate) — через GetState.
        return if due_ok && !(require_payment_url && stored_url.blank?)

        # Срок формы истёк (или нет URL) — GetState, Cancel старого pid и новый Init;
        # save_card первого Init сохраняем.
        preserved_save = ActiveModel::Type::Boolean.new.cast(data.fetch("save_card", false))
        soft_cancel_expired_provider_payment!(payment)
        payment.reload
        requested_save = preserved_save
        # fall through to new Init below
      end

      stamp_save_card_intent!(payment, requested_save)
      use_save_card = requested_save
      @card_binding = false

      due_at = Shop::PaymentConfig.redirect_due_at
      redirect_due_date = Shop::PaymentConfig.format_redirect_due_date(due_at)
      result = init_with_recurrent_fallback!(
        order: order,
        payment: payment,
        recurrent: use_save_card,
        redirect_due_date: redirect_due_date
      )
      use_save_card = ActiveModel::Type::Boolean.new.cast(
        (payment.reload.provider_data.is_a?(Hash) ? payment.provider_data : {})["save_card"]
      )

      merged = (payment.provider_data.is_a?(Hash) ? payment.provider_data.deep_dup : {}).merge(
        "save_card" => use_save_card,
        "payment_url" => result[:payment_url],
        "redirect_due_at" => due_at.iso8601
      )
      payment.update_columns(
        provider: "tbank",
        provider_payment_id: result[:provider_payment_id],
        provider_data: merged
      )

      @payment_url = result[:payment_url]
      @provider_payment_id = result[:provider_payment_id]
    rescue Payments::TbankAdapter::Unavailable
      raise
    rescue Payments::TbankReceiptBuilder::Error => e
      raise Error, "Не удалось инициировать оплату: #{e.message}"
    rescue Payments::TbankAdapter::Error => e
      raise Error, "Не удалось инициировать оплату: #{e.message}"
    end

    # Recurrent=Y может вернуть ошибку магазина — гость всё равно должен оплатить без сохранения.
    def init_with_recurrent_fallback!(order:, payment:, recurrent:, redirect_due_date:)
      return_base_url = ENV.fetch("TBANK_RETURN_URL", @request&.base_url.to_s)
      notification_url = "#{return_base_url}/callbacks/tbank"
      customer_key = order.customer_id&.to_s
      receipt = Payments::TbankReceiptBuilder.for_order!(order)
      adapter = Payments::TbankAdapter.new

      adapter.init_payment(
        order: order,
        return_base_url: return_base_url,
        notification_url: notification_url,
        customer_key: customer_key,
        recurrent: recurrent,
        receipt: receipt,
        redirect_due_date: redirect_due_date
      )
    rescue Payments::TbankAdapter::ApiError => e
      raise e unless recurrent

      Rails.logger.warn(
        "[Shop::OrderCreator] Init Recurrent failed order=#{order.id}: #{e.error_code} #{e.message}; " \
        "retry without Recurrent"
      )
      stamp_save_card_intent!(payment, false)
      adapter.init_payment(
        order: order,
        return_base_url: return_base_url,
        notification_url: notification_url,
        customer_key: customer_key,
        recurrent: false,
        receipt: receipt,
        redirect_due_date: redirect_due_date
      )
    end

    def stamp_save_card_intent!(payment, save_card)
      data = (payment.provider_data.is_a?(Hash) ? payment.provider_data : {}).merge(
        "save_card" => ActiveModel::Type::Boolean.new.cast(save_card)
      )
      payment.update_columns(provider_data: data)
    end

    def redirect_due_still_valid?(redirect_due_at)
      return true if redirect_due_at.blank?

      Time.zone.parse(redirect_due_at.to_s) > Time.current
    rescue ArgumentError, TypeError
      false
    end

    def soft_cancel_expired_provider_payment!(payment)
      pid = payment.provider_payment_id.to_s.presence
      return if pid.blank?

      adapter = Payments::TbankAdapter.new
      ensure_previous_payment_not_paid!(payment, adapter, pid)

      begin
        adapter.cancel_payment(payment_id: pid)
      rescue Payments::TbankAdapter::Error => e
        Rails.logger.info(
          "[Shop::OrderCreator] soft Cancel expired payment=#{payment.id} pid=#{pid}: #{e.message}"
        )
      end

      data = payment.provider_data.is_a?(Hash) ? payment.provider_data.deep_dup : {}
      save_card = data["save_card"]
      data = data.except("payment_url", "redirect_due_at")
      data["save_card"] = save_card unless save_card.nil?
      data["expired_provider_payment_id"] = pid
      payment.update_columns(provider_payment_id: nil, provider_data: data)
    end

    # Fail-closed: без ответа GetState старый pid не отменяем (гость мог оплатить у дедлайна).
    def ensure_previous_payment_not_paid!(payment, adapter, pid)
      state = adapter.get_payment_state(payment_id: pid)
      status = state.is_a?(Hash) ? state["Status"].to_s.upcase : ""
      return unless PAID_AT_BANK_STATUSES.include?(status)

      begin
        Payments::TbankPaymentSync.new(payment: payment, adapter: adapter).sync!
      rescue StandardError => e
        Rails.logger.error(
          "[Shop::OrderCreator] sync paid previous payment=#{payment.id} failed: #{e.class}: #{e.message}"
        )
      end
      raise PreviousPaymentLive, "Оплата по заказу уже прошла — проверьте статус заказа"
    rescue Payments::TbankAdapter::Error => e
      Rails.logger.warn(
        "[Shop::OrderCreator] GetState before re-Init failed payment=#{payment.id} pid=#{pid}: #{e.message}"
      )
      raise PreviousPaymentLive, "Не удалось проверить прошлую оплату, попробуйте через минуту"
    end

    def find_or_create_customer!(params)
      Shop::CheckoutIdentity.find_or_create_for_order!(
        session: @session,
        tenant: @tenant,
        request: @request,
        params: params
      )
    rescue Shop::CheckoutIdentity::Error => e
      raise Error, e.message
    end

    def shop_browser_session_id
      @request&.session&.id&.to_s
    end

    def resolve_kiosk_channel!
      return unless @request

      channel = Devices::KioskOrderGuard.resolve(request: @request, tenant: @tenant)
      @order_source = channel.source
    end
  end
end
