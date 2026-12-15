# Fly — карточный редирект: pay.tbank-online.com · 2026-12-15

**Итог: deploy PASS · эконом-пачка PASS · живой тап «Картой +» — 👤**

**Код:** `develop` `dc8ad11a`
**CI:** [49531591104](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49531591104) green
**Deploy:** GHA [49537489529](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49537489529) · image `registry.fly.io/coffeeos:deployment-01M9WT0M6X3VGJ0M6FXT8QXZMS` · machines started
**Point A:** https://codeblack.coffee/shop?tenant_id=2fdee1ac-4674-41ee-b89e-87b45643f789

| Проверка | Результат |
|----------|-----------|
| `GET /up` | 200 |
| `GET /shop?tenant_id=…` | 200, каталог Point A (Самара, ул. Куйбышева, 78) |
| Бандл `shopCardBankPay-q5QXi7pf.js` | `tbank-online.com` + `tbank.ru` / `tinkoff.ru` / `tcsbank.ru` |
| Sentry `is:unresolved firstSeen:-24h` | 0 |
| Neon | skip — миграций и правок заказов/денег нет |
| УК | skip — лента и роли не менялись |
| Fly logs | skip — локально нет fly token |

## 👤 Осталось

Живой тап «Картой +» → форма на `pay.tbank-online.com`.
