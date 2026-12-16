# frozen_string_literal: true

require "cgi"

module Shop
  # Полный переход на форму банка. Клиент знает только id заказа.
  class PaysController < Shop::BaseController
    include Shop::Api::OrderOwnership

    # Запас до redirect_due_at: не пускаем на форму вплотную к дедлайну банка.
    DUE_SKEW = 30.seconds

    around_action :with_shop_tenant!

    def show
      order = find_visible_order!(params[:order_id])
      decision = decide_pay(order)

      case decision[:kind]
      when :redirect
        Rails.logger.info("[PaymentForm] redirect order=#{order.id} host=#{decision[:host]}")
        redirect_to decision[:url], allow_other_host: true, status: :found
      when :payment_result
        redirect_to shop_payment_result_url(order), status: :found
      when :cancelled
        @message = "Заказ отменён"
        @link_text = "Вернуться в меню"
        render :message, status: :gone, layout: false
      when :expired
        @message = "Время оплаты истекло. Оформите заказ заново."
        @link_text = "Вернуться в меню"
        render :message, status: :gone, layout: false
      else
        render :unavailable, status: :unprocessable_entity, layout: false
      end
    rescue ActiveRecord::RecordNotFound
      render :unavailable, status: :not_found, layout: false
    end

    private

    def decide_pay(order)
      payment = latest_payment(order)

      if order.cancelled? || payment&.failed?
        return { kind: :cancelled }
      end

      if payment_already_authorized?(payment) || order_paid_beyond_pending?(order)
        return { kind: :payment_result }
      end

      unless order.pending_payment? && payment && (payment.pending? || payment.processing?)
        return { kind: :unavailable }
      end

      data = payment.provider_data
      url = data.is_a?(Hash) ? data["payment_url"].to_s : ""
      return { kind: :unavailable } if url.blank?

      unless redirect_due_still_open?(data)
        return { kind: :expired }
      end

      result = Payments::PaymentFormRedirect.call(url)
      if result.status == :redirect
        { kind: :redirect, url: result.url, host: result.host }
      else
        { kind: :unavailable }
      end
    end

    def latest_payment(order)
      order.payments.order(created_at: :desc).first
    end

    def payment_already_authorized?(payment)
      return false if payment.blank?

      payment.succeeded? || payment.processing?
    end

    def order_paid_beyond_pending?(order)
      !order.pending_payment? && !order.cancelled?
    end

    def redirect_due_still_open?(data)
      raw = data.is_a?(Hash) ? data["redirect_due_at"] : nil
      return true if raw.blank?

      due = Time.zone.parse(raw.to_s)
      due.present? && Time.current < (due - DUE_SKEW)
    rescue ArgumentError, TypeError
      false
    end

    def shop_payment_result_url(order)
      tenant_q = "?tenant_id=#{order.tenant_id}"
      token_q =
        if params[:reconnect_token].present?
          "&reconnect_token=#{CGI.escape(params[:reconnect_token].to_s)}"
        else
          ""
        end
      "#{request.base_url}/shop#{tenant_q}#/payment-result?status=ok&order_id=#{order.id}#{token_q}"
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
