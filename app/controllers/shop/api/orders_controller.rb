# frozen_string_literal: true

module Shop
  module Api
    class OrdersController < Shop::Api::BaseController
      include Shop::Api::OperatingHoursGuard
      include Shop::Api::OrderOwnership

      before_action :reject_orders_when_closed!, only: [ :create ]

      def create
        Shop::PaymentConfig.validate_online_payment_method!(order_params[:payment_method])
        Rails.logger.info("[Shop::Order] Creating order for tenant #{@shop_tenant.id}, email: #{order_params[:email]}")
        creator = Shop::OrderCreator.new(session, tenant: @shop_tenant, request: request)
        order = creator.call!(order_params.to_h.symbolize_keys)
        Rails.logger.info("[Shop::Order] Order created: #{order.id}, total: #{order.final_amount}, status: #{order.status}")
        render json: order_create_json(order, creator)
      rescue Payments::TbankAdapter::Unavailable => e
        render json: {
          error: "Не удалось связаться с банком. Повторите попытку.",
          status: 503,
          kind: "payment_gateway_unavailable",
          reason: e.reason,
          alternatives: Shop::PaymentConfig.connected_alternatives
        }, status: :service_unavailable
      rescue Shop::OrderCreator::Error => e
        Rails.logger.error("[Shop::Order] Failed to create order: #{e.message}")
        render json: { error: e.message, status: 422 }, status: :unprocessable_entity
      end

      def repeat_preview
        cid = Shop::CustomerSession.customer_id(session, @shop_tenant.id)
        return head :unauthorized if cid.blank?

        # TASK_121 Subtask 8: чтение как #show (сеть CODE:BLACK); цены — текущая точка.
        order = Shop::CodeBlackCrossPointOrders
          .new(current_tenant: @shop_tenant, customer_id: cid)
          .find_order!(params[:id])
        payload = Shop::HistoryRepeatPreview.new(order: order, tenant_id: @shop_tenant.id).call
        render json: payload
      rescue ActiveRecord::RecordNotFound
        render_order_not_found!
      end

      def show
        try_reconnect_from_params!
        cid = Shop::CustomerSession.customer_id(session, @shop_tenant.id)
        return head :unauthorized if cid.blank?

        order = Shop::CodeBlackCrossPointOrders
          .new(current_tenant: @shop_tenant, customer_id: cid)
          .find_order!(params[:id])

        Rails.logger.info("[Shop::Order] Viewing order #{order.id} by customer #{cid}")
        render json: order_json(order)
      rescue ActiveRecord::RecordNotFound
        Rails.logger.warn("[Shop::Order] Order not found: #{params[:id]}")
        render json: { error: "Order not found", status: 404 }, status: :not_found
      end

      def abandon
        try_reconnect_from_params!
        order = Order.where(tenant_id: @shop_tenant.id, source: :mobile).find(params[:id])
        unless order_visible_to_session?(order)
          return render json: { error: "Order not found", status: 404 }, status: :not_found
        end

        if order.pending_payment?
          payment = order.payments.find_by(status: :pending) || order.payments.order(created_at: :desc).first
          Shop::PaymentFailureJournal.record!(
            order: order,
            payment: payment,
            reason: :guest_abandon,
            source: :customer,
            details: { trigger: "abandon_api" }
          )
          Shop::PendingOrderSession.clear!(session, @shop_tenant.id)
        end

        render json: { order_id: order.id, status: order.status }
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Order not found", status: 404 }, status: :not_found
      end

      def cancel
        order = Order.where(tenant_id: @shop_tenant.id, source: :mobile).find(params[:id])
        unless order_visible_to_session?(order)
          return render json: { error: "Order not found", status: 404 }, status: :not_found
        end

        order = Shop::GuestOrderCancellationService.new(
          order: order,
          session: session,
          tenant_id: @shop_tenant.id,
          request_id: request.request_id
        ).call!

        render json: order_json(order)
      rescue Shop::GuestOrderCancellationService::Error => e
        render json: { error: e.message, status: 422 }, status: :unprocessable_entity
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Order not found", status: 404 }, status: :not_found
      end

      def finalize
        order = Order.where(tenant_id: @shop_tenant.id, source: :mobile).find(params[:id])
        unless order_visible_to_session?(order)
          return render json: { error: "Order not found", status: 404 }, status: :not_found
        end

        payment = order.payments.where(provider: "tbank").order(created_at: :desc).first
        if payment && Payments::SavedCardStore.allowed_for?(payment)
          Payments::TbankPaymentSync.sync_order_for_rebill!(order: order)
        else
          Payments::TbankPaymentSync.sync_order!(order: order)
        end
        order.reload

        if order.accepted?
          Shop::CartService.new(session, @shop_tenant.id).clear!
          Shop::PendingOrderSession.clear!(session, @shop_tenant.id)
        end

        payload = order_json(order).merge(payment_settled: order.accepted?)

        render json: payload
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Order not found", status: 404 }, status: :not_found
      end

      def history
        try_reconnect_from_params!
        cid = Shop::CustomerSession.customer_id(session, @shop_tenant.id)
        if cid.blank?
          return render json: []
        end

        page = [ params[:page].to_i, 1 ].max
        raw = params[:per_page].presence&.to_i
        per_page = raw.nil? || raw < 1 ? 20 : [ raw, 50 ].min
        since = ActiveModel::Type::Boolean.new.cast(params[:today]) ? Time.zone.today.beginning_of_day : nil
        cross = Shop::CodeBlackCrossPointOrders.new(current_tenant: @shop_tenant, customer_id: cid)
        orders = cross.history_orders(page: page, per_page: per_page, since: since)

        render json: orders.map { |o|
          first_item = o.order_items.first
          {
            id: o.id,
            order_number: o.order_number,
            title: first_item&.product_name.presence || "Заказ",
            status: o.status,
            total: o.final_amount.to_f,
            created_at: o.created_at.iso8601,
            items_count: o.order_items.size,
            tenant: cross.tenant_json(o.tenant)
          }
        }
      end

      # #35 A3 + #36 A1/A2 — активные заказы: status sheet + чек (items/mods/totals)
      # #42/#43: только «свежие» — иначе June accepted залипают в sheet и гасят «повторить».
      ACTIVE_ORDERS_WINDOW = Shop::CustomerFrequentProductsService::ACTIVE_ORDERS_WINDOW

      def active
        cid = Shop::CustomerSession.customer_id(session, @shop_tenant.id)
        if cid.blank?
          return render json: { orders: [] }
        end

        orders = Order.where(
          tenant_id: @shop_tenant.id,
          customer_id: cid,
          source: :mobile,
          # accepted|preparing|ready — карточка на главном до крестика гостя.
          # issued/closed/cancelled в выборку не входят.
          status: %w[accepted preparing ready]
        ).where("orders.created_at >= ?", ACTIVE_ORDERS_WINDOW.ago)
          .includes(:order_items).order(created_at: :desc)

        render json: {
          orders: Shop::ActiveOrdersPresenter.list(orders, tenant: @shop_tenant)
        }
      end

      # #37 — скачать .pkpass для Apple Wallet (simulate stub или signed bytes).
      def wallet_pass
        order = Order.where(tenant_id: @shop_tenant.id, source: :mobile).find(params[:id])
        unless order_visible_to_session?(order)
          return render json: { error: "Order not found", status: 404 }, status: :not_found
        end

        result = Shop::AppleWallet::PassUpdater.call!(order: order)
        bytes = result.dig(:built, :bytes).to_s
        send_data bytes,
                  type: "application/vnd.apple.pkpass",
                  disposition: "attachment",
                  filename: "order-#{order.id}.pkpass"
      rescue Shop::AppleWallet::UnavailableError, Shop::AppleWallet::GenerationError => e
        render json: { error: e.message, status: 500 }, status: :internal_server_error
      rescue ActiveRecord::RecordNotFound
        render json: { error: "Order not found", status: 404 }, status: :not_found
      end

      private

      def order_create_json(order, creator)
        bank_form = Shop::PaymentConfig.new_card_bank_form? &&
          order_params[:payment_method].to_s.downcase == "card"
        payload = {
          order_id: order.id,
          total: order.final_amount.to_f,
          discount: order.discount_amount.to_f,
          status: order.status,
          payment_url: bank_form ? nil : creator.payment_url,
          reconnect_token: Shop::GuestOrderReconnect.token_for(order)
        }
        payload.delete(:payment_url) if bank_form

        if creator.provider_payment_id.present?
          payload[:provider_payment_id] = creator.provider_payment_id
          payload[:payment_iframe] = false
        end

        payload
      end

      def order_params
        params.permit(
          :name, :email, :phone, :comment, :is_car_pickup, :car_number,
          :promo_code, :payment_method, :pickup_time, :client_order_uuid, :save_card,
          :defer_payment_init
        )
      end

      def try_reconnect_from_params!
        order_id = params[:order_id].presence || params[:id].presence
        token = params[:reconnect_token].presence
        return if order_id.blank? || token.blank?

        Shop::GuestOrderReconnect.bind!(
          session,
          tenant_id: @shop_tenant.id,
          order_id: order_id,
          token: token
        )
      end

      def order_json(order)
        {
          id: order.id,
          order_number: order.order_number,
          total: order.final_amount.to_f,
          status: order.status,
          discount_amount: order.discount_amount.to_f,
          payment_settled: !order.pending_payment?,
          fiscal_expected: order.payments.any? { |p| p.provider.to_s == "tbank" },
          created_at: order.created_at.iso8601,
          reconnect_token: Shop::GuestOrderReconnect.token_for(order),
          tenant: order_tenant_json(order),
          **Shop::OrderCancellationPresenter.meta_for(order),
          fiscal_receipts: fiscal_receipts_json(order),
          items: order.order_items.map do |item|
            {
              product_id: item.product_id,
              product_name: item.product_name,
              quantity: item.quantity,
              price: item.unit_price.to_f,
              selected_modifiers: item.modifier_options&.dig("selected_modifiers") || [],
              line_total: item.total_price.to_f
            }
          end
        }
      end

      def fiscal_receipts_json(order)
        order.fiscal_receipts.order(created_at: :asc).map do |r|
          data = r.receipt_data.is_a?(Hash) ? r.receipt_data : {}
          {
            id: r.id,
            operation_type: r.type,
            url: data["Url"].presence,
            fn_number: data["FnNumber"].presence,
            fiscal_document_number: data["FiscalDocumentNumber"],
            fiscal_document_attribute: data["FiscalDocumentAttribute"],
            type_label: data["Type"].presence,
            received_at: (r.confirmed_at || r.created_at)&.iso8601
          }
        end
      end

      def tenant_pickup_json
        {
          name: @shop_tenant.name,
          address: @shop_tenant.address,
          city: @shop_tenant.city
        }
      end

      # TASK_116: метка точки заказа (не текущей витрины); city/address сохранены для старых клиентов.
      def order_tenant_json(order)
        tenant = order.tenant || @shop_tenant
        Shop::CodeBlackCrossPointOrders
          .new(current_tenant: @shop_tenant, customer_id: nil)
          .tenant_json(tenant)
          .merge(address: tenant.address, city: tenant.city)
      end
    end
  end
end
