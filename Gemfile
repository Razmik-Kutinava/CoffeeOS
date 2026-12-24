source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.4", ">= 8.1.4.1"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use PostgreSQL as the database for Active Record
gem "pg", "~> 1.5"
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 8.0.2"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# View components for Rails [https://viewcomponent.org/]
# CVE floor: preview/helper dispatch + system-test path (GHSA-7f3r-gwc9-2995 et al.) — need ≥4.9.0
gem "view_component", "~> 4.9"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
gem "bcrypt", "~> 3.1.7", ">= 3.1.20"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Use the database-backed adapters for Rails.cache, Active Job, and Action Cable
gem "solid_cache"
gem "solid_queue"
gem "solid_cable"

# Reduces boot times through caching; required in config/boot.rb
# CVE floor: GHSA-g89x-j74c-fw84 — need ≥1.27.1
gem "bootsnap", ">= 1.27.1", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
# CVE floor: GHSA-4php-9m4f-pxp7 — need ≥2.13.0
gem "kamal", ">= 2.13.0", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# CVE floor: nokogiri ≥1.19.5 (SSRF/UAF/XSS advisories); pulled by rails, pin for bundler-audit regression guard
gem "nokogiri", ">= 1.19.5"
gem "rails-html-sanitizer", ">= 1.7.2"

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", ">= 2.0.3"
# image_processing 2.x больше не тянет vips — Active Storage (variant_processor :vips) нужен явно.
gem "ruby-vips", require: false

# Rate limiting для API (TASK_93-I: RedisCacheStore needs redis client)
gem "rack-attack"
gem "redis", "~> 5.0"

# Error tracking (Sentry) — активируется через SENTRY_DSN в ENV
gem "sentry-ruby"
gem "sentry-rails"

# Authorization
gem "pundit"

# Витрина (Svelte SPA из coffee-shop) через Vite
gem "vite_rails", "~> 3.10"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"
  gem "foreman", "~> 0.90.0"

  # N+1 detector — логирует/рейзит при N+1 и missing includes
  gem "bullet"

  # Показывает кол-во запросов и время на каждой странице (toolbar)
  # CVE floor: GHSA-vpwq-mhp7-6mvh — need ≥5.0.2
  gem "rack-mini-profiler", "~> 5.0", ">= 5.0.2", require: false
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  gem "selenium-webdriver"
end

# CVE floor: GHSA-gp6v-qjfx-hrxc (nbf type confusion) — need ≥3.3.1
gem "jwt", "~> 3.3", ">= 3.3.1"
# CVE floor: trix XSS GHSA-9r93 / GHSA-gvfx — need ≥2.1.20
gem "action_text-trix", ">= 2.1.20"
# CVE floor: crass CSS sanitizer bypass — need ≥1.0.10
gem "crass", ">= 1.0.10"
# CVE floor: rdoc GHSA-f2h7 / GHSA-r7hm — need ≥8.2.0 (transitive via irb)
gem "rdoc", ">= 8.2.0"
# CVE floor: rubyzip GHSA-52ff / GHSA-8r6w / GHSA-fmhr — need ≥3.9.0 (transitive via selenium-webdriver)
gem "rubyzip", ">= 3.9.0"
