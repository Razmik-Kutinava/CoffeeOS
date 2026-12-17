# ISSUES

> **Агент на старте:** только `## 🔴 Открыто`. Resolved → [`issues/archive/`](issues/archive/).

## 🔴 Открыто

| ID | Статус | Блокер |
|----|--------|--------|
| Карта: «Оплатить» silent-exit без POST (2026-12-17) | 🔴 | Point A live: шторка открыта, POST `/orders` нет · client early return/disabled без сообщения · тест `checkout_sheet_pay_silent_exit_test.mjs` · ждут апрув: UX + Sentry на каждый exit |
| Карта: живой тап после смены домена формы (2026-12-15) | 🟡 | на Fly `01M9ZJ1…` · migrate+secrets light · блокер выше (silent-exit) · алерт-mail: ActionMailer→localhost:25 |
| Промо-подпись «счёт сегодня 11 ₽» при итоге ≤ промо (2026-12-17) | 🟡 | UI `promoEligible` без сравнения с `cartTotalRub` · сервер скидку не даёт · отдельно от silent-exit |
| Установка service worker пишет старый снимок cookie-сессии (2026-10-28, v518) | 🟡 | SW `cache.addAll(["/shop", …])` → cookie со старым снимком; варианты omit credentials / не писать cookie в PwaController / принять · [MCP v518](milestones/veha_2/artifacts/mcp/fly_v518_2026-10-28/MCP_RESULT.md) |
| Витрина открывается для кухни (2026-10-28) | 🟡 | `with_shop_tenant!` без фильтра типа точки · отдельная задача |
| RLS в production не действует (TASK_119) | 🟡 | `BYPASSRLS` + RLS выкл на orders/payments · backlog [`PRACTICES` V2-TASK-119-RLS-HARDEN](milestones/veha_2/reference/PRACTICES.md) |
| CI: `ubuntu-24.04` вместо `ubuntu-latest` (2026-10-28) | 🟡 | Ruby → **3.4.13** (2026-12-10, CVE-2026-132825 RCE, brakeman 8.1.1); долг — вернуть `ubuntu-latest` |
| Telegram-алерты не уходят | 🟡 | нет `TELEGRAM_CHAT_ID` на Fly |
| Шапка витрины выше отступа контента (TASK_107) | 🟡 | фиксированный `pt-[4.5rem]` vs растущая шапка · [MEASURE](milestones/veha_2/artifacts/shop_header_profile_id/MEASURE.md) |
| `payment_error_matrix_test.mjs` / Node 22 `navigator.onLine` | 🟡 | фикс теста через `Object.defineProperty`; продукт OK в браузере |
| Устаревшая подсказка «+сумма» на checkout | 🟡 | текст после TASK_106 · мелочь |
| Плашка «Установить CoffeeOS» перекрывает заголовок (v516/v523) | 🟡 | iPhone Safari / product + каталог · отдельная задача |
| Карточка уведомлений / плашка: наблюдения v523 | 🟡 | воронка shown / две карточки / шаги без номеров · [MCP v523](milestones/veha_2/artifacts/mcp/fly_v523_2026-10-29/MCP_RESULT.md) |
| ТВ-колонки без фильтра смены | 🟡 | `BroadcastTvColumnsJob` без смены/времени |
| SBP webhook `RATE_LIMITED` | 🟡 | `NoMethodError` при velocity |
| Флак `shop_usercards_phase1_persist_test` | 🟡 | 1× seed 7965 · чинить отдельно |
| Checkout UX (Фаза 2) | 🟡 | апрув заказчика |
| #47 / #35 PWA статусы | 🟡 | апрув заказчика |
| #79 SBP return + autopay labels | 🟡 | timing WAITING |
| #80 Registration + Callcheck | 🟡 | live ждёт телефон |
| #81 Notifications/Wallet/Push | 🟡 | tips / Wallet без certs |
| EmailVerification tenant-wide | 🟡 | backlog |
| #82 Cascade SMS + sheet stuck | 🟡 | код на проде 2026-11-10 (`ccd04d32`); MCP smoke PASS · 👤 live SMS + карточка «Готово»+X после тестового заказа · [MCP](milestones/veha_2/artifacts/mcp/fly_sms_ready_2026-11-10/MCP_RESULT.md) |
| #71 email after pay remember | 🟡 | апрув заказчика |
| JS legacy fails (TASK_99 /regress baseline) | 🟡 | email_collection / cancel 422 / personal_cabinet [RED] / sticky_cancel / repeat_invalid_token |
| Шторка «Связь с поддержкой» под CartSheet | 🔴 | оба `z-index: 50` · ждём задачу заказчика · [MEASURE](milestones/veha_2/artifacts/active_orders_receipt_display_restore/customer_preview_2026-10-05/MEASURE.md) |
| Product images `/uploads` 404 | 🟡 | эфемерный диск Fly · S3/Tigris или volume |

Детали до 2026-08 → [`issues/archive/ISSUES-resolved-through-2026-08.md`](issues/archive/ISSUES-resolved-through-2026-08.md)  
🟢 снятые с 🔴 при ctx-trim 2026-11-02 → [`issues/archive/ISSUES-resolved-through-2026-10.md`](issues/archive/ISSUES-resolved-through-2026-10.md)

---

## Решено недавно

> Новые resolved — ≤10 строк; при >30 или конце месяца — `/ctx-trim`.

- **2026-11-02 ctx-trim:** 🟢 убраны из 🔴 (storage hotfix v522, PSCE Neon, TASK_120 cookie v518, OTP flake, UserCards/SBP3001/#86–92 и др.) → archive through-2026-10.
- **2026-10-06 — «Персонал» точки показывал УК-аккаунт** · Fix `38f20b60` · prod PASS.
- **2026-10-06 — вход без точки = 500** (RUBY-1Q) · Fix `ca8f5a2e` · prod PASS.
