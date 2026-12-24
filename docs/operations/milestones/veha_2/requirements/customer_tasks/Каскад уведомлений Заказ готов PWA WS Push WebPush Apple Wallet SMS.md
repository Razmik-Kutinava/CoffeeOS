# Каскад уведомлений «Заказ готов»: PWA WS + Push (WebPush / Apple Wallet) → SMS.ru

**Артефакты:** `docs/operations/milestones/veha_2/artifacts/order_ready_cascade_ws_push_sms/`  
**CBR:** #39 rewrite (v2) — supersedes `Оптимизированный каскад уведомлений Заказ готов PWA WS Push Telegram SMS.md`  
**Дата интейка:** 2026-08-04  
**Google Doc:** https://docs.google.com/document/d/134SH9AGyliv3IxhXJiXz0jZxZo6HI27nJiOeN-zaNdU/edit

---

Каскад уведомлений «Заказ готов»: PWA WS + Push (WebPush / Apple Wallet) → SMS.ru

Бизнес-цель: Гарантированно уведомить клиента о готовности заказа с минимальной себестоимостью. Приоритет отдается бесплатным встроенным каналам (WebSocket, Android WebPush, iOS Apple Wallet Pass). Если клиент не смотрит на экран и офлайн — инициируется автоматический фоллбэк на прямой SMS-канал через sms.ru.

Уточнение 2026-10-29: Wallet не используется как канал уведомлений для iPhone — на iPhone уведомления приходят через установленное на главный экран приложение (WebPush), до установки о готовности сообщает SMS; Wallet скрывается настройкой на Fly (WALLET_FORCE_UNAVAILABLE), код Wallet не меняется; см. TASK_111 (TASK-IOS-PUSH-PATH)

1. Глобальные ограничения

Секреты: Переменные SMS_RU_API_ID, SMS_RU_SENDER, VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY читаются строго из .env. Хардкод секретов в коде запрещен.

Лимит SMS: Текст SMS-сообщения строго валидируется на длину <= 70 символов (1 кириллический сегмент). Превышение лимита должно генерировать исключение ValidationError до выполнения HTTP-запроса к API.

Fault Tolerance: Ошибки сети (timeouts, 5xx) от внешней платформы sms.ru не должны ронять фоновые задачи (Sidekiq/GoodJob). Воркер обязан перехватывать исключения, логировать ошибку в БД и завершаться без падения процесса.

Асинхронность: Запрещено выполнять синхронные HTTP-запросы к сторонним сервисам в основном потоке запроса баристы (все пуши и SMS отправляются строго через фоновые воркеры).

2. Сценарии и чек-лист (Для todo.md)

Каждый пункт - [ ] — атомарная задача для TDD-цикла (сначала пишется падающий тест, затем реализация).

Шаг 1: API Endpoint и бесплатные мгновенные каналы

[ ] Шаг 1.1: TDD для обновления статуса заказа и отправки пушей

Given: Заказ находится в статусе in_progress.

When: Бариста отправляет запрос POST /api/v1/barista/orders/:id/ready.

Then:

Статус заказа в БД меняется на ready.

Инициируется WebSocket Broadcast в OrderChannel (payload: { order_id, status: 'ready' }).

Асинхронно запускаются сервисы отправки пушей: WebPushService (для Android/Desktop) и AppleWalletNotificationService (обновление карточки через APNs для iOS).

В фоновую очередь планируется OrderReadyCascadeJob.

Шаг 2: Проверка активности (Presence Filter)

[ ] Шаг 2.1: TDD для OrderReadyCascadeJob (Presence Check)

Given: Заказ переведен в статус ready, запускается OrderReadyCascadeJob.

When: Джоба проверяет наличие активной WS-сессии клиента в Redis по ключу order:{id}:online.

Then:

