# Rate limiting для API
# Защита от злоупотреблений и DDoS
# TASK_93-I: shared Redis store on prod/FLY; verify_sms / email verify throttles

class Rack::Attack
  SHOP_PHONE_OTP_RETRY_AFTER = {
    "shop/phone_otp_callcheck" => 20,
    "shop/phone_otp_sms" => 60,
    "shop/phone_otp_verify_sms/ip" => 60,
    "shop/phone_otp_verify_sms/phone" => 60,
    "shop/email_otp_verify/ip" => 60,
    "shop/email_otp_verify/email" => 60
  }.freeze

  PHONE_OTP_VERIFY_PATHS = [
    "/shop/api/phone_otp/verify_sms",
    "/shop/api/phone_otp/verify"
  ].freeze

  # SolidCache cannot increment — Redis (prod/FLY) or MemoryStore (dev/test).
  # CI sets REDIS_URL; parallel workers + FLUSHDB race throttle counters — default
  # test resolution uses MemoryStore. T-I1 passes production:/fly_app_name: to exercise Redis.
  # Docker assets:precompile sets SECRET_KEY_BASE_DUMMY=1 without Redis — MemoryStore, no raise.
  def self.resolve_cache_store(
    production: Rails.env.production?,
    test: Rails.env.test?,
    fly_app_name: ENV["FLY_APP_NAME"],
    rack_attack_redis_url: ENV["RACK_ATTACK_REDIS_URL"],
    redis_url: ENV["REDIS_URL"],
    assets_precompile: ENV["SECRET_KEY_BASE_DUMMY"].present?
  )
    url = rack_attack_redis_url.to_s.presence || redis_url.to_s.presence
    public_like = production || fly_app_name.to_s.present?

    if test && !public_like
      return ActiveSupport::Cache::MemoryStore.new
    end

    if public_like
      if url.blank?
        if assets_precompile
          return ActiveSupport::Cache::MemoryStore.new
        end
        raise "Rack::Attack requires REDIS_URL or RACK_ATTACK_REDIS_URL on production/FLY (TASK_93-I)"
      end
      return ActiveSupport::Cache::RedisCacheStore.new(url: url)
    end

    if url.present?
      return ActiveSupport::Cache::RedisCacheStore.new(url: url)
    end

    if defined?(Rails) && Rails.logger
      Rails.logger.warn("[Rack::Attack] MemoryStore (no REDIS_URL) — limits are per-process")
    end
    ActiveSupport::Cache::MemoryStore.new
  end

  Rack::Attack.cache.store = Rack::Attack.resolve_cache_store

  # Лимит для API: 100 запросов в минуту с одного IP
  throttle("api/ip", limit: 100, period: 1.minute) do |req|
    req.ip if req.path.start_with?("/api/")
  end

  # Лимит для киоска: 10 запросов в секунду по device_token
  throttle("kiosk/device", limit: 10, period: 1.second) do |req|
    req.env["HTTP_X_DEVICE_TOKEN"] if req.path.start_with?("/kiosk/api/")
  end

  throttle("kiosk/auth/ip", limit: 30, period: 1.minute) do |req|
    req.ip if req.path == "/kiosk/api/auth" && req.post?
  end

  # TV board: brute-force token в URL (до prod TV — готово заранее)
  throttle("tv_board/token", limit: 20, period: 1.minute) do |req|
    req.params["token"].presence if req.path == "/tv_board" && req.get?
  end

  throttle("tv_board/ip", limit: 60, period: 1.minute) do |req|
    req.ip if req.path == "/tv_board" && req.get?
  end

  # SMS short link /o/:hash — brute MAC (shared via Redis store on FLY)
  throttle("shop/order_short_link/ip", limit: 30, period: 1.minute) do |req|
    req.ip if req.get? && req.path.start_with?("/o/")
  end

  # Лимит для мобильного API: 200 запросов в минуту по refresh_token
  throttle("mobile/api", limit: 200, period: 1.minute) do |req|
    if req.path.start_with?("/api/mobile/")
      # Извлекаем refresh_token из заголовка
      req.env["HTTP_AUTHORIZATION"]&.split(" ")&.last
    end
  end

  # Лимит для OTP: 5 запросов в минуту с одного телефона
  throttle("otp/phone", limit: 5, period: 1.minute) do |req|
    if req.path == "/api/mobile/otp/send"
      JSON.parse(req.body.read)["phone"] rescue nil
    end
  end

  # Лимит OTP витрины: 5 писем в минуту на email
  throttle("shop/email_otp", limit: 5, period: 1.minute) do |req|
    if req.path == "/shop/api/email_otp/send" && req.post?
      body = req.body.read
      req.body.rewind if req.body.respond_to?(:rewind)
      JSON.parse(body)["email"].to_s.downcase.presence rescue nil
    end
  end

  # Callcheck init: 1 / 20s на телефон. SMS fallback: 1 / 60s.
  throttle("shop/phone_otp_callcheck", limit: 1, period: 20.seconds) do |req|
    Rack::Attack.shop_phone_otp_phone_from_path(req, "/shop/api/phone_otp/init_callcheck")
  end

  throttle("shop/phone_otp_sms", limit: 1, period: 60.seconds) do |req|
    Rack::Attack.shop_phone_otp_phone_from_path(req, "/shop/api/phone_otp/send_sms") ||
      Rack::Attack.shop_phone_otp_legacy_sms(req)
  end

  # TASK_93-I: brute OTP verify (SMS + legacy) — 5/min IP and phone
  throttle("shop/phone_otp_verify_sms/ip", limit: 5, period: 1.minute) do |req|
    next unless req.post? && PHONE_OTP_VERIFY_PATHS.include?(req.path)

    req.ip
  end

  throttle("shop/phone_otp_verify_sms/phone", limit: 5, period: 1.minute) do |req|
    next unless req.post? && PHONE_OTP_VERIFY_PATHS.include?(req.path)

    phone = Rack::Attack.shop_otp_normalized_phone(req)
    "#{phone}:verify" if phone.present?
  end

  throttle("shop/email_otp_verify/ip", limit: 5, period: 1.minute) do |req|
    next unless req.post? && req.path == "/shop/api/email_otp/verify"

    req.ip
  end

  throttle("shop/email_otp_verify/email", limit: 5, period: 1.minute) do |req|
    next unless req.post? && req.path == "/shop/api/email_otp/verify"

    email = Rack::Attack.shop_otp_json_field(req, "email")&.downcase
    "#{email}:verify" if email.present?
  end

  # Лимит на создание заказов баристой: 30 заказов в минуту с одного IP
  throttle("barista/orders", limit: 30, period: 1.minute) do |req|
    req.ip if req.path == "/barista/orders" && req.post?
  end

  # Лимит на логин: 10 попыток в минуту с одного IP
  throttle("auth/login", limit: 10, period: 1.minute) do |req|
    req.ip if req.path == "/login" && req.post?
  end

  # Webhooks (/callbacks/*): brute-force / flood по IP.
  throttle("callbacks/ip", limit: 120, period: 1.minute) do |req|
    req.ip if req.post? && req.path.start_with?("/callbacks/")
  end

  # Публичный каталог без API key — отдельный лимит (скрейпинг).
  throttle("shop/categories", limit: 60, period: 1.minute) do |req|
    req.ip if req.path == "/shop/api/categories" && req.get?
  end

  # TASK_112: снимок окружения — одно событие на вкладку; запас на общий Wi-Fi точки.
  # IP — только ключ счётчика, в таблицу не пишется.
  throttle("shop/environment_events/ip", limit: 30, period: 1.minute) do |req|
    req.ip if req.post? && ShopEnvironmentEventsBodyLimit::PATH.match?(req.path)
  end

  # Отказ хоста формы банка: не дать циклу чекаута залить Sentry.
  throttle("shop/payment_form_events/ip", limit: 30, period: 1.minute) do |req|
    req.ip if req.post? && req.path == "/shop/api/payments/form_event"
  end

  # След «Оплатить» (pay_attempt + legacy pay_gate_event): запас на общий Wi‑Fi.
  # Срезаем optional format (.json) — как environment_events.
  throttle("shop/payment_pay_attempts/ip", limit: 60, period: 1.minute) do |req|
    if req.post?
      path = req.path.to_s.sub(/\.\w+\z/, "").delete_suffix("/")
      req.ip if path == "/shop/api/payments/pay_attempt" || path == "/shop/api/payments/pay_gate_event"
    end
  end


  # Лимит для shop API: 150 запросов в минуту с одного IP
  throttle("shop/api", limit: 150, period: 1.minute) do |req|
    req.ip if req.path.start_with?("/shop/api/")
  end

  # Лимит на создание заказов через shop: 10 заказов в минуту с одного IP
  throttle("shop/orders", limit: 10, period: 1.minute) do |req|
    req.ip if req.path == "/shop/api/orders" && req.post?
  end

  # Блокировка при превышении лимита
  self.throttled_responder = lambda do |req|
    matched =
      if req.respond_to?(:env)
        req.env["rack.attack.matched"].to_s
      elsif req.is_a?(Hash)
        req["rack.attack.matched"].to_s
      else
        ""
      end
    retry_after = SHOP_PHONE_OTP_RETRY_AFTER.fetch(matched, 60)
    [
      429,
      { "Content-Type" => "application/json", "Retry-After" => retry_after.to_s },
      [ { error: { code: "RATE_LIMIT_EXCEEDED", retry_after: retry_after } }.to_json ]
    ]
  end

  # Логирование заблокированных запросов
  ActiveSupport::Notifications.subscribe("rack.attack") do |name, start, finish, request_id, req|
    match_type =
      if req.respond_to?(:env)
        req.env["rack.attack.match_type"]
      elsif req.is_a?(Hash)
        req["rack.attack.match_type"]
      end
    next unless match_type

    if match_type == :throttle
      matched =
        if req.respond_to?(:env)
          req.env["rack.attack.matched"]
        elsif req.is_a?(Hash)
          req["rack.attack.matched"]
        end
      Rails.logger.warn(
        "[RateLimit] #{matched} - #{matched} - #{req.respond_to?(:ip) ? req.ip : nil} - #{req.respond_to?(:path) ? req.path : nil}"
      )
    end
  end

  def self.shop_otp_json_field(req, key)
    body = req.body.read
    req.body.rewind if req.body.respond_to?(:rewind)
    json = JSON.parse(body) rescue {}
    json[key].to_s.presence
  end

  # Canonical +79… for throttle keys (same as Shop::PhoneOtp). Invalid → nil (IP throttle still applies).
  def self.shop_otp_normalized_phone(req)
    raw = shop_otp_json_field(req, "phone")
    return if raw.blank?

    Shop::PhoneNormalizer.normalize!(raw)
  rescue Shop::PhoneNormalizer::Error
    nil
  end

  def self.shop_phone_otp_phone_from_path(req, path)
    return unless req.path == path && req.post?

    phone = shop_otp_normalized_phone(req)
    return unless phone.present?

    "#{phone}:#{path}"
  end

  def self.shop_phone_otp_legacy_sms(req)
    return unless req.path == "/shop/api/phone_otp/send" && req.post?

    body = req.body.read
    req.body.rewind if req.body.respond_to?(:rewind)
    json = JSON.parse(body) rescue {}
    return unless json["channel"].to_s == "sms"

    raw = json["phone"].to_s.presence
    return if raw.blank?

    phone = Shop::PhoneNormalizer.normalize!(raw)
    "#{phone}:sms"
  rescue Shop::PhoneNormalizer::Error
    nil
  end
end

Rack::Attack.enabled = false if Rails.env.test?
