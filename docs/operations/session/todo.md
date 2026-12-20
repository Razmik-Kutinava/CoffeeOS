# todo — Sentry browser SDK на витрине `/shop`

| Поле | Значение |
|------|----------|
| **Статус** | GREEN + probe PASS · ждать `/review` / апрув deploy |
| **ТЗ** | вставка заказчика в чат (browser SDK витрины) |
| **Связано** | серверный `config/initializers/sentry.rb` · `SentryNoiseFilter` |
| **Фаза** | GREEN done · probe done · REVIEW open |

## SBR

- [x] **SPEC** — пути · Не ломать · Проверка
- [x] **RED** — `cd00156a` unit DSN/no-op/scrub/probe
- [x] **GREEN** — `@sentry/browser` + `shopBrowserSentry` + meta + CSP de ingest
- [x] **Probe** — [RUBY-26](https://llc-manageengine.sentry.io/issues/RUBY-26) · event `691e5757dde44ac5a30ca874adc1c8a7` · `surface=shop` · `probe` · message `shop_browser_sentry_probe`
- [ ] **REVIEW** — `/review` · push · CI; deploy только апрув + Fly secret `SENTRY_BROWSER_DSN`

## Файлы (ожидаемо)

- `app/frontend/lib/shopBrowserSentry.js` — init / tags / beforeSend / probe
- `app/frontend/entrypoints/application.js` — boot до mount
- `app/views/layouts/shop.html.erb` — meta DSN / env / probe
- `package.json` + lock — `@sentry/browser`
- `config/initializers/content_security_policy.rb` — ingest sentry (вкл. `de`)
- `.env.example` — `SENTRY_BROWSER_DSN` · `SENTRY_BROWSER_PROBE`
- `test/javascript/shop_browser_sentry_test.mjs`
- `test/integration/shop/shop_tenant_linkage_test.rb` — meta в layout

## Не ломать

- Серверные хуки `pay_attempt` / `form_event` / `checkout_pay_blocked`
- CartSheet / checkout / оплата «заодно»
- Витрина без DSN
- PII scrub

## Проверка

- [x] `node --test test/javascript/shop_browser_sentry_test.mjs` → 9/0
- [x] `bin/rails test test/integration/shop/shop_tenant_linkage_test.rb` → 5/0
- [x] Sentry probe PASS — RUBY-26 / event `691e5757…`
- [ ] Fly secret `SENTRY_BROWSER_DSN` + deploy — только апрув

## DoD

| # | Критерий | Статус |
|---|----------|--------|
| 1 | Init при DSN | ✅ |
| 2 | No-op без DSN | ✅ |
| 3 | Нет PII / sendDefaultPii false | ✅ |
| 4 | Тесты зоны зелёные | ✅ |
| 5 | Probe в Sentry до deploy | ✅ RUBY-26 |
| 6 | Коммит + ops; deploy апрув | GREEN → ждать |
