# frozen_string_literal: true

module Shop
  module Api
    # Совместимость: старый путь pay_gate_event → тот же whitelist, stage=gate_blocked.
    class PaymentPayGateEventsController < Shop::Api::BaseController
      def create
        p = params.permit(:reason, :bundle, :ua_class, :inapp)
        Payments::PayAttempts.report!(
          stage: "gate_blocked",
          reason: p[:reason],
          bundle: p[:bundle],
          ua_class: p[:ua_class],
          inapp: p[:inapp]
        )
        head :no_content
      end
    end
  end
end
