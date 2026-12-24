# todo — #39 Патч 2: OrderReadyCascadeJob после COMMIT

| Поле | Значение |
|------|----------|
| **Статус** | REVIEW · CI green · ждёт апрув deploy |
| **ТЗ** | [`Каскад уведомлений … SMS.md`](../milestones/veha_2/requirements/customer_tasks/Каскад%20уведомлений%20Заказ%20готов%20PWA%20WS%20Push%20WebPush%20Apple%20Wallet%20SMS.md) · Патч 2 |
| **Google Doc** | https://docs.google.com/document/d/134SH9AGyliv3IxhXJiXz0jZxZo6HI27nJiOeN-zaNdU/edit |
| **Не в этом шаге** | TASK_122 / `ReadyPushJob` |

## Факт SPEC (сверка кода + механизм)

- `PATCH /barista/orders/:id/update_status` идёт внутри `WithTenantPgContext` (`around_action` транзакция).
- `OrderStatusUpdateService` коммитит вложенную транзакцию статуса, затем `GuestOrderBroadcaster` ставит `OrderReadyCascadeJob.perform_later` **до** COMMIT внешней транзакции запроса.
- Job: `return unless order&.ready?` (`order_ready_cascade_job.rb:10–11`). Presence/grace нет — не возвращать.
- Прод: Solid Queue `connects_to :queue` — отдельное соединение. Immediate enqueue виден другому соединению **до** COMMIT primary.
- ActiveJob 8.1.4.1: у job по умолчанию `enqueue_after_transaction_commit = false`. Флаг `true` на одной job: test adapter и Solid Queue (same pool и second pool) — job нет до COMMIT внешней транзакции; rollback — нет в очереди; вложенный COMMIT сервиса недостаточен.
- Способ: локальный флаг на `Shop::OrderReadyCascadeJob`. `ApplicationJob` / `WithTenantPgContext` / broadcaster не трогать.
- Test adapter один не доказательство прода — нужен Solid Queue + второе соединение.
- Старые `assert_enqueued_with` при transactional tests не увидят deferred job до конца теста — на GREEN поправить проверки постановки.

## Файлы (ожидаемо)

- `app/jobs/shop/order_ready_cascade_job.rb` — локальный `enqueue_after_transaction_commit = true`
- `test/jobs/shop/order_ready_cascade_job_test.rb` — COMMIT / rollback / флаг / регрессия SMS
- `test/services/shop/guest_order_broadcaster_test.rb` — постановка после COMMIT, `at: nil`, без presence
- `test/integration/barista_order_ready_cascade_after_commit_test.rb` — полный путь `update_status`, transactional tests off
- `app/services/shop/guest_order_broadcaster.rb` — не менять, если флаг на job достаточен
- `docs/operations/session/COMPONENT_MAP.md` — только после Review

## Не ломать

- SMS сразу на ready, даже если гость онлайн; без grace и без Presence
- Текст SMS / дедуп / пустой телефон / `OrderReadyPaidNotifier`
- Push `ReadyPushJob`, Wallet, Cable, UI статусов
- `WithTenantPgContext`, `ApplicationJob`, глобальный ActiveJob

## Проверка

- `ruby bin/rails test test/jobs/shop/order_ready_cascade_job_test.rb test/services/shop/guest_order_broadcaster_test.rb test/integration/barista_order_ready_cascade_after_commit_test.rb`
- `ruby bin/rails test test/controllers/barista/orders_controller_test.rb test/jobs/shop/ready_push_job_test.rb`

## SBR

- [x] Intake Патч 2
- [x] SPEC
- [x] RED
- [x] GREEN
- [x] REVIEW local + crit-audit + COMPONENT_MAP
- [x] push/CI
