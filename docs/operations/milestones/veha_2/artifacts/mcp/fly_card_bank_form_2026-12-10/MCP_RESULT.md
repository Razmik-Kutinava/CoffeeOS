# Fly — новая карта через форму банка Т-Банка + автоотмена pending · 2026-12-10

**Итог: deploy PASS · эконом-пачка PASS · live оплата картой — 👤**

**Код:** `develop` `dbeed11b` (фича `886f5c28` + Ruby 3.4.13 `2bfe46cf` + gems CVE `c9871783`/`dbeed11b`)
**CI:** [48497726778](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/48497726778) — lint / scan_ruby / scan_js / test / system-test success
**Deploy:** GHA [48498351882](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/48498351882) · image `registry.fly.io/coffeeos:deployment-01M9FEMG1EHMA98WNX8ZBYWJ5C` · `release_command` OK · 2 machines good state
**Point A:** `tenant_id=2fdee1ac-4674-41ee-b89e-87b45643f789`

| Проверка | Результат |
|----------|-----------|
| `GET /up` | 200 |
| `GET /shop?tenant_id=…` | 200 |
| Бандл: чанк `shopCardBankPay-*.js` | есть · `tcsbank.ru` allowlist · `endsWith` (граница домена) · `https:` |
| Бандл: `PaymentResult-*.js` | `replaceState` есть (reconnect_token убирается из адреса) |
| Sentry `is:unresolved firstSeen:-2h` | 0 новых |
| `/shop/api/config` | без API-ключа → «требуется авторизация» (ожидаемо, не проверяли флаг) |
| Fly logs | skip — локально нет fly token |

## 👤 Осталось

- Live: новая карта с «Сохранить карту» и без · отказ на форме банка (FailURL) · повторный клик «Оплатить» · возврат из банка.
- Fly secrets: `SHOP_PENDING_PAYMENT_EXPIRE=1` (DRY_RUN по умолчанию 1) → логи `[PendingPaymentExpirer]` пару дней → `SHOP_PENDING_PAYMENT_EXPIRE_DRY_RUN=0`.
