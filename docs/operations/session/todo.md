# todo — Новая карта через банковскую форму Т-Банка

| Поле | Значение |
|------|----------|
| **Статус** | 🚀 на проде (`01MA4P72…`) · MCP smoke PASS · ждёт 👤 live |
| **ТЗ** | [`TASK-Новая-карта-через-банковскую-форму-Т-Банка.md`](../milestones/veha_2/requirements/customer_tasks/TASK-Новая-карта-через-банковскую-форму-Т-Банка.md) |
| **Связано** | CBR #75 · Промо 11 · ISSUES промо-подпись — закрыт |
| **Фаза** | RED `050a3a6b` → GREEN `2fc59786` → REVIEW (crit-audit CLEAN · Entire attach) |

## SBR

- [x] **SPEC** — ТЗ · todo · CBR
- [x] **RED** — `050a3a6b` promoOfferVisible + RebillId без карты + bank-form flow
- [x] **GREEN** — `promoOfferVisible` + PaymentMethodsSheet `showPromoOffer`
- [x] **REVIEW** — local PASS · crit-audit CLEAN · Entire `01MA4NCRK7J4KX33CDAE6DP6SD` · COMPONENT_MAP: не требуется
- [x] **CI green** [50306185835](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50306185835)
- [x] **Deploy** [50307364799](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50307364799) · image `01MA4P72MAGQAF6J7B8WXGPP9P`
- [x] Эконом-пачка + MCP smoke [MCP_RESULT](../milestones/veha_2/artifacts/new_card_tbank_bank_form/mcp/fly_2026-12-18/MCP_RESULT.md)
- [ ] 👤 Live Point A — «Картой +» / промо / RebillId

## Файлы (ожидаемо)

- `app/frontend/lib/paymentMethodI18n.js` — `promoOfferVisible`
- `app/frontend/components/PaymentMethodsSheet.svelte` — `showPromoOffer`
- тесты: `payment_method_promo_11rub_i18n_test.mjs` · `new_card_bank_form_flow_test.mjs` · `tbank_callback_rebill_bind_test.rb` · `user_cards_controller_test.rb`

## Не ломать

- СБП (дефолт) · one-click RebillId · Widget · legacy FinishAuthorize · правила GrowthPromo/RebillId

## Проверка

- [x] `node --test test/javascript/payment_method_promo_11rub_i18n_test.mjs` (+ silent_exit + new_card flow) → 29/0
- [x] `bin/rails test` зона order_creator / growth_promo / saved_card / callback / user_cards / pay_redirect → 96/0
- [ ] `/review` · Entire · push · CI
- [ ] Live Point A + телеметрия

## Gherkin (из ТЗ)

- [x] Subtask 1–2 — bank-form без PAN + pay gate (тесты/факт)
- [x] Subtask 3 — RebillId save / без RebillId не сохраняет / save_card=false
- [x] Subtask 4 — UI не обещает промо при cart ≤ promo; campaign off eligible false
- [x] Subtask 5 — зона rails зелёная (СБП/one-click/legacy не трогали)
- [ ] Subtask 6 — live Point A

## DoD

Local: новый пользователь «Картой +» → bank-form без PAN; RebillId/без RebillId покрыто; промо UI = сервер. Live + Review — открыты.
