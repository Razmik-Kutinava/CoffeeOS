# #73 MCP — Fly v525 — OFD / fiscal notify probe (2026-11-13)

**Дата:** 2026-11-13  
**Fly:** image `deployment-01M72WM4ZZZGMEYSE9B5F7V2ZZ` · machines version **525** · app `coffeeos`  
**Point A:** `tenant_id=2fdee1ac-4674-41ee-b89e-87b45643f789` · Terminal_id `25424506` (CODE BLACK)  
**Код:** не меняли

## Вердикт: PARTIAL — G5 ещё не PASS

Локальный контур #73 зелёный. Endpoint колбэка жив. UI ОФД в бандле на проде есть.  
**Живых `FiscalReceipt` на проде нет (0).** После включения fiscal notify в кабинете Т-Банка **ещё не было ни одной новой tbank-оплаты** → RECEIPT нечем ловить.

| # | Result | Notes |
|---|--------|-------|
| G1–G4 local | **PASS** | Rails 41/0 · JS OFD 8/0 |
| F0 endpoint `/callbacks/tbank` | **PASS** | `codeblack.coffee` + `coffeeos.fly.dev` → **401** `invalid token` на пустой JSON (как F6) |
| F0 ops fiscal notify ON | **CLAIM** | владелец: «Чеки Т-Бизнеса» Подключено; мяч на нашей стороне |
| F2 Neon/`FiscalReceipt` | **SKIP / empty** | `FiscalReceipt.unscoped.count == 0` (fly ssh / machine exec) |
| F2 recent tbank Point A | **info** | последние: 2026-11-05 (refunded) · 2026-10-14 · … — **нет платежей после 2026-11-13 enable** |
| F3 UI chunk OrderReceipt | **PASS** | lazy `OrderReceipt-CHb8iecY.js`: `shop-order-fiscal-section` / `fiscal-link` / `ofd-forming` / `fn_number` / `fiscal_receipts` |
| F3 poll Patch1 | **PASS*** | логика `fiscal_expected` + poll inlined в chunk |
| F5 live RECEIPT → ЛК | **SKIP** | ждёт **один реальный paid заказ** после ON |
| Sentry TbankFiscal / RECEIPT | **PASS** | 90d: 0 issues / 0 matching logs |
| Fly logs RECEIPT | **empty** | в хвосте буфера нет `TbankFiscal` / `Fiscal RECEIPT` / `callbacks/tbank` (ожидаемо без оплаты) |

## PASS закрытия G5 (чеклист)

1. Один live pay на Point A (даже 10₽).
2. В Fly logs: `POST /callbacks/tbank` + `[Tbank::Callback] Fiscal RECEIPT`.
3. `FiscalReceipt` count ≥ 1 для Point A; в API заказа — `fiscal_receipts[]` с `url` и/или ФН/ФД/ФП.
4. В ЛК `#/order/:id/receipt` — секция «Чек» со ссылкой (не вечный «Чек формируется»).

Если оплата прошла, notify ON, а `fr` остаётся 0 → тогда разбор URL уведомлений в кабинете / Token / mapping (`RECOVERY.md`).

## Команды (повтор)

```text
bin/rails test test/services/payments/tbank_fiscal_notification_handler_test.rb \
  test/integration/shop/api/order_fiscal_receipts_api_test.rb \
  test/controllers/callbacks/tbank_controller_test.rb \
  test/services/payments/tbank_receipt_builder_test.rb
node --test test/javascript/order_fiscal_receipt_lk_test.mjs test/javascript/order_receipt_fiscal_poll_test.mjs
fly ssh console -a coffeeos -C "bin/rails runner 'puts FiscalReceipt.unscoped.count'"
```