Если online == true: Каскад завершается. В лог пишется: [Cascade][Order #X] User is online via WebSocket. SMS skipped. Вызов SmsRuClient не происходит.

Если online == false или ключ отсутствует: Переход к Шагу 3.

При сбое подключения к Redis: ошибка перехватывается, джоба делает стандартный retry без потери логики.

Шаг 3: Канал SMS.ru (Платный SMS Fallback)

[ ] Шаг 3.1: TDD для валидации длины и отправки SMS

Given: Пользователь офлайн (online == false).

When: Вызывается SmsRuClient.send_sms.

Then:

Текст сообщения CODE:BLACK. Заказ готов! codeblack.xyz/o/{order_hash} валидируется на длину <= 70 символов.

Уточнение 2026-10-24: фактический текст SMS «CODE:BLACK. Готов! {host}/o/{hash}», хост из SHOP_SMS_LINK_HOST, затем APP_HOST (prod: codeblack.coffee), длина 65 из 70; см. TASK-39-SMS-READY-LINK-ORDER-HISTORY-EXT

Если длина > 70 символов: Генерируется ValidationError, джоба переходит в статус failed без выполнения сетевого запроса (защита от лишних списаний за 2+ SMS).

Если валидация пройдена: Выполняется POST https://sms.ru/sms/send с параметрами api_id, to, msg, json=1.

Результат (успех или код ошибки от API sms.ru) сохраняется в таблице notification_histories (связанной с order_id).

[ ] Шаг 3.2: TDD для обработки сетевых сбоев SMS.ru

Given: Пользователь офлайн, запускается SmsRuClient.send_sms.

When: API sms.ru возвращает HTTP-ошибку (500 Internal Server Error, 502 Bad Gateway или Net::OpenTimeout).

Then:

Сетевое исключение перехватывается.

В notification_histories создается запись со статусом failed и текстом ошибки.

В лог записывается: [Cascade][Order #X] SMS.ru delivery failed: <error_message>.

Основной процесс не падает с Unhandled Exception.

3. Стратегия тестирования

Фреймворк: RSpec + WebMock (для мокирования вызовов WebPush, APNs и SMS.ru) + FactoryBot.

Пути к файлам тестов:

spec/requests/api/v1/barista/orders_spec.rb

spec/jobs/order_ready_cascade_job_spec.rb

spec/services/web_push_service_spec.rb

spec/services/apple_wallet_notification_service_spec.rb

spec/services/sms_ru_client_spec.rb

Критичные тест-кейсы (Edge Cases):

Presence Check (Online): Если order:{id}:online == true, то вызов SmsRuClient.send_sms никогда не происходит (expect(SmsRuClient).not_to receive(:send_sms)).

Presence Check (Offline): Если order:{id}:online == false, вызывается SmsRuClient.send_sms.

SMS Validation Failure: Передача строки из 71+ символа блокирует отправку до вызова HTTP-клиента.

Push Services Parallel Run: Запуск задачи ready инициирует отправку и WebPushService, и AppleWalletNotificationService параллельно, не блокируя друг друга.

4. Критерии приемки (Exit Criteria)

[ ] Все новые тесты успешно проходят (rspec без ошибок).

[ ] Линтер и статический анализатор (rubocop / tsc) выполняются без предупреждений.

[ ] Цепочка последовательно и корректно отрабатывает логику: PWA WS / Push -> Redis Presence Check -> SMS.ru.

[ ] Все секреты (SMS_RU_API_ID, SMS_RU_SENDER, VAPID/APNs ключи) вынесены в .env и не содержатся в коде.

[ ] Покрытие тестами (Coverage) новых сервисов и джобы составляет 100%.

[ ] Сетевые сбои sms.ru корректно логируются и не приводят к критическому падению Sidekiq-воркеров.

---

## Заметки агента

- Ревизия #39: Telegram **убран** из каскада (v1: WS→TG→SMS).
- Стек CoffeeOS: Minitest / Solid Queue / Rails.cache / FCM+Wallet уже есть / `order_notification_logs` вместо `notification_histories`.
- Маппинг имён — в `docs/operations/session/todo.md`.
- 2026-12-24: Патч 1 и Патч 2 прочитаны через Google Docs MCP (`134SH9AG…`) и вставлены ниже дословно. Правки только форматирования экспорта MCP. Текст заказчика не менялся.

---

**Патч 1: 17.09.2026
**
Основание: аудит от 17.09.2026, факты `app/services/shop/guest_order_broadcaster.rb:44–52`, `app/services/shop/order_ready_cascade_job.rb:17–25`, `app/services/shop/order_ready_paid_notifier.rb:7,39–55`.
### **Расхождение
**
**Subtask 2.1
**
Given: заказ переведён в `ready`, после grace-периода проверяется Presence клиента.  
When: клиент не находится онлайн по WebSocket / Presence отсутствует или `false`.  
Then: запускается SMS fallback.
По факту:
1. при `ready` выполняется `mark_offline!`, после чего `OrderReadyCascadeJob` ставится с задержкой `SMS_GRACE = 15.seconds`;
1. до выполнения job новый Cable `subscribed` снова вызывает `mark_online!`;
1. при `online? == true` job завершает каскад с `SMS skipped` и не вызывает SMS notifier;
1. клиентский reconnect может произойти примерно через 5 секунд, то есть внутри 15-секундного grace-периода.
Факты:  
`app/services/shop/guest_order_broadcaster.rb:49–52  
app/channels/guest_order_channel.rb:9–10  
app/assets/javascripts/shopOrderCable.js:52–63,66–72  
app/services/shop/order_ready_cascade_job.rb:10,17–21
`
Расхождение: Presence после `ready` может снова стать `online` до проверки fallback, вследствие чего SMS не отправляется даже при сценарии, для которого предусмотрен SMS fallback.
Дополнительное расхождение: TASK предусматривает обработку ошибки Redis/Presence с retry, но текущая реализация `OrderReadyCascadeJob` не содержит отдельного rescue вокруг Presence; ошибка cache re-raise.
Факты:  
`app/services/shop/order_ready_cascade_job.rb:16–25  
test/jobs/order_ready_cascade_job_test.rb:95–104
`

**Subtask 3.1
**
Given: клиент offline, бесплатные каналы каскада уже выполнены, SMS fallback разрешён.  
When: вызывается SMS notifier.  
Then: SMS отправляется через `SmsRuClient` с текстом:
`CODE:BLACK. Заказ готов! codeblack.xyz/o/{order_hash}
`
По факту используется:
`CODE:BLACK. Заказ готов! #{order_number}
`
Факт: `app/services/shop/order_ready_paid_notifier.rb:7,39
`
Расхождение: отсутствует предусмотренная TASK короткая ссылка `codeblack.xyz/o/{order_hash}`.
При этом маршрут/redirect `codeblack.xyz/o/{order_hash}` в текущем репозитории не обнаружен.

**Subtask 3.1 — лимит SMS
**
TASK требует не более 70 символов.
Текущий шаблон гарантированно укладывается в лимит:
1. фиксированная часть: 26 символов;
1. `order_number` ограничен 20 символами;
1. максимум: 46 символов.
Факты:  
`app/services/shop/order_ready_paid_notifier.rb:7  
db/schema.rb:645
`
Однако переход на URL с UUID/hash требует отдельного контроля длины: вариант с UUID около 36 символов вместе с текущей фиксированной частью превышает 70 символов.
Следовательно, итоговый SMS-контракт должен быть определён так, чтобы фактический URL + текст гарантированно укладывались в 70 символов.

**Subtask 3.2
**
Given: SMS.ru возвращает timeout / 5xx / сетевую ошибку.  
Then: ошибка фиксируется в `OrderNotificationLog`, worker не падает.
По факту этот сценарий реализован и не требует изменения.
Факты:  
`app/services/shop/sms_ru_client.rb:711–721  
app/services/shop/order_ready_paid_notifier.rb:51–55
`
### **Исправленный сценарий
**
1. **Subtask 2.1 (patch v2):** Given заказ переведён в `ready`, When завершён `SMS_GRACE`, Then Presence проверяется по согласованному контракту каскада таким образом, чтобы кратковременный Cable reconnect внутри grace-периода не приводил к ложному `SMS skipped`, если клиент фактически не получил/не просматривает уведомление.
1. **Subtask 2.1 (patch v2):** Given Presence/cache недоступен, When `OrderReadyCascadeJob` выполняет проверку Presence, Then ошибка обрабатывается согласно контракту TASK с retry и не приводит к неконтролируемому падению worker.
1. **Subtask 3.1 (patch v2):** Given бесплатные каналы уведомления выполнены и клиент находится в состоянии, допускающем SMS fallback, When вызывается SMS notifier, Then используется `Shop::SmsRuClient.send_message!`.
1. **Subtask 3.1 (patch v2):** Given SMS fallback выполняется, Then текст SMS содержит короткую ссылку на предусмотренный TASK entrypoint `codeblack.xyz/o/{order_hash}` вместо `#order_number`.
1. **Subtask 3.1 (patch v2):** Given формируется SMS, Then итоговая строка проходит проверку `<= 70` символов до любого HTTP-запроса в SMS.ru.
1. **Subtask 3.2:** Given SMS.ru возвращает timeout/5xx/network error, Then создаётся failed-запись в `OrderNotificationLog`, ошибка логируется, worker не падает. Существующее поведение сохранить.
### **Не трогать
**
См. `docs/operations/session/COMPONENT_MAP.md` строки 19–20, 35–39.
**Общая граница **`GuestOrderBroadcaster`**:
**
1. не менять контракт и порядок бесплатных каналов `WebSocket → WebPush → Apple Wallet`;
1. не удалять и не заменять существующие WebSocket/WebPush/Apple Wallet уведомления;
1. не изменять `OrderStatusSheet`/status UI;
1. не переносить SMS в синхронный путь запроса изменения статуса;
1. не отправлять SMS вместо бесплатных каналов;
1. SMS является только последним fallback-каналом при выполнении условий каскада.
`GuestOrderBroadcaster` является общим узлом для ready-side-effects, Presence reset, cascade enqueue и push/wallet. Изменения в нём допустимы только в части, необходимой для корректной границы перехода в SMS fallback.
### **Scope
**
**Разрешено:
**
1. исправить механизм определения состояния Presence в рамках `SMS_GRACE`;
1. исправить обработку ошибки cache/Presence согласно контракту TASK;
1. исправить SMS template и способ формирования предусмотренной короткой ссылки;
1. добавить/уточнить тесты cascade, Presence и SMS;
1. добавить тест, который проверяет, что бесплатные каналы не заменяются SMS;
1. добавить тест на реальное условие перехода в SMS fallback;
1. добавить тест на точный SMS-текст и ограничение `<= 70` до HTTP.
**Запрещено:
**
1. менять бизнес-логику `ready`;
1. менять существующие WebSocket/WebPush/Apple Wallet каналы;
1. превращать SMS в основной канал;
1. отправлять SMS синхронно из `update_status`;
1. менять status UI или маршрут `#/order/:id` без отдельного продуктового требования;
1. удалять `OrderReadyCascadeJob`;
1. менять `OrderNotificationLog` на другую модель без отдельного основания;
1. добавлять новый fallback-канал, не предусмотренный TASK.
### **TDD-проверка
**
Обязательные проверки:
1. `ready` → бесплатные уведомления выполняются → cascade job ставится.
1. клиент online → SMS не вызывается.
1. клиент offline / Presence отсутствует → SMS вызывается.
1. Cable reconnect внутри grace-периода не создаёт некорректный `SMS skipped`.
1. ошибка Presence/cache → предусмотренный retry.
1. SMS содержит точный согласованный текст и короткую ссылку.
1. SMS `>70` символов блокирует HTTP-запрос.
1. timeout/5xx SMS.ru → `failed` в `OrderNotificationLog`, worker не падает.
1. бесплатные WebSocket/WebPush/Apple Wallet остаются работоспособными и не заменяются SMS.
1. отсутствующий телефон / отсутствующий customer не приводит к HTTP-запросу SMS.ru.
После Build → Review и зелёных тестов обновить `COMPONENT_MAP.md` точечно по каждому затронутому файлу. До Review `COMPONENT_MAP.md` не изменять.

Патч 2: 23.12.2026

Статус: отдельный второй патч к TASK #39. Не заменяет, не переписывает и не отменяет Патч 1 от 17.09.2026.

Основание: read-only аудит от 23.12.2026. Подтверждённое расхождение между сценарием TASK и фактическим порядком постановки и выполнения "OrderReadyCascadeJob".

Связанные компоненты: "OrderReadyCascadeJob", "GuestOrderBroadcaster", "WithTenantPgContext", "Barista::BaseController".

1. Почему это именно Патч 2

Патч 1 от 17.09.2026 уже зафиксировал исправления, связанные с Presence, SMS fallback, обработкой ошибок Redis и формированием SMS-ссылки.

Настоящий патч возник по результатам отдельного аудита от 23.12.2026 и относится к другой проблеме: фоновая задача "OrderReadyCascadeJob" может начать выполняться до фиксации изменения статуса заказа во внешней транзакции запроса баристы.

Это не повторное исправление сценариев Патча 1 и не возврат ранее удалённой функциональности.

Нумерация обязательна:

- Патч 1 — 17.09.2026: Presence, SMS fallback и SMS-контракт.
- Патч 2 — 23.12.2026: отложенная постановка "OrderReadyCascadeJob" до COMMIT внешней транзакции.

Патч 1 сохраняется в документе без изменений. Новый раздел добавляется после него.

2. Расхождение

Subtask 1.1 — постановка "OrderReadyCascadeJob" после перехода заказа в "ready".

- Given: заказ переводится из "preparing" в "ready" внутри запроса баристы.
- When: "GuestOrderBroadcaster" вызывает "OrderReadyCascadeJob.perform_later" до завершения внешней транзакции "WithTenantPgContext".
- Then: задача должна обрабатывать уже зафиксированный переход заказа в "ready".

Фактическое поведение по аудиту:

1. "GuestOrderBroadcaster" ставит "OrderReadyCascadeJob" до завершения внешней транзакции.
2. Solid Queue может сделать задачу доступной воркеру до COMMIT этой транзакции.
3. Воркер использует отдельное соединение с БД и может прочитать прежний статус "preparing".
4. Проверка "return unless order&.ready?" завершает выполнение задачи.
5. В этом случае SMS notifier не вызывается, запись в "order_notification_logs" не создаётся.

Факт: "app/jobs/shop/order_ready_cascade_job.rb:10–11".

Расхождение: сценарий TASK предполагает обработку уже зафиксированного перехода в "ready", однако текущий порядок постановки задачи допускает её выполнение до COMMIT внешней транзакции.

3. Исправленный сценарий

- [ ] Subtask 1 (patch v1): отложенная постановка "OrderReadyCascadeJob" до COMMIT внешней транзакции.
  
  Given: заказ переводится из "preparing" в "ready" внутри внешней транзакции запроса баристы.
  
  When: "GuestOrderBroadcaster" инициирует постановку "OrderReadyCascadeJob".
  
  Then:
  
  - задача не становится доступной воркерам до COMMIT внешней транзакции;
  - после COMMIT задача становится доступной для выполнения;
  - при выполнении задача читает заказ со статусом "ready";
  - при валидном клиенте и телефоне вызывается "OrderReadyPaidNotifier" согласно существующим условиям;
  - существующие правила SMS-отправки и дедупликации сохраняются;
  - при rollback внешней транзакции задача не выполняется и не остаётся доступной в очереди.

4. Не трогать

- "GuestOrderBroadcaster" — сохранить существующие условия вызова и порядок остальных действий. Изменять только при доказанной технической необходимости для корректной границы COMMIT.
- "OrderStatusPushNotifier", "ReadyPushJob", "FcmClient" — зона TASK_92. Не включать исправление Push в этот патч.
- "WithTenantPgContext" и "Barista::BaseController" — общая транзакционная инфраструктура TASK_93-G. Не изменять.
- "ApplicationJob" — глобальное поведение фоновых задач. Не изменять.
- "SmsRuClient" — общий компонент SMS и PhoneOtp, TASK_89. Не изменять.
- "OrderReadyPaidNotifier", "OrderReadySmsLink" — бизнес-логику и формирование текста SMS не изменять.
- Удалённую проверку Presence и отсутствие grace period — осознанные решения от 06.11.2026. Не возвращать.
- Существующее поведение Wallet, Cable и Push сохранить.

5. Scope

Разрешено:

- "app/jobs/shop/order_ready_cascade_job.rb" — реализовать отложенную постановку именно "OrderReadyCascadeJob" до COMMIT внешней транзакции;
- "test/jobs/order_ready_cascade_job_test.rb" — добавить проверки поведения задачи;
- "test/services/shop/guest_order_broadcaster_test.rb" — проверить постановку задачи и отсутствие регрессий;
- добавить интеграционный тест полного пути через "Barista::OrdersController#update_status";
- проверить совместимость выбранного механизма с ActiveJob 8.1.4.1 и Solid Queue.

Запрещено:

- менять глобальные настройки ActiveJob и "ApplicationJob";
- переносить транзакцию или менять "WithTenantPgContext";
- менять бизнес-логику "GuestOrderBroadcaster" и соседних каскадов без доказанной необходимости;
- возвращать задержку SMS или Presence;
- менять SMS-шаблон, отправку SMS.ru и обработку ошибок;
- включать исправление "ReadyPushJob" или других Push-компонентов в этот патч;
- изменять Wallet, Cable и клиентский интерфейс.

6. TDD-проверки

1. RED — отложенная постановка

- Внутри открытой внешней транзакции вызвать broadcaster для заказа "ready".
- Проверить, что задача ещё не доступна воркерам до COMMIT.
- После COMMIT проверить, что задача поставлена в очередь и доступна для выполнения.

2. RED — rollback

- Вызвать broadcaster внутри внешней транзакции.
- Выполнить rollback.
- Проверить, что задача не выполняется и не остаётся доступной в очереди.

3. RED — полный путь запроса

- Использовать интеграционный тест с отключёнными transactional tests.
- Выполнить запрос через "Barista::OrdersController#update_status".
- Дождаться COMMIT внешней транзакции.
- Проверить, что задача видит заказ в статусе "ready".
- Проверить вызов notifier и ожидаемую запись уведомления при выполнении существующих условий.

4. GREEN — регрессия

- Существующие тесты broadcaster и cascade job остаются зелёными.
- Проверка "at: nil" в "test/services/shop/guest_order_broadcaster_test.rb:235" остаётся зелёной: задержка не возвращается.
- Проверки отсутствия Presence остаются зелёными.
- Существующие правила SMS и дедупликации не меняются.

5. Проверка механизма

- Подтвердить поведение "enqueue_after_transaction_commit" на используемой версии ActiveJob 8.1.4.1 и Solid Queue.
- Доказать, что отложенная постановка привязана именно к завершению внешней транзакции "WithTenantPgContext", а не только вложенной транзакции сервиса.
- Не считать тест с обычным test adapter достаточным доказательством production-поведения.
- Не выбирать способ реализации до проверки его фактической работы с используемой конфигурацией очереди.

7. DoD

- Задача становится доступной воркерам только после COMMIT внешней транзакции.
- При rollback задача не выполняется и не остаётся доступной в очереди.
- После COMMIT задача видит заказ в статусе "ready".
- Notifier вызывается по существующим правилам.
- Существующие тесты каскада проходят.
- Проверена работа механизма на ActiveJob 8.1.4.1 и Solid Queue.
- Push, Wallet, Cable, SMS-текст и общая транзакционная инфраструктура не изменены.
- Полный набор тестов задачи зелёный.

8. Связь с последующими задачами

Этот патч относится только к SMS-цепочке TASK #39 и исправляет момент доступности "OrderReadyCascadeJob" после COMMIT.

Аналогичная проверка и возможное исправление "ReadyPushJob" относятся к отдельной работе в зоне TASK_92. Не включать их в текущий патч и не считать автоматически выполненными после его завершения.

"COMPONENT_MAP.md" не изменять на этапе Spec или Build. Обновить его точечно только после Review и зелёных тестов.
