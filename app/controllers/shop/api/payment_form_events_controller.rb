# frozen_string_literal: true

module Shop
  module Api
    # Событие витрины: форма банка не открылась или хост PaymentURL вне списка.
    # Тело — только хост, причина и компонент. Полный PaymentURL не принимаем (токен в пути).
    class PaymentFormEventsController < Shop::Api::BaseController
      def create
        Payments::PaymentFormHosts.report!(
          host: params[:host],
          reason: params[:reason],
          component: params[:component]
        )
        head :no_content
      end
    end
  end
end
