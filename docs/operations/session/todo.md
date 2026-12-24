# todo — TASK_122: ReadyPushJob после COMMIT

| Поле | Значение |
|------|----------|
| **Статус** | GREEN |
| **ТЗ** | [`TASK-122-…COMMIT.md`](../milestones/veha_2/requirements/customer_tasks/TASK-122-Отложенная-постановка-ReadyPushJob-после-COMMIT.md) |
| **Google Doc** | https://docs.google.com/document/d/1-4PSZ1oYgbg8M0AZy6jQe9eZiEOlDc_kbbVAiGKqBzs/edit |
| **Не в этом шаге** | SMS #39 / deploy |

## Факт SPEC (сверка кода + механизм)

- Subtask 1: в TASK_92 нет требования «ставить `ReadyPushJob` после COMMIT». Классификация остаётся **доп. задачей** EXT TASK_92.
- `#39` Патч 2 Review закрыт (CI green). Можно строить.
- Путь: `PATCH /barista/orders/:id/update_status` внутри `WithTenantPgContext`. `GuestOrderBroadcaster` → `OrderStatusPushNotifier` → `ReadyPushJob.perform_later` (`order_status_push_notifier.rb:49`) **до** COMMIT внешней транзакции.
- Guard: `return unless order&.ready? && order.source == "mobile"` (`ready_push_job.rb:19`). Если воркер читает `preparing` — тихий выход, пуш теряется.
- Прод: Solid Queue `connects_to :queue`. Immediate enqueue виден другому соединению до COMMIT primary.
- Способ как #39 Патч 2: локальный `enqueue_after_transaction_commit = true` на `Shop::ReadyPushJob`. `ApplicationJob` / `OrderStatusPushNotifier` / broadcaster / `WithTenantPgContext` не трогать.
- Retry `perform_later` из самой job идёт уже вне транзакции запроса — backoff TASK_92 Патч 1 не ломать.
- Test adapter + transactional tests не доказательство прода — нужен Solid Queue + второе соединение, `use_transactional_tests = false`.

## Файлы (ожидаемо)

- `app/jobs/shop/ready_push_job.rb` — локальный флаг COMMIT
- `test/jobs/shop/ready_push_job_test.rb` — флаг / ApplicationJob не глобальный
- `test/integration/barista_order_ready_push_after_commit_test.rb` — COMMIT / nested / rollback / Solid Queue / `update_status`
- `test/jobs/shop/order_ready_cascade_job_test.rb` — сосед: сейчас ждёт флаг ReadyPushJob = false; на GREEN поправить
- `app/services/shop/order_status_push_notifier.rb` — не менять
- `docs/operations/session/COMPONENT_MAP.md` — после Review (записи ReadyPushJob сейчас нет — добавить строку)

## Не ломать

- Push условия, claim/`ready_notified_at`, retry backoff, FCM payload, Wallet fallback
- SMS `OrderReadyCascadeJob` и Патч 2 #39
- `WithTenantPgContext`, `ApplicationJob`, глобальный ActiveJob
- Cable, регистрация токена, клиентская подписка

## Проверка

- `ruby bin/rails test test/jobs/shop/ready_push_job_test.rb test/services/shop/order_status_push_notifier_test.rb test/integration/barista_order_ready_push_after_commit_test.rb`
- `ruby bin/rails test test/jobs/shop/order_ready_cascade_job_test.rb test/services/shop/guest_order_broadcaster_test.rb test/controllers/barista/orders_controller_test.rb`

## SBR

- [x] Intake TASK_122
- [x] SPEC
- [x] RED
- [x] GREEN
- [ ] REVIEW
