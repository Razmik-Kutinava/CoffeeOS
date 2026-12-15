# frozen_string_literal: true

module Payments
  class PaymentFormCanaryJob < ApplicationJob
    queue_as :default

    def perform
      return if ENV["PAYMENT_CANARY"] == "0"

      PaymentFormCanary.call
    end
  end
end
