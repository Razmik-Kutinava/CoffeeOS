# SESSION_STATE

## Шапка (агент читает только это + todo + ISSUES «🔴 Открыто»)

**Дата:** 2026-12-25 · **ctx_trim:** `2026-11-02` (⚠️ >7d — `/ctx-trim`)  
**Ветка:** `develop`  
**Субагенты-батч:** last=deploy-sentry-brevo 2026-12-20 · tasks_since=4  
**⚠️ Субагенты:** пора (4 задачи с батча) · оплата TASK_123 + статусы — настаиваем прогнать bugbot+security (не блокер; деплой уже на v538)

| Сейчас | Дальше |
|--------|--------|
| **TASK_124 SPEC** (2026-12-25) · снять `profile_required` только в history repeat · [todo](todo.md) · [ТЗ](../milestones/veha_2/requirements/customer_tasks/TASK-124-Повторная-покупка-без-обязательного-email-в-профиле.md) · код не менялся | RED после go |
| **🚀 v538** (2026-12-24) · TASK_123+122 + #39 Патч 2 + RUBY-1X/1Y · image `01MAM97C…` · Sentry 24h 0 новых · logs 5xx 0 · MCP PASS · [todo](todo.md) | 👤 live OTP / ready / банк |
| **TASK_123** на Fly · checkout сброс карт · `/user/cards` 401 без сессии | 👤 два телефона |
| **TASK_122** на Fly · `ReadyPushJob` после COMMIT | 👤 ready → push |
| **#39 Патч 2** на Fly · cascade после COMMIT | 👤 ready → SMS |
| **RUBY-1X/1Y** resolved · return 302 | 👤 живой SuccessURL |
| **🚀 browser Sentry + payment-alert** (2026-12-20) · image `01MA9S86…` · эконом PASS · [todo](todo.md) | 👤 live / inbox |
| **Sentry browser** · meta DSN Point A · [RUBY-26](https://llc-manageengine.sentry.io/issues/RUBY-26) | опционально prod probe |
| **payment-alert Brevo** · на проде | 👤 «пришло» |
| **🚀 Новая карта / bank-form** (2026-12-18) · image `01MA4P72…` · deploy [50307364799](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50307364799) · Sentry 0 новых/-2h · MCP smoke PASS | 👤 Live «Картой +» |
| **pay_attempt** (2026-12-17) · `POST /payments/pay_attempt` whitelist → Sentry+log · Checkout стадии · Local PASS · push+deploy | 👤 Point A тап · Sentry `checkout_pay_attempt` |
| **Домен формы и API не режет оплату** (2026-12-16) · Fly `01M9ZJ1RJ65XZFP7K2Y75X676G` · migrate OK · canary light PASS | 👤 после client-fix — живой тап |
| **«Картой +»: подсказка формы банка** (2026-12-14) · на проде `7633d5e9` · CI green · deploy `01M9TEM3…` · бандл Point A содержит подсказку и галочку · Sentry 24h 0 новых | 👤 живой тап после выката allowlist |
| **Промо 11 ₽ — только подтверждённый телефон (Вариант А)** (2026-12-10) · коммит без пуша · 3 миграции (`phone_verified_at/via` NOT VALID → VALIDATE отдельно, `growth_promo_claims`) + правка старой `20261005` (без backfill) · полный suite PASS · промо на точках выкл. · [ТЗ](../milestones/veha_2/requirements/customer_tasks/TASK-Промо-11-только-по-подтверждённому-телефону.md) | 👤 SQL prod «до» → push → CI → миграции → код (апрув) → Point A ручная проверка |
| **🚀 Новая карта через форму банка Т-Банка + автоотмена pending** (2026-12-10) · на проде `dbeed11b` · CI green · deploy `01M9FEMG…` · Point A smoke/бандл/Sentry PASS · Ruby 3.4.13 + gems CVE · [MCP](../milestones/veha_2/artifacts/mcp/fly_card_bank_form_2026-12-10/MCP_RESULT.md) · [todo](todo.md) | 👤 live карта (save_card вкл/выкл, FailURL) · Fly secret `SHOP_PENDING_PAYMENT_EXPIRE=1` (dry-run) → логи → DRY_RUN=0 |
| **#73 ОФД G5 probe** (2026-11-13) · Local G1–G4 PASS · prod `FiscalReceipt=0` · endpoint OK · UI chunk OK · [MCP](../milestones/veha_2/artifacts/fiscal_receipts_personal_cabinet/mcp/fly_v525_2026-11-13/MCP_RESULT.md) · [todo](todo.md) | 👤 1 live pay Point A → RECEIPT → чек в ЛК |
| **🚀 SMS «Готов!» на прод** (2026-11-10) · `ccd04d32` · CI/deploy PASS · live SMS 👤 | 👤 заказ → Готово → SMS + X |
| **Сверка #75/#76** · запушено с SMS · [todo](todo.md) | — |
| **SMS ready UX** · на проде · [todo](todo.md) | 👤 приёмка |
| **MCP SMS-ссылка PASS** (2026-11-02) · без телефона · happy/conflict/invalid · [MCP_SMS_LINK](../milestones/veha_2/artifacts/mcp/fly_v524_2026-11-02/MCP_SMS_LINK.md) · [todo](todo.md) | дальше по плану владельца |
| **ops: Point A `code_black_member=true`** (2026-11-02) · прод · [todo](todo.md) | — |
| **🚀 5+6+7 Fly v524 PASS** (2026-11-02) · очередь 🚀 5/6/7 → `done` · [MCP_RESULT](../milestones/veha_2/artifacts/mcp/fly_v524_2026-11-02/MCP_RESULT.md) · [todo](todo.md) | — |
| **Очередь 16 done** · CI [41456144439](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41456144439) · Entire `01M6E6SK26KVPBMSJWMAJXCFQ4` · v524 | — |
| **ops: эконом-приёмка** (2026-11-02) · `dev-gates` § Эконом-режим | — |
| **Очередь 15/14/13/12 done** · задеплоено v524 | — |
| **🚀 4 Fly v523** (2026-10-29) PASS | 👤 G4 |
| **ctx-trim 2026-11-02** · архив Sep–Oct ops | `/start` |

**Архив:** [`archive/session_state-2026-09-10-pre-trim.md`](archive/session_state-2026-09-10-pre-trim.md)

---
