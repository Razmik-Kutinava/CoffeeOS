# CHANGELOG

## Шапка

**Текущий месяц:** `2026-12` (ноябрь ниже, в архив — при `/ctx-trim`)  
**Архив:** [`archive/README.md`](archive/README.md) — `CHANGELOG-2026-06.md` … `CHANGELOG-2026-08.md` · **`CHANGELOG-2026-09-early.md`** · **`CHANGELOG-2026-09.md`** (18–30) · **`CHANGELOG-2026-10.md`** (ctx-trim 2026-11-02)

> Агент: **не читать** весь CHANGELOG на старте. Писать новую запись сверху текущего месяца.

---

## Текущий месяц (2026-12)

## 2026-12-25 — docs: ops after CI green TASK_124

- CI [51740129642](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/51740129642): 2572 runs, 0 failures, 1 skip · brakeman/bundler-audit/importmap/rubocop PASS · system-test skip (нет `test/system`).
- Semgrep [51740129670](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/51740129670) · CodeQL [51740129690](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/51740129690) green. Deploy — апрув.

## 2026-12-25 — /review: TASK_124 повтор без обязательного email

- `historyRepeatAdapter.js`: повтор из истории ЛК/чека больше не требует локальные имя и email; `POST /orders` шлёт их только если есть. Quick Repeat / Checkout / CheckoutIdentity / Receipt builder не менялись.
- Local: JS 27/0 + 2/0 · Rails 26/0 · crit-audit CLEAN. RED `cecf2203` → GREEN `a93b1c15`. Entire `01MANY1BWR5W8QAJD9QE7P0SSJ`. Deploy — апрув.

## 2026-12-25 — docs: SPEC TASK_124 (повтор без обязательного email)

- Блокер только клиентский: `historyRepeatAdapter.js` + `loadGuestProfile()` без полного name/email. Сервер `CheckoutIdentity` и Receipt Phone уже допускают заказ без email при verified phone.
- Решение: снять гейт только в адаптере; `shopGuestProfile.js` / Quick Repeat / Checkout не трогать. Код продукта ещё не менялся.

## 2026-12-25 — docs: intake TASK_124 (повтор без обязательного email)

- Дословно сохранён Google Doc TASK_124: повтор из истории ЛК / чека без обязательных локальных имени и email; подтверждённый телефон остаётся; Quick Repeat и Checkout не scope.
- Код не менялся. Дальше PHASE 1 SPEC.

## 2026-12-24 — Fly v538: TASK_123 + TASK_122 + #39 Патч 2 + RUBY-1X/1Y

- Deploy [51610474652](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/51610474652) · image `01MAM97CYC8M7E3DVNPP2D53F6` · HEAD `dd4de785` · миграций нет.
- Local: зона 135/0 + JS 2/0; широкий suite без `test/integration/shop/` 1800/0 (2 skip). Полный shop — CI [51604531899](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/51604531899) green (Windows hang).
- Эконом: Sentry 24h 0 новых · Fly logs 5xx 0 · Neon skip · УК skip · MCP Point A PASS (каталог, checkout wizard, return 302, профиль гостя). [MCP](../milestones/veha_2/artifacts/mcp/fly_v538_2026-12-24/MCP_RESULT.md).
- `codeblack.coffee/payment/success|fail` → 302; Sentry RUBY-1X/1Y resolved. Live OTP / ready push+SMS / живой банк — владелец.

## 2026-12-24 — /review: TASK_123 изоляция платёжных профилей

- OTP нового телефона при занятой verified-сессии создаёт отдельный `mobile_customers`; карты и телефон прежнего аккаунта не перезаписываются.
- Checkout сбрасывает `savedCards` при смене телефона и новой OTP. Уникальный индекс `card_hash` не меняли. СБП / RebillId / `GetCardList` не трогали.
- Local: Rails 42/0 · JS 2/0 · crit-audit CLEAN. RED `d6c3a533` → GREEN `0911f48c`. Entire `01MAM6STAYHVJZ8KS4M5Y5KQWZ`. CI green [51603934233](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/51603934233) + Semgrep/CodeQL. Deploy — апрув.

## 2026-12-24 — docs: SPEC TASK_123 (изоляция платёжных профилей)

- Репро: OTP нового телефона B при сессии A оставляет тот же `customer_id` и все карты A.
- Решение 4.2: уникальный индекс `card_hash` не менять; банк даёт разные CardId/RebillId на разные CustomerKey. Код продукта ещё не менялся.

## 2026-12-24 — docs: intake TASK_123 (изоляция платёжных профилей)

- Дословно сохранён Google Doc TASK_123: независимые `customer_id` / `CustomerKey` / списки карт; общая физическая карта не склеивает телефонные аккаунты.
- Код не менялся. Дальше SPEC; Build общей карты — после сверки идентификаторов (Subtask 4.1–4.2).

## 2026-12-24 — /review: TASK_122 ReadyPushJob после COMMIT

- `ReadyPushJob` ставится в очередь только после COMMIT внешней транзакции баристы (`enqueue_after_transaction_commit` локально на job). Notifier / broadcaster / `ApplicationJob` / SMS не трогали.
- Local: Push зона 87/0 · crit-audit CLEAN · COMPONENT_MAP строка `ReadyPushJob`.
- RED `8abcea27` → GREEN `2d472f4b`. Entire `01MAM3BAQPRYXMHGTHW9DTW5R9`. CI green [51600007131](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/51600007131) + Semgrep/CodeQL. Deploy — апрув. Тот же `develop` несёт #39 Патч 2 и fix RUBY-1X/1Y.

## 2026-12-24 — docs: SPEC TASK_122 (ReadyPushJob после COMMIT)

