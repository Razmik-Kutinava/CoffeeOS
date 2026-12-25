# todo — TASK_124: повторная покупка без обязательного email в профиле

| Поле | Значение |
|------|----------|
| **Статус** | GREEN 2026-12-25 · history repeat без локального email |
| **ТЗ** | [`TASK-124-…`](../milestones/veha_2/requirements/customer_tasks/TASK-124-Повторная-покупка-без-обязательного-email-в-профиле.md) |
| **Google Doc** | https://docs.google.com/document/d/1LsCCLrV_cvWa-0h9IgXdEB4-dB7At_BT-S7sQ5RYpJg/edit?usp=drivesdk |
| **Расширяет** | TASK_94 · ЛК / чек → `historyRepeatAdapter.js` |

## Факт SPEC (сверка кода + решение)

- Блокер только на клиенте: `createOrderFromHistoryOrder` (`historyRepeatAdapter.js:71–76`) кидает `profile_required` / 422, если нет `profile.email` или `profile.name`. До `DELETE /cart` и `POST /orders`.
- Второй слой: `loadGuestProfile()` возвращает `null`, если нет **и** имени, **и** email. Subtask 2 («имя есть, email нет») сейчас тоже даёт `null`.
- `Profile.svelte` и `OrderReceipt.svelte` уже зовут тот же адаптер; ошибка показывается как `e.message`. После снятия гейта UI менять не нужно.
- Сервер: `OrderCreator` → `CheckoutIdentity.find_or_create_for_order!`. Phone-first: `phone_verified` достаточно; имя пустое → `"Гость"`. Email опционален, пишется только если verified.
- Receipt: `TbankReceiptBuilder.for_order!` берёт `customer.email` / `customer.phone`; без email — `Phone`. Проверка «email ИЛИ телефон» уже есть (`#72`). Widget Init идёт через тот же builder.
- `POST /orders` уже permit `:name, :email, :phone`. Контракт не менять: адаптер шлёт `name`/`email` только если они есть в профиле, иначе пустые/`undefined` поля не обязательны.
- Quick Repeat (`createRepeatInlineOrder.js`) держит тот же `profile_required` — **не трогать**.

**Решение SPEC (без правки `shopGuestProfile.js`):**

1. В адаптере убрать throw `profile_required`.
2. `loadProfile()` оставить; `null`/неполный профиль больше не стоп.
3. В `POST /orders` передавать `name: profile?.name`, `email: profile?.email` (если email был — как сейчас).
4. Не читать localStorage в обход `loadGuestProfile` и не ослаблять загрузку/сохранение профиля: иначе заденем Checkout и Quick Repeat.
5. Subtask 2 закрывается тем, что неполный профиль = `null` и заказ всё равно создаётся. Имя из LS без email на сервер может не уйти — сервер ставит `"Гость"`; идентичность остаётся подтверждённый телефон.
6. Файл адаптера уже **271 строка** (>200). GREEN только снимает гейт / optional fields, без наращивания. Сплит в этой задаче не делаем.

Пути тестов из ТЗ, факт репо:

- `test/services/shop/checkout_identity_test.rb` в репо нет → `test/integration/shop/api/checkout_identity_test.rb`
- `test/services/payments/widget_payment_initiator_test.rb` в репо нет → `test/services/shop/widget_payment_initiator_test.rb`

## Файлы (ожидаемо)

- `app/frontend/lib/historyRepeatAdapter.js` — снять обязательность локальных name/email; POST без профиля
- `test/javascript/lk_history_repeat_one_click_test.mjs` — Subtask 1/2/3/6/8
- Соседи без правок: `shopGuestProfile.js`, `createRepeatInlineOrder.js`, `Profile.svelte`, `OrderReceipt.svelte`, `checkout_identity.rb`, `orders_controller.rb`, `tbank_receipt_builder.rb`, `widget_payment_initiator.rb`

## Не ломать

- Quick Repeat каталога: `createRepeatInlineOrder.js` по-прежнему `profile_required` без имени/email
- Обычный Checkout и сохранение/восстановление `shop_guest_profile:{tenantId}`
- `CheckoutIdentity`: без подтверждённого телефона и без verified email заказ не создаётся
- Receipt: email если есть, иначе телефон; без обоих контакт — ошибка до Init
- TASK_121: превью цен до `DELETE /cart`; настоящие ошибки API/оплаты не маскировать под профиль
- COMPONENT_MAP.md до успешного Review не трогать

## Проверка

- `node --test test/javascript/lk_history_repeat_one_click_test.mjs`
- `node --test test/javascript/create_repeat_inline_order_test.mjs`
- `ruby bin/rails test test/integration/shop/api/checkout_identity_test.rb test/services/payments/tbank_receipt_builder_test.rb test/services/shop/widget_payment_initiator_test.rb`

## SBR

- [x] SPEC
- [x] RED
- [x] GREEN
- [ ] REVIEW
