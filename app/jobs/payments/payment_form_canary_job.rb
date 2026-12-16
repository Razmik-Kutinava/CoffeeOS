# frozen_string_literal: true

module Payments
  class PaymentFormCanaryJob < ApplicationJob
    queue_as :default

    def perform
      return if ENV["PAYMENT_CANARY"] == "0"
      return unless PaymentFormCanary.due?

      # Сразу, до долгого DNS/TLS/Init: следующий тик не ставит второй job.
      PaymentFormCanary.mark_ran!
      PaymentFormCanary.call
    end
  end
end
