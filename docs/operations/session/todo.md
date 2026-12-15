# todo — Хосты формы банка (in_progress)

| Поле | Значение |
|------|----------|
| **Статус** | `in_progress` — список в `PAYMENT_FORM_ALLOWED_HOSTS`, живой платёж ещё не проходил |
| **Не ломать** | текущий редирект «Картой +» на `pay.tbank-online.com` · СБП `nspk.ru` · legacy FinishAuthorize при флаге 0 |
| **Проверка** | `node --test test/javascript/shop_card_bank_pay_test.mjs` · `ruby bin/rails test test/services/payments/payment_form_hosts_test.rb test/integration/shop/payment_form_hosts_test.rb` |

Дальше: CI → deploy (перед ним bugbot+security) → Point A тап «Картой +».

# todo — Новая карта через форму банка Т-Банка (PaymentURL) + автоотмена pending

| Поле | Значение |
|------|----------|
| **Статус** | 🚀 на проде (`dbeed11b`, image `01M9FEMG…`) · Point A smoke PASS · **ждёт 👤 live карта + автоотмена dry-run** |
| **Основание** | план одобрен заказчиком с 6 поправками (2026-12) |

## Файлы

- `app/frontend/lib/shopCardBankPay.js` · `Checkout.svelte` · `PaymentMethodsSheet.svelte` · `NewCardForm.svelte` · `PaymentResult.svelte`
- `app/services/shop/order_creator.rb` · `payment_config.rb` · `payment_failure_journal.rb`
- `app/services/payments/pending_payment_expirer.rb` · `app/jobs/payments/pending_payment_expire_job.rb` · `config/recurring.yml`
- `app/controllers/payment_returns_controller.rb` · `callbacks/tbank_controller.rb` · `app/jobs/payments/tbank_callback_job.rb` · `saved_card_store.rb` · `tbank_adapter.rb`

## Решения (поправки заказчика)

1. PaymentURL: только https + `tbank.ru`/`tinkoff.ru`/`tcsbank.ru` по границе домена.
2. `reconnect_token` из hash → sessionStorage (тот же ключ guest-сессии, не localStorage) + `history.replaceState`.
3. Автоотмена — отдельный job: `SHOP_PENDING_PAYMENT_EXPIRE` (default 0), `SHOP_PENDING_PAYMENT_EXPIRE_DRY_RUN` (default 1). Stuck — только алерты.
4. Смена «сохранить карту» между попытками — остаётся решение первого Init.
5. FailURL — GetState перед отменой (сделано, не риск).
6. Bind-only RebillId/CardId — после подписи и идемпотентности.

## Не ломать

- СБП (pid без PaymentURL пересоздаётся только для карты через форму банка) · legacy FinishAuthorize при флаге 0 · webhook CONFIRMED → UserCards

## Проверка

- [x] Rails зона shop/payments/controllers 1563 runs (статика обновлена, флак UserCards изолированно зелёный)
- [x] JS `shop_card_bank_pay` 7/0 · `sbp_waiting_screen_transition` 13/0 · прочие падения = baseline HEAD
- [x] `npm run vite:build`
- [x] bugbot (3 medium → fixed + тесты) · security-review (medium+ нет)
- [x] CI green [48497726778](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/48497726778) (после Ruby 3.4.13 + gems CVE)
- [x] Deploy [48498351882](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/48498351882) · Point A `/up` `/shop` 200 · бандл · Sentry 0 новых
- [ ] 👤 Point A live: новая карта с «Сохранить карту» и без · FailURL · повторный клик · возврат из банка
- [ ] Fly: `SHOP_PENDING_PAYMENT_EXPIRE=1`, DRY_RUN=1 → логи `[PendingPaymentExpirer]` → потом DRY_RUN=0

## Предыдущая задача

- #73 ОФД G5: ждёт 1 live pay Point A → RECEIPT → чек в ЛК (можно совместить с Point A выше).
