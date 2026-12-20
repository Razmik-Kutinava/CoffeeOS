# MCP / эконом-пачка — browser Sentry + payment-alert Brevo

**Дата:** 2026-12-20  
**Image:** `deployment-01MA9S86R8BH3TAPT88DTZ322B` · Fly version 537  
**Deploy:** [50629493605](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50629493605)  
**HEAD:** `f41c5a81` (+ REVIEW `78603bf6`)

## Sentry 24h

- Unresolved: probe [RUBY-26](https://llc-manageengine.sentry.io/issues/RUBY-26) (`shop_browser_sentry_probe`, `surface=shop`) — намеренный.
- `checkout_pay_attempt` RUBY-20/23/24/25 — телеметрия, не авария.
- Новых crash после deploy: нет.

## Fly logs

- PASS: 200 на `/shop/api/*` Point A; 5xx/Exception в хвосте не видно.

## MCP Point A

- `/up` → 200 green
- `/shop?tenant_id=2fdee1ac-4674-41ee-b89e-87b45643f789` → 200, каталог рендерится
- HTML meta: `shop-tenant-id` + `sentry-browser-dsn` присутствуют
- Prod probe `?sentry_probe=1` без `SENTRY_BROWSER_PROBE=1` — ожидаемо не шлёт (gate)

## Neon / УК

- skip: нет миграций; не трогали ленту УК

## Вердикт

**PASS** эконом-пачка. Browser Sentry на витрине с DSN. Payment-alert Brevo в том же образе.
