# todo — #73 ОФД чек в ЛК (G5 live)

| Поле | Значение |
|------|----------|
| **Статус** | Local G1–G4 PASS · prod probe PARTIAL · **ждёт 1 live pay** |
| **Основание** | владелец: fiscal notify / «Чеки Т-Бизнеса» подключено · Terminal `25424506` CODE BLACK |

## Файлы

- код #73 уже на проде (не меняли)
- артефакт: `docs/operations/milestones/veha_2/artifacts/fiscal_receipts_personal_cabinet/mcp/fly_v525_2026-11-13/`
- GATES: `…/fiscal_receipts_personal_cabinet/GATES.md` G5

## Не ломать

- payment webhook / Init Receipt (#72) / status-sheet `receiptView` / OrderReceipt poll контракт

## Проверка

- [x] Local G1–G4 Rails 41/0
- [x] JS OrderReceipt + fiscal poll 8/0
- [x] Prod `/callbacks/tbank` → 401 invalid token
- [x] Prod `FiscalReceipt` count = 0
- [x] Prod OrderReceipt chunk содержит fiscal section
- [ ] 👤 один оплаченный заказ Point A после ON → RECEIPT → чек в ЛК

## SBR

- не применимо (probe / ops-приёмка G5; код не трогали)
