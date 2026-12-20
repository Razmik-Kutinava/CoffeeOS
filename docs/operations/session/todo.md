# todo — Sentry browser SDK на витрине `/shop`

| Поле | Значение |
|------|----------|
| **Статус** | SPEC → RED |
| **ТЗ** | вставка заказчика в чат (browser SDK витрины) |
| **Связано** | серверный `config/initializers/sentry.rb` · `SentryNoiseFilter` · changelog «browser SDK на витрине пока нет» |
| **Фаза** | SPEC |

## SBR

- [ ] **SPEC** — пути · Не ломать · Проверка
- [ ] **RED** — unit: init при DSN / no-op без DSN · filter/scrub · probe gate
- [ ] **GREEN** — `@sentry/browser` + `shopBrowserSentry` + meta DSN + probe non-prod
- [ ] **Probe** — событие `shop_browser_sentry_probe` в Sentry (`surface=shop`) до deploy
- [ ] **REVIEW** — по запросу `/review`; deploy только апрув

## Файлы (ожидаемо)

- `app/frontend/lib/shopBrowserSentry.js` — init / tags / beforeSend / probe
- `app/frontend/entrypoints/application.js` — вызов init до mount
- `app/views/layouts/shop.html.erb` — meta `sentry-browser-dsn` / `sentry-environment` / probe flag
- `package.json` — dependency `@sentry/browser`
- `config/initializers/content_security_policy.rb` — `connect_src` → `*.ingest.sentry.io` / `*.sentry.io`
- `.env.example` — `SENTRY_BROWSER_DSN=` · `SENTRY_BROWSER_PROBE=`
- `test/javascript/shop_browser_sentry_test.mjs` — RED→GREEN зона

Hot-path сосед (±): серверный `config/initializers/sentry.rb` — **не менять** без нужды; `SentryNoiseFilter` — только как референс фильтра.

## Не ломать

- Серверные хуки `pay_attempt` / `form_event` / `checkout_pay_blocked`
- CartSheet / checkout / оплата «заодно»
- Витрина без DSN (boot не падает, ничего не шлёт)
- PII: телефон, email, токены, payment URL, тела карт — не в событиях

## Проверка

- `node --test test/javascript/shop_browser_sentry_test.mjs`
- Ручной probe (non-prod / `SENTRY_BROWSER_PROBE=1`) → event id в Sentry с `surface=shop`
- Deploy / Fly MCP — **skip** до апрува владельца после события в Sentry

## DoD

| # | Критерий |
|---|----------|
| 1 | При DSN init browser Sentry на витрине |
| 2 | Без DSN — no-op, витрина жива |
| 3 | `sendDefaultPii: false` + scrub |
| 4 | Тесты зоны зелёные |
| 5 | До деплоя — probe event в Sentry |
| 6 | Коммит + ops; deploy только по апруву |