- Сверен код: job ставится из `OrderStatusPushNotifier` внутри транзакции баристы; guard `ready?` может тихо выйти, если воркер прочитал `preparing`.
- TASK_92 не требовал COMMIT явно → классификация доп. задачи сохранена. Механизм: тот же локальный флаг, что у cascade job. Код продукта ещё не менялся.

## 2026-12-24 — docs: intake TASK_122 (ReadyPushJob после COMMIT)

- Google Doc TASK_122 прочитан через MCP; текст 1:1 в `customer_tasks/TASK-122-…`. Код не менялся.
- CBR #122. Расширяет TASK_92. #39 Патч 2 Review уже закрыт.

## 2026-12-24 — /review: #39 Патч 2 cascade job после COMMIT

- `OrderReadyCascadeJob` ставится в очередь только после COMMIT внешней транзакции баристы (`enqueue_after_transaction_commit`). Presence/grace не возвращались. `ReadyPushJob` не трогали (TASK_122).
- Local: cascade зона 66/0 · payment-return + sentry filter 20/0 · crit-audit CLEAN · COMPONENT_MAP + `pwa-realtime`.
- RED `15cb5af1` → GREEN `97467574`. CI сначала красный на `scan_ruby` (новые GHSA в advisory-db, lock не менялся) → gem bump `b0696fb5`. CI green [51596325747](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/51596325747) + Semgrep/CodeQL. Deploy — апрув. Тот же push несёт fix RUBY-1X/1Y.

## 2026-12-24 — fix: gem bump для bundler-audit CI

- `bootsnap` ≥1.27.1 · `kamal` ≥2.13.0 · `rack-mini-profiler` ~>5.0 ≥5.0.2 · `rdoc` ≥8.2.0 · `rubyzip` ≥3.9.0. Local `bundler-audit`: No vulnerabilities found.

## 2026-12-24 — docs: SPEC #39 Патч 2 (cascade job после COMMIT)

- Сверен код: job ставится внутри транзакции баристы; на проде Solid Queue на отдельном соединении может увидеть job до COMMIT.
- Механизм: локальный `enqueue_after_transaction_commit` на `OrderReadyCascadeJob` (ActiveJob 8.1.4.1 + Solid Queue second pool). Код продукта ещё не менялся.

## 2026-12-24 — docs: intake #39 Патч 2 (cascade job после COMMIT)

- Google Doc каскада прочитан через MCP; Патч 1 (17.09.2026) и Патч 2 (23.12.2026) дословно в ТЗ #39. Код не менялся.
- CBR #39: статус intake Патч 2. TASK_122 — следующий шаг после апрува, в этот коммит не входил.

## 2026-12-23 — fix: Sentry RUBY-1X/1Y возврат из банка + шум runner

- `PaymentReturnsController`: `redirect_to …, allow_other_host: true` (хост только из ENV `TBANK_RETURN_URL`), `order_id` через `CGI.escape` — убран 500 при запросе на другой домен (`codeblack.coffee` → `coffeeos.fly.dev`).
- `SentryNoiseFilter`: `SyntaxError`, `Encoding::CompatibilityError` из runner/console не шлём (RUBY-1M, RUBY-27).
- RED `0be914e9` → GREEN `13e7cb34` · 210 тестов PASS · без push/deploy.

## 2026-12-20 — 🚀 deploy: browser Sentry + payment-alert Brevo

- GHA deploy [50629493605](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50629493605) · image `deployment-01MA9S86R8BH3TAPT88DTZ322B` · v537 · HEAD `f41c5a81`.
- Fly secret `SENTRY_BROWSER_DSN` · Point A meta DSN + shop 200 · эконом PASS · [MCP](../milestones/veha_2/artifacts/shop_browser_sentry/mcp/fly_2026-12-20/MCP_RESULT.md).
- CI fix: jwt≥3.3.1 / trix≥2.1.20 / crass≥1.0.10 (`f41c5a81`) после bundler-audit RED.

## 2026-12-20 — /review + deploy: browser Sentry + payment-alert Brevo

- Два коммита: `e4f31141` shop `@sentry/browser` (meta DSN, scrub, CSP de ingest, probe) · `ff7659b2` canary alerts → Brevo.
- Local: JS sentry 9/0 · linkage 5/0 · payment_alert 1/0 · canary 9/0 · crit-audit CLEAN · Entire `01MA9RF6BRM7ZTWTBNQW9A3PF0` на `78603bf6`.
- CI green [50628932526](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50628932526) (+ Semgrep/CodeQL).
- ⚠️ Субагенты: nudge перед deploy (не блокер).

## 2026-12-20 — ops: Fly logs token + payment-alert → Brevo

- Windows `fly logs` skip: CLI не читает `~/.fly/config.yml` → `bin/fly-tools/with_fly_token.ps1` (+ docs FLY_DEMO_STAND / dev-gates).
- `PaymentAlertEmailDelivery` → `Shop::BrevoClient` (как чек/OTP); `from` = `MAIL_FROM`; пустой `PAYMENT_ALERT_EMAIL` — no-op.
- Rake `payments:alert_probe`; тесты canary/mailer зона 9/0.
- Live: Fly logs PASS · Brevo probe `{"ok":true,"mode":"API"}` на `PAYMENT_ALERT_EMAIL` · Point A `/up`+shop 200.
- Secrets на Fly уже есть (`PAYMENT_ALERT_EMAIL`, `BREVO_API_KEY`, `MAIL_FROM`) — новых не нужно.
- 👤 подтвердить inbox «пришло» · **deploy кода** (апрув) чтобы канарейка не била localhost:25.

## 2026-12-18 — 🚀 deploy: bank-form + promoOfferVisible

