# HANDOFF — Веха 2

## Шапка (агент читает только это + todo + ISSUES «🔴 Открыто»)

**Дата:** 2026-12-24 · **ctx_trim:** `2026-11-02` (⚠️ >7d)  
**Ветка:** `develop`  
**Очередь:** [`PUSH_SMS_QUEUE.md`](../milestones/veha_2/requirements/PUSH_SMS_QUEUE.md) — один шаг = новый чат  
**Следующий шаг:** TASK_123 SPEC (изоляция платёжных профилей) · 👤 deploy TASK_122 + #39 Патч 2 + RUBY-1X/1Y (апрув)  
**Субагенты-батч:** last=deploy-sentry-brevo 2026-12-20 · tasks_since=3  
**⚠️ Субагенты:** пора · оплата/статусы — настаиваем прогнать bugbot+security перед деплоем (не блокер)  
**crit-audit:** `CLEAN` · `2d472f4b` · CA-002/003 `fixed`  
**Правила (сокр.):** bugbot/security — батч+nudge · `/regress` не дефолт · `explore` не «на всякий» · после deploy — эконом-пачка (`dev-gates`)

| Сейчас | Дальше |
|--------|--------|
| **TASK_123 intake** (2026-12-24) · изоляция карт телефонных аккаунтов · [ТЗ](../milestones/veha_2/requirements/customer_tasks/TASK-123-Изоляция-платёжных-профилей-телефонных-аккаунтов.md) | SPEC → SBR |
| **TASK_122 REVIEW** (2026-12-24) · `ReadyPushJob` после COMMIT · GREEN `2d472f4b` · Entire `01MAM3BAQPRYXMHGTHW9DTW5R9` · CI green · [todo](todo.md) | 👤 deploy |
| **#39 Патч 2 REVIEW** (2026-12-24) · cascade job после COMMIT · GREEN `97467574` · CI green · [todo](todo.md) | 👤 deploy |
| **fix Sentry RUBY-1X/1Y** (2026-12-23) · GREEN `13e7cb34` · push вместе с Патчем 2 · CI green | 👤 deploy → Sentry resolve 1X/1Y |
| **🚀 browser Sentry + payment-alert Brevo** (2026-12-20) · image `01MA9S86…` · deploy [50629493605](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50629493605) · эконом PASS · [MCP](../milestones/veha_2/artifacts/shop_browser_sentry/mcp/fly_2026-12-20/MCP_RESULT.md) | 👤 live / inbox |
| **Sentry browser** · probe [RUBY-26](https://llc-manageengine.sentry.io/issues/RUBY-26) · meta DSN на Point A | опционально prod probe |
| **payment-alert Brevo** · на проде | 👤 «пришло» |
| **🚀 Новая карта bank-form + promo UI** (2026-12-18) · deploy [50307364799](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/50307364799) · image `01MA4P72MAGQAF6J7B8WXGPP9P` · эконом-пачка PASS · [MCP](../milestones/veha_2/artifacts/new_card_tbank_bank_form/mcp/fly_2026-12-18/MCP_RESULT.md) | 👤 live «Картой +» |
| **pay_attempt телеметрия** (2026-12-17) · стадии tap→gate/request/response/redirect · серверный Sentry · без миграции · push+deploy в этом шаге | 👤 Point A тап · смотреть `pay_attempt_stage` в Sentry |
| **Домен формы и API не режет оплату** (2026-12-16) · Fly image `01M9ZJ1RJ65XZFP7K2Y75X676G` · migrate + light canary | 👤 после фикса client — живой тап |
| **«Картой +»: подсказка формы банка** (2026-12-14) · push `7633d5e9` · CI [green](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49306032166) · deploy [GHA](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/49306825525) · image `01M9TEM3…` · бандл Point A с подсказкой | 👤 живой тап после allowlist |
| **Промо 11 ₽ — только подтверждённый телефон (Вариант А)** (2026-12-10) · коммит **без пуша** (решение владельца) · право = подтверждённый телефон + отметка «сохранить»; резерв `growth_promo_claims`; списание в `PaymentStatusUpdater` при succeeded; TASK_102 backfill/cover сняты; аудит УК `point_campaign_setting_changed` · bugbot 1 medium fixed · security PASS · задача «отмена/возвраты» в ветке не найдена — коммит на `develop` | 👤 push по просьбе · prod: SQL «до» → миграции → код → Point A (звонок/SMS → via, 11 ₽ без сохранения карты, второй заказ без промо, аудит УК) |
| **🚀 Новая карта через форму банка Т-Банка + автоотмена pending** (2026-12-10) · bugbot 3 medium fixed · security PASS · Ruby 3.4.13 + gems CVE · CI [green](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/48497726778) · deploy [GHA](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/48498351882) · [MCP](../milestones/veha_2/artifacts/mcp/fly_card_bank_form_2026-12-10/MCP_RESULT.md) | 👤 live карта · автоотмена dry-run |
| **#73 ОФД G5 probe** (2026-11-13) · код не трогали · Local PASS · prod fr=0 · [MCP v525](../milestones/veha_2/artifacts/fiscal_receipts_personal_cabinet/mcp/fly_v525_2026-11-13/MCP_RESULT.md) · [todo](todo.md) | 👤 live pay → RECEIPT |
| **🚀 SMS «Готов!» на прод** (2026-11-10) · push `ccd04d32` · CI green · deploy GHA [42831055166](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/42831055166) · image `01M72WM4…` · эконом-пачка PASS · [MCP](../milestones/veha_2/artifacts/mcp/fly_sms_ready_2026-11-10/MCP_RESULT.md) | 👤 live SMS + карточка |
| **Сверка #75/#76 промо 11₽** (2026-11-06) · запушено с SMS · [todo](todo.md) | — |
| **SMS «Готов!» сразу + карточка на ready** · GREEN `8f262444` · **на проде** · [todo](todo.md) | 👤 приёмка телефоном |
| **MCP SMS-ссылка (без телефона) PASS** (2026-11-02) · `/o/{hash}` happy + conflict decline + invalid · [MCP_SMS_LINK](../milestones/veha_2/artifacts/mcp/fly_v524_2026-11-02/MCP_SMS_LINK.md) · [todo](todo.md) | дальше по плану владельца (живая SMS — skip) |
| **ops: Point A `code_black_member=true`** (2026-11-02) · прод · [todo](todo.md) | — |
| **🚀 5+6+7 Fly v524 PASS** (2026-11-02) · [MCP_RESULT v524](../milestones/veha_2/artifacts/mcp/fly_v524_2026-11-02/MCP_RESULT.md) · [todo](todo.md) | — |
| **Очередь, шаг 16 закрыт — TASK_121 Subtask 8** (2026-11-02) · **CI green** [41456144439](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41456144439) на `38d277e2` · Entire `01M6E6SK26KVPBMSJWMAJXCFQ4` · без миграции · задеплоено v524 | — |
| **ops: эконом-приёмка** (2026-11-02) — дефолт в `coffeeos-dev-gates` § Эконом-режим | — |
| **Очередь 15 done — TASK_118** · CI [41453248573](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41453248573) · v524 | — |
| **Очередь 14 done — TASK_117** · CI [41449958217](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41449958217) · v524 | — |
| **Очередь 13 done — TASK_116** · CI [41444177250](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41444177250) · v524 | — |
| **Очередь 13a done — Q3→A** · RLS-harden → `PRACTICES` | — |
| **Очередь 12 done — TASK_121** · CI [41439722267](https://github.com/Razmik-Kutinava/CoffeeOS/actions/runs/41439722267) · v524 | — |
| **🚀 4 — Fly v523 PASS** (2026-10-29) · шаги 10–11 | 👤 G4 |
| **ctx-trim 2026-11-02** — архив Sep–Oct ops | `/start` |

**Fly:** image `deployment-01MA4P72MAGQAF6J7B8WXGPP9P` · https://codeblack.coffee · app `coffeeos`  
**Point A:** https://codeblack.coffee/shop?tenant_id=2fdee1ac-4674-41ee-b89e-87b45643f789&v=20261218-bankform  

**Архив session:** [`archive/README.md`](archive/README.md) · pre-trim: `handoff-2026-09-10-pre-trim.md`  
**Архив journal:** [`../journal/archive/README.md`](../journal/archive/README.md)

---
