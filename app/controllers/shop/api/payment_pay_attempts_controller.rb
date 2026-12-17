# frozen_string_literal: true

module Shop
  module Api
    # След «Оплатить»: только whitelist-поля, без PII.
    class PaymentPayAttemptsController < Shop::Api::BaseController
      def create
        p = pay_attempt_params
        Payments::PayAttempts.report!(
          stage: p[:stage],
          reason: p[:reason],
          http_status: p[:http_status],
          bundle: p[:bundle],
          ua_class: p[:ua_class],
          inapp: p[:inapp]
        )
        head :no_content
      end

      private

      def pay_attempt_params
        params.permit(:stage, :reason, :http_status, :bundle, :ua_class, :inapp)
      end
    end
  end
end