- GHA [50307364799](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50307364799) · image `deployment-01MA4P72MAGQAF6J7B8WXGPP9P` · HEAD `2770c9e9`.
- Эконом: Sentry 0 новых/-2h · Fly logs skip (нет token) · MCP Point A `/up`+shop PASS · бандл Checkout с `promoOfferVisible`.
- [MCP_RESULT](../milestones/veha_2/artifacts/new_card_tbank_bank_form/mcp/fly_2026-12-18/MCP_RESULT.md). 👤 live «Картой +».

## 2026-12-18 — /review: новая карта bank-form + promo UI

- Local JS 29/0 · Rails 96/0 · crit-audit CLEAN · Entire `01MA4NCRK7J4KX33CDAE6DP6SD` на `40202fb2`.
- CI green [50306185835](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50306185835) (lint fix `e53f871b`).
- COMPONENT_MAP: не требуется (внутренняя логика промо-текста).
- ⚠️ Субагенты: перед deploy настаиваем bugbot+security.

## 2026-12-18 — feat: новая карта bank-form + promo UI cart≤ [GREEN]

- `promoOfferVisible`: текст 11 ₽ только если cart > promo (как `GrowthPromo.price!`).
- PaymentMethodsSheet: `showPromoOffer` вместо голого `promoEligible`.
- Тесты: bank-form flow · CONFIRMED без RebillId · campaign off · promo i18n.
- ISSUES: промо-подпись при итоге ≤ промо — закрыт.

## 2026-12-18 — docs: intake+SPEC новая карта через банковскую форму Т-Банка

- ТЗ `TASK-Новая-карта-через-банковскую-форму-Т-Банка.md` (1:1) · артефакты `new_card_tbank_bank_form/` · строка CBR · `todo.md` SBR SPEC.
- Scope: «Картой +» → PaymentURL → RebillId/UserCards + GrowthPromo UI; Build после Spec Review.
- Связано: #75 · Промо 11 Вариант А · ISSUES промо-подпись при cart ≤ promo.

## 2026-12-17 — feat: pay_attempt телеметрия оплаты

- `POST /shop/api/payments/pay_attempt` (whitelist stage/reason/http_status/bundle/ua_class/inapp) → серверный Sentry `checkout_pay_attempt` + structured log; без миграции.
- Клиент: стадии tap / gate_blocked / request_sent / response / redirect; fire-and-forget; bundle Checkout-*.
- Throttle 60/min (+`.json`), `params.permit`, filter `:phone`. bugbot/security PASS (throttle hole закрыт).

## 2026-12-17 — fix: pay-gate «Оплатить» (без silent-exit)

- Ранний выход → понятное сообщение; `not_identity_ready` открывает шаг подтверждения номера.
- Profile race: игнор ответов, запрошенных до `identityVerifiedAtMs`; ответ после verify — источник правды.
- Soft-disabled клик → `onPay` / гейт; `disabled={payDisabled}` во всех FSM.
- Sentry-хук `checkout_pay_blocked` + enum reason, once/session (in-memory + sessionStorage); browser SDK на витрине пока нет.
- Тест: `checkout_sheet_pay_silent_exit_test.mjs` 17 PASS · bugbot/security PASS · коммит **без push**.

## 2026-12-17 — Point A: «Оплатить» без POST (расследование)

- Live 07:58 UTC: сессия живая (`cart/add`, `config`, `user/cards` 200), **`POST /shop/api/orders` отсутствует**, orders/payments за окно = 0.
- Клиент: silent early-exit до fetch (`!sheetCanPay` / disabled DEFAULT / `!isPayFsmClickable`). Pending/localStorage и 10₽ vs промо 11₽ путь не глушат.
- Репро-тест: `test/javascript/checkout_sheet_pay_silent_exit_test.mjs` (14 PASS). Продуктовый фикс — по апруву.

## 2026-12-16 — Fly: payment-trust выкат + light canary

- Push `037e4f66` · CI green · бэкап Neon [49807605539](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49807605539) · deploy image `deployment-01M9ZJ1RJ65XZFP7K2Y75X676G` · таблица `payment_form_hosts_seen` на проде.
- Secrets: `PAYMENT_CANARY=1`, interval 60, `LIGHT=1`, alert email, `SHOP_NEW_CARD_BANK_FORM=1`. Старой `PAYMENT_FORM_ALLOWED_HOSTS` нет.
- Канарейка light вручную: job PASS ~2.7s. Тест письма через ActionMailer → localhost:25 отказ (нужен Brevo/SMTP для алертов — отдельно).
- 👤 Point A: живой тап карты / отмена+/pay / просрочка.

## 2026-12-16 — /pay: гейт отмены и срока + canary [GREEN]

- `007641e2`: `/pay` 302 только при `pending_payment` + pending-форма + открытый `redirect_due_at` (запас 30 с). Отмена/failed → 410 «Заказ отменён»; срок → 410 «Время оплаты истекло»; AUTHORIZED/`succeeded` → `#/payment-result`.
- Канарейка проверяет API-хосты даже после падения Init; `mark_ran!` в начале job. EndpointHealth: overall ≥ 2×check, DNS не затирается.
- CA-002/CA-003 `fixed`. crit-audit CLEAN. Push и deploy — по апруву.

## 2026-12-16 — /review payment-trust: BLOCKED CA-002/003

- Local зона PASS. Bugbot + security по диффу. `/pay` после отмены с `processing` и после `redirect_due_at` всё ещё 302 — RED-тесты `d60f676f`, статус `open` (закрыто GREEN `007641e2`).
- Entire на HEAD пустой (Grok session ≠ Cursor transcript). Push и deploy — только по апруву после фикса.

