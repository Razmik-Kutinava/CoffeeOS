# todo — Новая карта через банковскую форму Т-Банка

| Поле | Значение |
|------|----------|
| **Статус** | `SPEC` · Build **запрещён** до Spec Review |
| **ТЗ** | [`TASK-Новая-карта-через-банковскую-форму-Т-Банка.md`](../milestones/veha_2/requirements/customer_tasks/TASK-Новая-карта-через-банковскую-форму-Т-Банка.md) |
| **Связано** | CBR #75 · Промо 11 (Вариант А) · ISSUES: промо-подпись при итоге ≤ промо |
| **Фаза** | PHASE 1 SPEC → стоп · Next: RED после Spec Review + намерение |

## SBR

- [x] **SPEC** — ТЗ в customer_tasks · todo · CBR · шапки SESSION/HANDOFF
- [ ] **RED** — падающие тесты под обязательное покрытие (после Spec Review)
- [ ] **GREEN** — реализация сценария новой карты + промо-UI + регрессии
- [ ] **REVIEW** — local · crit-audit · Entire · push · CI · COMPONENT_MAP только после зелёных
- [ ] **Live Point A** — Subtask 6 (после deploy)

## Файлы (ожидаемо)

- `app/frontend/routes/Checkout.svelte` — выбор способа, «Оплатить», POST orders, переход bank-form
- `app/frontend/components/PaymentMethodsSheet.svelte` — список методов, чекбоксы привязки, текст промо
- `app/frontend/components/CheckoutPayButton.svelte` — доступность кнопки / soft-disabled → onPay
- `app/frontend/components/NewCardForm.svelte` — UI новой карты / save_card (без PAN/CVV в bank-form)
- `app/frontend/lib/shopCardBankPay.js` — переход на `GET /pay/:order_id`
- `app/frontend/lib/shopPayGate.js` — блокировки + обратная связь (не silent-exit)
- `app/services/shop/order_creator.rb` — заказ + GrowthPromo + Init / PaymentURL
- `app/services/payments/growth_promo.rb` — eligibility / сумма / резерв (правила не менять)
- `app/services/payments/saved_card_store.rb` + `app/jobs/payments/tbank_callback_job.rb` — RebillId → mobile_payment_methods

**Соседи (hot-path, только по нужде):** `shopSbpAutopay.js` · `TbankAdapter` · `UserCardsController` · `shop/pays_controller.rb`

## Не ломать

- СБП и привязка СБП-счёта (дефолт нового пользователя остаётся СБП)
- One-click сохранённой картой через RebillId
- T-Банк Widget и legacy FinishAuthorize (`SHOP_NEW_CARD_BANK_FORM=0`)
- Правила GrowthPromo / УК-кампания / RebillId-контракт (кроме фикса UI «11 ₽» vs cartTotal)

## Проверка

- [ ] `node --test test/javascript/checkout_sheet_pay_silent_exit_test.mjs`
- [ ] `node --test test/javascript/payment_method_promo_11rub_i18n_test.mjs`
- [ ] `bin/rails test test/services/shop/order_creator_card_bank_form_test.rb test/services/shop/order_creator_test.rb test/services/payments/growth_promo_test.rb test/services/payments/saved_card_store_test.rb test/jobs/payments/tbank_callback_rebill_bind_test.rb test/controllers/shop/api/user_cards_controller_test.rb test/integration/shop/pay_redirect_test.rb`
- [ ] Новое сквозное покрытие: UI «Картой +» → POST → PaymentURL; callback → RebillId → GET /user/cards; без RebillId карта не сохраняется; промо on/off + cart ≤ promo

## Gherkin (из ТЗ)

- [ ] Subtask 1 — выбор «Картой +» + pay gate без silent-exit
- [ ] Subtask 2 — PaymentURL / банковская форма / без PAN·CVV в app
- [ ] Subtask 3 — save_card → Recurrent → RebillId → UserCards
- [ ] Subtask 4 — GrowthPromo UI/eligibility (вкл/выкл/cart ≤ promo)
- [ ] Subtask 5 — регрессии СБП / one-click / Widget / legacy / webhook
- [ ] Subtask 6 — live Point A + телеметрия `pay_attempt_stage`

## DoD

Новый пользователь явно выбирает «Картой +» → банковская форма; без PAN/CVV в app; RebillId реально сохраняется; без RebillId — без ложной привязки; промо только по серверу + УК; UI не врёт про 11 ₽; тесты зелёные; live зафиксирован или явно open.
