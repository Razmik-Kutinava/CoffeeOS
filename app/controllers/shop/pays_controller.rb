# frozen_string_literal: true

module Shop
  # Полный переход на форму банка. Клиент знает только id заказа.
  class PaysController < Shop::BaseController
    include Shop::Api::OrderOwnership

    around_action :with_shop_tenant!

    def show
      order = find_visible_order!(params[:order_id])
      url = stored_payment_url(order)
      result = Payments::PaymentFormRedirect.call(url)
      if result.status == :redirect
        Rails.logger.info("[PaymentForm] redirect order=#{order.id} host=#{result.host}")
        redirect_to result.url, allow_other_host: true, status: :found
      else
        render :unavailable, status: :unprocessable_entity, layout: false
      end
    rescue ActiveRecord::RecordNotFound
      render :unavailable, status: :not_found, layout: false
    end

    private

    def stored_payment_url(order)
      payment = order.payments.order(created_at: :desc).detect { |item| item.pending? || item.processing? }
      data = payment&.provider_data
      return "" unless data.is_a?(Hash)

      data["payment_url"].to_s
    end

    def with_shop_tenant!
      tenant = resolved_shop_tenant
      unless tenant
        render :unavailable, status: :not_found, layout: false
        return
      end

      @shop_tenant = tenant
      previous_tenant_id = Current.tenant_id
      Current.tenant_id = tenant.id
      conn = ActiveRecord::Base.connection
      previous_guc = conn.select_value("SELECT current_setting('app.current_tenant_id', true)")
      conn.execute("SET app.current_tenant_id = #{conn.quote(tenant.id.to_s)}")
      yield
    ensure
      Current.tenant_id = previous_tenant_id if defined?(previous_tenant_id)
      reset_guc(conn, previous_guc) if defined?(conn) && conn
    end

    def resolved_shop_tenant
      tid = resolved_shop_tenant_id
      return nil if tid.blank?

      Tenant.find_by(id: tid)
    end

    def reset_guc(conn, previous_guc)
      if previous_guc.present?
        conn.execute("SET app.current_tenant_id = #{conn.quote(previous_guc)}")
      else
        conn.execute("RESET app.current_tenant_id")
      end
    rescue StandardError => e
      Rails.logger.warn("[Shop::PaysController] tenant GUC reset failed: #{e.class}")
    end
  end
end