## 2026-12-16 — канарейка формы: раз в час и режим без Init

- Планировщик по-прежнему тикает каждые 15 минут. Выполнение — `PAYMENT_CANARY_INTERVAL_MINUTES`, по умолчанию 60.
- `PAYMENT_CANARY_LIGHT=1` проверяет DNS и сертификат известных хостов формы и API и не вызывает Init на терминале.
- Запасного официального адреса API нет. По умолчанию запросы идут только на `https://securepay.tinkoff.ru/v2`.

## 2026-12-15 — оплата не режется сменой домена формы или API

- Тап «Картой +» ведёт на `/pay/:order_id`. Сервер отвечает 302 на PaymentURL, сохранённый из ответа банка. Браузер адрес формы не получает и хост не сверяет.
- Новый https-хост пишется в `payment_form_hosts_seen` и уходит в Sentry как `New payment form host`. Оплата не останавливается. `PAYMENT_FORM_STRICT=true` по умолчанию выключен. `PAYMENT_FORM_EXTRA_HOSTS` добавляется к встроенному списку.
- `PAYMENT_API_BASE_URLS`: при DNS, TLS, таймауте или 5xx запрос идёт на следующий адрес. Три ошибки подряд — адрес пропускается на 60 секунд. Проверка TLS не отключается, корни Минцифры уже в образе.
- Если все адреса молчат: «Не удалось связаться с банком. Повторите попытку.» СБП упоминается только при `SHOP_SBP_ENABLED` не `0`.
- Канарейка `PaymentFormCanaryJob` каждые 15 минут: Init и Cancel, DNS и срок сертификата, письмо на `PAYMENT_ALERT_EMAIL`.
- Статус **in_progress**: локальные тесты зелёные. Живой тап, CI и выкат ещё не сделаны.

## 2026-12-15 — хосты платёжной формы из PAYMENT_FORM_ALLOWED_HOSTS

