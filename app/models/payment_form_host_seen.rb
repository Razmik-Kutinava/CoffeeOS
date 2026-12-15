# frozen_string_literal: true

# Журнал хостов платёжной формы. Не принадлежит точке: это адрес банка.
class PaymentFormHostSeen < ApplicationRecord
  self.table_name = "payment_form_hosts_seen"

  Record = Struct.new(:newly_recorded, keyword_init: true)

  def self.record!(host)
    now = Time.current
    row = find_by(host: host)
    if row
      row.update!(last_seen_at: now, count: row.count.to_i + 1)
      return Record.new(newly_recorded: false)
    end

    create!(host: host, first_seen_at: now, last_seen_at: now, count: 1)
    Record.new(newly_recorded: true)
  rescue ActiveRecord::RecordNotUnique
    record!(host)
  end
end
