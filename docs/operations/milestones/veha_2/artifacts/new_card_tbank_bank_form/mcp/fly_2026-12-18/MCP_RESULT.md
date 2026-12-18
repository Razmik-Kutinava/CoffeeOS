# MCP Point A — bank-form + promoOfferVisible · 2026-12-18

**Deploy:** GHA [50307364799](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50307364799)  
**Image:** `deployment-01MA4P72MAGQAF6J7B8WXGPP9P` · HEAD `2770c9e9`  
**Point A:** https://codeblack.coffee/shop?tenant_id=2fdee1ac-4674-41ee-b89e-87b45643f789&v=20261218-bankform

## Эконом-пачка

| Гейт | Результат |
|------|-----------|
| Sentry 24h `firstSeen:-2h` (после выката) | 0 новых unresolved |
| Sentry 24h overall | canary RUBY-21/22 (до деплоя) · RUBY-20 `checkout_pay_attempt` (17.12, телеметрия) — не регресс этого выката |
| Fly logs | skip — нет локального `flyctl` token |
| Neon | skip — без миграций в этом выкате |
| УК | skip — лента/транзакции не трогали |
| MCP Point A | PASS (smoke) |

## Smoke

1. `GET /up` → HTTP 200, green body  
2. Shop Point A открывается: «CoffeeOS — витрина», CartSheet, «0₽»  
3. Бандл `Checkout-DboIMgP0.js`: вызов `promoOfferVisible({promoEligible, cartTotalRub, promoAmountRub})` присутствует (minify `Se(...)`)

## Не делали

- Live pay / OTP / PAN / профиль Арама  
- Полный checkout → банковская форма (👤 Subtask 6)