- Банк меняет домен формы без предупреждения. Список точных хостов (без масок) читает только `Payments::PaymentFormHosts`. Пустое значение оставляет `pay.tbank-online.com`, `pay.tbank.ru`, `securepay.tinkoff.ru`, `www.tbank.ru`, `tcsbank.ru`, `tbank-online.com`.
- Витрина берёт список из meta `payment-form-allowed-hosts` при открытии страницы, не из бандла. Смена переменной и рестарт процесса меняют хосты без пересборки JS. Те же хосты добавлены в CSP `frame-src` и `connect-src` при старте.
- Хост вне списка или пустой PaymentURL: редиректа нет, в шторке «Оплата временно недоступна». Событие `POST /shop/api/payments/form_event` → Sentry `Payment form unavailable`, теги `component` и `host`, fingerprint по паре component+host. Полный URL не отправляется.
- Статус **in_progress**: push `9db073fc` (вместе с ops `fb734903`). Живой тап «Картой +» и выкат ещё не сделаны. Алерт: [1617397](https://llc-manageengine.sentry.io/monitors/alerts/1617397/).

## 2026-12-14 — карточный редирект: pay.tbank-online.com в allowlist

- Банк отдаёт PaymentURL на `pay.tbank-online.com` (заказы Point A 14.12). Клиентский allowlist пропускал только `tbank.ru` / `tinkoff.ru` / `tcsbank.ru`, редирект отклонялся.
- В `TBANK_PAYMENT_HOST_SUFFIXES` добавлен `tbank-online.com`. Проверка прежняя и строже по userinfo: только `https`, хост равен суффиксу или оканчивается на «.»+суффикс; `username`/`password` в URL отклоняются.
- Серверный `PaymentURL` списка доменов не имеет (отдаёт `http(s)` как есть). CSP и service worker полный уход на форму банка не режут. СБП по-прежнему только `nspk.ru`.
- `node --test test/javascript/shop_card_bank_pay_test.mjs` — 8/8. Bugbot: low на чужой `-inputFormat` (не в коммите). Security: medium+ нет.
- 2026-12-15 push `dc8ad11a`. CI green [49531591104](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49531591104) · Semgrep [49531586579](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49531586579) · CodeQL [49531586573](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49531586573).
- 🚀 deploy [49537489529](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49537489529) image `deployment-01M9WT0M6X3VGJ0M6FXT8QXZMS`. Point A: `/up` 200, каталог открывается, в `shopCardBankPay-q5QXi7pf.js` есть `tbank-online.com`. Sentry 24h: 0 новых unresolved. Fly logs: нет локального токена. 👤 тап «Картой +». [MCP](../milestones/veha_2/artifacts/mcp/fly_tbank_online_allowlist_2026-12-15/MCP_RESULT.md).

## 2026-12-14 — «Картой +»: подсказка про форму банка

- В шторке способов оплаты при `new_card` и форме банка виден текст «Откроется защищённая форма банка после «Оплатить».», у выбранной строки «Картой +» галочка и более яркая рамка. Блок подсказки прокручивается только внутри тела шторки, один раз при появлении.
- Оплата, флаг `SHOP_NEW_CARD_BANK_FORM` и редирект на банк не менялись. `NewCardForm` не трогали.
- Тест `test/javascript/payment_method_new_card_bank_hint_test.mjs` — 6/6. Bugbot: high (scrollIntoView прятал промо и ошибку) → исправлено. Security: medium+ нет.
- Коммит без пуша. На Point A ещё старая сборка.
- 🚀 CI green [49306032166](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49306032166) (test, lint, scan_ruby, scan_js, system-test) · Semgrep [49306032163](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49306032163) · CodeQL [49306032170](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49306032170) · deploy [49306825525](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49306825525) image `deployment-01M9TEM34KPAJWJXMH679RGTSY`. Point A: `/up` 200, в `Checkout-3xBAQJs0.js` есть подсказка и галочка. Sentry 24h: 0 новых unresolved. Fly logs: нет локального токена. 👤 тап «Картой +» на живой оплате.

## 2026-12-10 — Промо 11 ₽ только по подтверждённому телефону (Вариант А)

- Право на промо: подтверждённый телефон (не `recycled_risk`) + отметка «сохранить карту/СБП» + акция включена на точке и порог не исчерпан + по `phone_digest` промо ещё не использовано (глобально). Проверка по хешу карты/СБП из промо убрана; остальные блокировки по карте/СБП без изменений.
- Новая глобальная таблица `growth_promo_claims` (без RLS): атомарный резерв `INSERT … ON CONFLICT (phone_digest)` в транзакции заказа (`OrderCreator`, `SbpPaymentInitiator`), срок = время на оплату + 5 мин; занят — обычная цена. Резерв отменённого заказа освобождается при следующем резерве.
- Списание промо в `Callbacks::PaymentStatusUpdater` при переходе в succeeded, независимо от привязки карты; двойное списание (поздняя оплата после перехвата резерва) — warn + `Rails.error.report` с `order_id`/`phone_digest`.
- `phone_digest` строится после `PhoneNormalizer` (для канонических номеров хеш прежний). Записи о промо больше не удаляются (срок 2 года убран).
- Сняты решения TASK_102: `cover_saved_method!`, `Payments::GrowthLedgerBackfill` + rake; источники `saved_without_promo` / `backfill_pre_promo` не считаются ни в праве, ни в счётчике точки. **Правка старой миграции `20261005140000`**: убран вызов backfill (остался только `add_column :source`).
- `mobile_customers.phone_verified_at` / `phone_verified_via` (`callcheck` | `sms`), без бэкфилла; CHECK добавлен `NOT VALID`, `VALIDATE` — отдельной миграцией `20261210120200` (запись не блокируется).
- Аудит переключателя кампании в УК: `AdminAuditLog` `point_campaign_setting_changed` (кто, request_id, точка, было → стало по enabled/threshold).
- Bugbot: 1 medium (резерв отменённого заказа держался до 35 мин) → fixed. Security: medium+ нет; low-гонка consume vs перехват → условный UPDATE. Полный `rails test` PASS. Коммит без пуша (решение владельца). [ТЗ](../milestones/veha_2/requirements/customer_tasks/TASK-Промо-11-только-по-подтверждённому-телефону.md)

## 2026-12-10 — Новая карта через форму банка Т-Банка (PaymentURL) + автоотмена pending

- Новая карта: полный редирект на `PaymentURL` за флагом `SHOP_NEW_CARD_BANK_FORM` (default 1; 0 → FinishAuthorize). Хост проверяется строго: только https и `tbank.ru` / `tinkoff.ru` / `tcsbank.ru` по границе домена; тесты на `evil-tbank.ru`, `tbank.ru.evil.com`.
- `RedirectDueDate` 30 мин (`SHOP_PAYMENT_REDIRECT_DUE_MINUTES`). Повторный клик отдаёт сохранённый URL; `save_card` первого Init не перезаписывается.
- `reconnect_token` из hash → sessionStorage, затем `history.replaceState` убирает его из адреса.
- FailURL: GetState перед отменой; если банк AUTHORIZED/CONFIRMED — редирект на success.
- Webhook: отдельные уведомления с RebillId/CardId обрабатываются (bind-only) после проверки подписи и идемпотентности.
- Автоотмена: отдельный `Payments::PendingPaymentExpireJob` (каждые 10 мин) — выключен (`SHOP_PENDING_PAYMENT_EXPIRE=0`), dry-run по умолчанию (`SHOP_PENDING_PAYMENT_EXPIRE_DRY_RUN=1`); GetState перед отменой, Cancel для NEW/FORM_SHOWED/3DS_CHECKING… — soft. `StuckPaymentsCheckJob` — только алерты.
- Bugbot (3 medium) исправлены: GetState перед Cancel истёкшего pid при повторном Init (оплачен/нет ответа → заказ не трогаем); pid без `PaymentURL` (от СБП) → новый Init для формы банка; автоотмена учитывает `redirect_due_at`, а не только `created_at`. Security-review: medium+ нет.
- Тесты: зона 1563 runs / 2 fail → 1 статический тест обновлён под `bankForm`, 1 известный флак UserCards (зелёный изолированно, тот же seed). JS оплаты: падения = baseline HEAD (42/11). `vite:build` OK.
- CI-блокеры вне задачи: Brakeman 8.1.1 → Ruby **3.4.13** (CVE-2026-132825 RCE; `.ruby-version` + Dockerfile); bundler-audit → puma 8.2.0, rack 3.2.9, addressable 2.10, image_processing 2.3 (+`ruby-vips` require: false), msgpack, net-ssh, websocket-*. Полный `rails test` 2469/0.
- 🚀 CI green [48497726778](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/48497726778) · deploy GHA [48498351882](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/48498351882) image `deployment-01M9FEMG…` · Point A smoke + бандл + Sentry 0 новых · [MCP_RESULT](../milestones/veha_2/artifacts/mcp/fly_card_bank_form_2026-12-10/MCP_RESULT.md). 👤 live карта + включить автоотмену в dry-run.

## 2026-11 (архив при ctx-trim)

## 2026-11-13 — #73 ОФД / G5 prod probe (без правок кода)

- Local G1–G4: Rails 41 runs / 0 fail · JS OrderReceipt+poll 8/0.
- Прод: `/callbacks/tbank` отвечает 401 на пустой payload; `FiscalReceipt=0`; last tbank Point A 2026-11-05; lazy chunk OrderReceipt с fiscal testids на месте.
- G5 не закрыт: нужен один live pay после fiscal notify ON. [MCP](../milestones/veha_2/artifacts/fiscal_receipts_personal_cabinet/mcp/fly_v525_2026-11-13/MCP_RESULT.md).

## 2026-11-10 — 🚀 SMS «Готов!» + карточка ready на прод

- Push `develop` → `ccd04d32` (SMS GREEN `8f262444` + сверка #75 + CI-фиксы: RuboCop, nokogiri 1.19.7, rails-html-sanitizer 1.7.2, Rails **8.1.4.1**).
- CI green [42830433851](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/42830433851). Deploy GHA [42831055166](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/42831055166): image `deployment-01M72WM4…`, release_command OK, web+worker started.
- Эконом-пачка: Sentry 24h 0 новых · Fly logs skip (нет local fly token) · MCP Point A smoke PASS + бандл readyDismiss · live SMS/карточка — 👤. [MCP_RESULT](../milestones/veha_2/artifacts/mcp/fly_sms_ready_2026-11-10/MCP_RESULT.md).

## 2026-11-06 — сверка #75/#76 промо 11₽: хвосты и статус галочки

- Логику промо, подписку, SMS и web push не меняли. Тесты зоны зелёные: `growth_promo` 20/0, точка/журнал/привязка 57/0, гонка после допроверки 1/0.
- Перевыпуск карты — вне scope (заметки #75): повтор 11 ₽ закрыт телефоном и журналом. Разовая деактивация двойных карт не запускалась; Fly v459 dry-run — 0 групп дублей. Прод не читали и не меняли.
- В уже существующем тесте гонки привязки ответ проигравшего — `:blocked_method_taken` без данных чужой карты. Статус #76 в CBR: код и тесты галочки, не «SPEC /sbr pending». Push и deploy нет.

## 2026-11-06 — SMS «Готов!» сразу и карточка гостя остаётся на ready

- Mobile-заказ в `ready`: SMS уходит сразу, даже если гость онлайн. Пауза ~20с и пропуск «сокет online» сняты. Текст `CODE:BLACK. Готов! {host}/o/{hash}` тот же; повтор и пустой телефон не шлют. Push, FCM, Wallet, препромпт и плашка установки не выключались. Табло бариста не менялось.
- Главный экран: карточка на `ready` с полоской 100% и шагом «Готов»; крестик только там, закрывает гость. `issued` / `closed` / `cancelled` карточку снимают. `GET /shop/api/orders/active` включает `ready`.
- RED `4978600e` · GREEN `8f262444`. Local: Rails 48/0 + соседи 46/0 · JS 90/0. crit-audit CLEAN (CI pending, Fly MCP skip — push и deploy запрещены). Entire: нет id.

## 2026-11-02 — MCP: симуляция SMS-ссылки `/o/{hash}` на Fly v524 (без телефона)

- Happy: short-link → `sms_entry=1` + `#/profile?order=` (гость B11). Conflict: чужая сессия → диалог TASK_117 → Отмена. Invalid HTML. Якоря TTL freshen на 2 тестовых заказах. [MCP_SMS_LINK](../milestones/veha_2/artifacts/mcp/fly_v524_2026-11-02/MCP_SMS_LINK.md). Живая SMS — skip.

## 2026-11-02 — ops: Point A включён в сеть CODE:BLACK

- Прод: `tenants.code_black_member` у `2fdee1ac-…` (Витрина А) `false` → `true` + audit `tenant_code_black_member_changed`. Код не менялся. Чтобы в истории реально были «другие точки», их тоже надо отметить в сети (сейчас sales_point с флагом — только Point A).

## 2026-11-02 — deploy: 🚀 5+6+7 Fly v524 — шаги 12–16 на проде

- `fly deploy` coffeeos → **v524** (HEAD `7d161e84`, без миграций). Эконом-пачка: Sentry ruby 0 новых/24h · Fly logs 5xx 0 · Neon skip · УК skip · MCP Point A PASS (TASK_121 блок/match, TASK_116 история+метка точки, receipt smoke). Очередь 🚀 5/6/7 → `done`. [MCP_RESULT](../milestones/veha_2/artifacts/mcp/fly_v524_2026-11-02/MCP_RESULT.md). Дальше: 👤 SMS на телефоне.

## 2026-11-02 — docs: TASK_121 Subtask 8 CI green — очередь шаг 16 done

- Push `4b69eac3..38d277e2` · CI [41456144439](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41456144439) + Semgrep/CodeQL green · шаг 16 → `done` · CBR #121 Subtask 8. Не задеплоено (🚀 7). Next: 🚀 5/6/7 по апруву.

## 2026-11-02 — feat: TASK_121 Subtask 8 REVIEW — repeat_preview CODE:BLACK (очередь, шаг 16)

- `#repeat_preview` → `CodeBlackCrossPointOrders#find_order!`; цены текущей точки. RED `51c50d5e` → GREEN `70da0ca3`. Local «Проверка» Rails 15/0 + JS 40/0. Ревью диффа вручную (bugbot/security skip). crit-audit CLEAN. Entire `01M6E6SK26KVPBMSJWMAJXCFQ4`. COMPONENT_MAP: да (OrdersController). Без миграции. Не задеплоено (🚀 7).

## 2026-11-02 — ops: эконом-режим пачки приёмки после deploy

- Канон в `coffeeos-dev-gates`: Fly MCP = Chrome DevTools Point A; порядок Sentry→logs→узкий MCP; обязательное vs skip с причиной; запрет молча пропускать hot-path. Отсылки: `coffeeos-index`, `RULES_INDEX`, `agent-workflow`. Код app не тронут.

## 2026-11-02 — docs: SPEC TASK_121 Subtask 8 — повтор заказов других и закрытых точек (очередь, шаг 16)

- Разрыв: `#repeat_preview` = `scope_visible_orders`; `#show` = CodeBlack. План: find через CodeBlack; цены уже по текущей точке; FE без правок. Файлы 2 · Не ломать / Проверка · миграции нет. Код не менялся. Next: `/sbr`.

## 2026-11-02 — docs: intake TASK_121 Subtask 8 — повтор заказов других и закрытых точек (очередь, шаг 16)

- Секция Subtask 8 в `customer_tasks/TASK-121-…md`; Google Docs = локальный 1:1; шаг 16 → `in_progress`; CBR #121; зависимости 12/13 done; статус «ждёт TASK_116» — устаревший снимок. Код не менялся. Next: `/spec`.

## 2026-11-02 — docs: TASK_118 CI green — очередь шаг 15 done

- Push `b96f675b..3e0e1749` · CI [41453248573](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41453248573) + Semgrep/CodeQL green · шаг 15 → `done` · CBR #118. Не задеплоено (🚀 7). Next: `/start` → шаг 16 TASK_121 Subtask 8.

## 2026-11-02 — feat: TASK_118 REVIEW — SMS ready → history CODE:BLACK (очередь, шаг 15)

- Location `#/profile?order=` + `sms_entry` pin; resolve expired/invalid → HTML без bind. RED `7be416af` → GREEN `5422913e`. Local «Проверка» PASS. Ревью диффа вручную (bugbot/security skip). crit-audit CLEAN. Entire `01M6E6SK26KVPBMSJWMAJXCFQ4`. COMPONENT_MAP: нет. Без миграции. Не задеплоено (🚀 7).

## 2026-11-02 — ops: ctx-trim токенов (Sep–Oct archive + шапки + ISSUES)

- CHANGELOG: живой только `2026-11`; архив `CHANGELOG-2026-09.md` + `CHANGELOG-2026-10.md`. HANDOFF/SESSION сжаты; pre-trim в `session/archive/*-pre-trim.md`. ISSUES 🔴 без 🟢 → `ISSUES-resolved-through-2026-10.md`. `ctx_trim: 2026-11-02`. Код не тронут.

## 2026-11-02 — docs: SPEC TASK_118 — SMS ready → history CODE:BLACK (очередь, шаг 15)

- Факты = код; план: resolve expired/invalid; Location `#/profile?order=` + `sms_entry` pin в bootstrap; HTML ошибки без bind; S9 skip. Файлы 6 · Не ломать / Проверка · миграции нет. Код не менялся.

## 2026-11-02 — docs: intake TASK_118 — SMS «Заказ готов» → история CODE:BLACK (очередь, шаг 15)

- Текст уже в `customer_tasks/TASK-118-…md` с шага 0.3; Google Docs = локальный файл 1:1; шаг 15 → `in_progress`; CBR #118; зависимости done; Subtask 9 не повторять. Код не менялся. Next: `/spec`.

## 2026-11-02 — docs: TASK_117 CI green — очередь шаг 14 done

- Push `62f6e539..c44e2058` · CI [41449958217](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41449958217) + Semgrep/CodeQL green · шаг 14 → `done` · CBR #117. Не задеплоено (🚀 7). Next: `/start` → шаг 15 TASK_118.

## 2026-11-02 — docs: explore — не «на всякий», только если пути неясны

- Канон: дефолт без `explore`; звать 1 раз только после узкого поиска, если кандидатов много/пути неясны. Мелочь и пути из ТЗ — без. Правки: `coffeeos-agent-workflow` § explore, `/spec`, SBR, `SUBAGENTS`.

## 2026-11-02 — docs: /regress вне дефолтной цепочки

- После GREEN → `/review` (local зона = шаг 1 PHASE 3, обязательно). Отдельный `/regress` только: пауза без review, пачка патчей, хотфикс без PHASE 3, просьба владельца. Reuse в review если regress только что PASS. Правки: `regress.md`, sbr/unlazy/README, agent-workflow, SBR, skills, AGENTS, PUSH_SMS_QUEUE.

## 2026-11-02 — feat: TASK_117 REVIEW — SMS session transition confirm (очередь, шаг 14)

- Conflict → окно confirm до bind; Location без `reconnect_token`; confirm → clear cart + push/offer caches + `#/profile?order=`. RED `d358c4a2` → GREEN `ff924f2d`. Local «Проверка» Rails 48/0 + JS 12/0. Ревью диффа вручную (bugbot/security skip). crit-audit CLEAN. Entire `01M6E2SNX67JASNF4ZVNFRQCSA`. COMPONENT_MAP обновлён. Без миграции. Не задеплоено (🚀 7).

## 2026-11-02 — docs: SPEC TASK_117 — SMS session transition confirm (очередь, шаг 14)

- Факты = код; план: `SmsSessionTransition` + short link без тихого overwrite + confirm/decline API + FE-диалог/generation; после confirm — история с highlight; `reconnect_token` убрать из SMS Location. Файлы 6 · Не ломать / Проверка · миграции нет. Код не менялся.

## 2026-11-02 — docs: intake TASK_117 — безопасное подтверждение смены сессии по SMS-ссылке (очередь, шаг 14)

- ТЗ сохранено дословно в `customer_tasks/TASK-117-…md` + строка #117 в реестре задач заказчика; шаг 14 очереди → `in_progress`. Суть: SMS-ссылка `/o/:hash` не подменяет клиента сессии без согласия; при другом клиенте в точке заказа — подтверждение до смены; отказ без изменений; при подтверждении — очистка корзины с предупреждением, сброс отметки уведомлений и кэшей профиля/оффера, затем история с выделенным заказом; защита от гонок refresh/reconnect. Миграции нет. Код не менялся.

## 2026-11-02 — docs: TASK_119 шаг 13a / Q3→A — этап 2 не делаем, RLS в backlog

- Решение владельца **A**: условие этапа 2 не выполнено (RLS в prod не действует) → шаг 13a очереди `done` без кода; Q3 закрыт. Включение RLS — отдельный эпик позже: `PRACTICES` **V2-TASK-119-RLS-HARDEN** (B/C). Обновлены очередь, TASK-119, CBR #119, ISSUES 🟡. Не блокер 🚀 5 / 🚀 6. Следующий код — шаг 14 TASK_117.

## 2026-11-02 — docs: TASK_116 CI green — очередь шаг 13 done

- Push `2400053b..ce0baedf`, CI [41444177250](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41444177250) зелёный + Semgrep/CodeQL. Шаг 13 очереди Push + SMS закрыт; следующий по коду — шаг 13a / Q3, затем 🚀 6 (по апруву). Не задеплоено.

## 2026-11-02 — feat: TASK_116 REVIEW — история заказов CODE:BLACK (очередь, шаг 13)

- Ревью диффа вручную (bugbot/security не запускались — решение владельца): 0 находок. crit-audit CLEAN `b64a7657..75055edb`. COMPONENT_MAP: Profile, OrderReceipt, shopAccountOrders, OrdersController. Entire `01M6E2SNX67JASNF4ZVNFRQCSA` на GREEN. Next: push → CI green → шаг 13 `done` → 🚀 6 по апруву (после 13a/Q3).

## 2026-11-02 — docs: bugbot/security — батч + nudge, не блокер

- Канон: не автозапуск на каждый `/review`. Уведомление `⚠️ Субагенты: пора` после 2–3 задач / перед deploy; на оплате/hot-path — настаиваем. Запуск только по просьбе владельца; отсутствие субагентов не стопает push/CI/deploy. Правки: `coffeeos-agent-workflow`, SBR PHASE 3, `dev-gates`, `/review`, `SUBAGENTS`/`AGENTS`, `RULES_INDEX`.

## 2026-11-02 — docs: TASK_116 /regress PASS (очередь, шаг 13)

- Локальная регрессия по todo «Проверка»: Rails 8 файлов 66/0; JS 52/0; rubocop 0; `vite:build` OK. GREEN `75055edb`. Следующий шаг — `/review`. Fly MCP Point A — после 🚀 6.

## 2026-11-02 — feat: TASK_116 — история заказов по точкам CODE:BLACK (очередь, шаг 13)

- Вошедший клиент в точке сети CODE:BLACK видит в ЛК свои заказы и чеки по всем точкам сети (вкл. разные франчайзи и закрытые), с меткой точки; чек другой точки без смены текущей точки. RED `3869881a` → GREEN `75055edb`; Entire `01M6E2SNX67JASNF4ZVNFRQCSA`. Не запушено.

## 2026-11-02 — docs: SPEC TASK_116 — история заказов по точкам CODE:BLACK (очередь, шаг 13)

- Сверка ТЗ с кодом: факты совпали (сдвиги строк после TASK_121). План: сервис выборки по `customer_id` + сеть CODE:BLACK (только если текущая точка в сети), метка точки/`closed` в API, UI в Profile и OrderReceipt, highlight `?order=`; без `shop_city_lookup` и без миграции. todo обновлён (файлы, Не ломать, Проверка). Код не менялся.

## 2026-11-02 — docs: intake TASK_116 — история заказов по всем точкам CODE:BLACK (очередь, шаг 13)

- ТЗ сохранено дословно в `customer_tasks/TASK-116-…md` + строка #116 в реестре задач заказчика; шаг 13 очереди → `in_progress`. Суть: вошедший клиент видит в истории ЛК свои заказы и чеки по всем явно включённым точкам сети CODE:BLACK (включая разные франчайзи и закрытые точки), с меткой точки в строке и чеке; чек другой точки открывается без смены текущей точки и без изменения корзины; выделение заказа по `#/profile?order=<id>` до первого касания, не дольше 3 с. Выборка — `customer_id` сессии + список точек сети на сервере (без `shop_city_lookup`). «Повторить» не меняем (TASK_121). По этапу 1 TASK_119 RLS не действует → чтение кодом с фильтрами; шаг 13a/Q3 шаг 13 не блокирует. Миграции нет. Код не менялся.

## 2026-11-02 — docs: TASK_121 CI green — очередь шаг 12 done

- Push `48412465..3c555276`, CI [41439722267](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41439722267) зелёный + Semgrep/CodeQL. Первая попытка упала на `scan_ruby` (свежие advisories `addressable`/`rack`) — гемы обновлены до 2.9.2 / 3.2.8. Шаг 12 очереди Push + SMS закрыт; следующий — 🚀 5 (по апруву), затем шаг 13 TASK_116. Не задеплоено.

## 2026-11-02 — feat: TASK_121 REVIEW — проверка цен перед повтором из истории (очередь, шаг 12)

- Ревью диффа вручную без bugbot/security-субагентов: 0 находок C1–C5. crit-audit CLEAN `6f13e80c..b64a7657`. COMPONENT_MAP: `historyRepeatAdapter`, `OrdersController#repeat_preview`, новые `historyRepeatPriceCheck` / `HistoryRepeatNotice`. Entire `01M6E12XSECHGEDV4WMJVTHYFX`.

