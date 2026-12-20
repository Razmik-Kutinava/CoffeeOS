# todo — Sentry browser + payment-alert Brevo (батч deploy)

| Поле | Значение |
|------|----------|
| **Статус** | REVIEW → push/CI → deploy |
| **Коммиты** | `cd00156a` RED · `e4f31141` GREEN Sentry · `ff7659b2` payment-alert Brevo |
| **Фаза** | PHASE 3 REVIEW |

## SBR / Review

- [x] SPEC / RED / GREEN (Sentry) + payment-alert готовы
- [x] Probe Sentry [RUBY-26](https://llc-manageengine.sentry.io/issues/RUBY-26)
- [x] Local зона PASS
- [x] crit-audit CLEAN
- [ ] Entire attach
- [ ] push + CI green
- [ ] Fly secret `SENTRY_BROWSER_DSN` + deploy
- [ ] Эконом-пачка Point A

## Проверка (local)

- [x] `node --test test/javascript/shop_browser_sentry_test.mjs` → 9/0
- [x] `shop_tenant_linkage_test` → 5/0
- [x] `payment_alert_email_delivery_test` → 1/0
- [x] `payment_form_canary_test` → 9/0

## Не ломать

- pay_attempt / form_event · CartSheet/checkout · оплата без DSN
