# todo — TASK_123: изоляция платёжных профилей телефонных аккаунтов

| Поле | Значение |
|------|----------|
| **Статус** | DEPLOYED v538 · ждёт live-приёмку |
| **ТЗ** | [`TASK-123-…`](../milestones/veha_2/requirements/customer_tasks/TASK-123-Изоляция-платёжных-профилей-телефонных-аккаунтов.md) |
| **Google Doc** | https://docs.google.com/document/d/1J4qRwPbrre8WZXs4ViGGg8x_RvVn5BHDPX4obK7AlRM/edit |
| **Deploy** | [51610474652](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/51610474652) · [MCP](../milestones/veha_2/artifacts/mcp/fly_v538_2026-12-24/MCP_RESULT.md) |

## Факт SPEC (сверка кода + механизм)

- Репро 2026-12-24: сессия A с 3 картами, OTP телефона B (B нет в БД) → **тот же** `customer_id`, телефон A перезаписан на B, на сессии остаются 3 карты A. Корень: `PhoneVerifiedCustomerLinker` берёт `session_customer`, если B не найден, затем `customer.phone = @phone`.
- `CustomerSession` уже per-tenant. `GET /shop/api/user/cards` берёт только session `customer_id`; `?email=` контроллер не использует (есть IDOR-тест без сессии).
- Checkout грузит `/user/cards?email=…`, но список всё равно от session customer. `onWizardPhoneChange` снимает `phoneVerified`, `savedCards` явно не чистит до следующего `loadSavedCards`.
- Silent refresh: `SessionRefresh` ставит customer из `MobileSession.refresh_token`. После OTP клиент сохраняет новый `refresh_token` из ответа linker.
- Subtask 4.1: `CustomerKey = mobile_customers.id`. Банк (проверено ранее): одна PAN под разными CustomerKey → разные `CardId` и `RebillId`. `bank_card_id` = webhook `CardId`. `card_hash` = HMAC(`CardId`), глобально уникален среди активных карт. `blocked_method_taken` — отказ, если тот же `card_hash`/`bank_card_id` уже активен у другого customer. `GetCardList` нет.
- Subtask 4.2 (решение до Build): уникальный индекс **не** менять. Независимая привязка общей PAN держится на своём CustomerKey → свой CardId/RebillId. Не копировать RebillId и чужие карты. Миграции нет. Владелец: «всё до деплоя».

## Файлы (ожидаемо)

- `app/services/shop/phone_verified_customer_linker.rb` — новый телефон при занятой verified-сессии → отдельный customer
- `app/frontend/routes/Checkout.svelte` — сброс `savedCards` при смене телефона / новой верификации
- `app/frontend/components/PaymentMethodsSheet.svelte` — только если список карт живёт внутри шторки
- `test/services/shop/phone_verified_customer_linker_test.rb` — Subtask 2/3/8
- `test/integration/shop/api/checkout_identity_test.rb` — HTTP-изоляция карт + refresh
- `test/integration/shop/api/ownership_idor_test.rb` — email spoof при сессии B
- `test/services/payments/shared_card_variant_a_test.rb` — независимая привязка общей PAN
- `test/javascript/checkout_saved_cards_account_switch_test.mjs` — очистка `savedCards`
- Соседи без правок: `customer_session.rb`, `user_cards_controller.rb`, `saved_card_store.rb`, `session_refresh.rb` — сверка

## Не ломать

- Гостевая первая OTP-привязка телефона (тот же `customer_id`)
- Переключение на уже существующий телефонный аккаунт без дубля и без переноса карт
- Выдача карт только session customer; СБП; оплата своим RebillId
- Глобальный `blocked_method_taken` при одном и том же `CardId` у другого customer

## Проверка

- `ruby bin/rails test test/services/shop/phone_verified_customer_linker_test.rb test/services/payments/shared_card_variant_a_test.rb test/services/payments/saved_card_store_test.rb test/integration/shop/api/ownership_idor_test.rb test/integration/shop/api/checkout_identity_test.rb`
- `node --test test/javascript/checkout_saved_cards_account_switch_test.mjs`

## SBR

- [x] SPEC
- [x] RED
- [x] GREEN
- [x] REVIEW
