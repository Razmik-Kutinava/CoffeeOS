/**
 * Подсказка формы банка и выбранное состояние «Картой +».
 * node --test test/javascript/payment_method_new_card_bank_hint_test.mjs
 */
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { describe, it } from "node:test"
import { fileURLToPath } from "node:url"
import { dirname, join } from "node:path"

const root = join(dirname(fileURLToPath(import.meta.url)), "../..")
const sheet = readFileSync(join(root, "app/frontend/components/PaymentMethodsSheet.svelte"), "utf8")
const HINT = "Откроется защищённая форма банка после «Оплатить»."

function derivedExpr(name) {
  const m = sheet.match(new RegExp(`const ${name} = \\$derived\\(([^)]+)\\)`))
  assert.ok(m, `нет $derived ${name}`)
  return m[1].trim()
}

const rowSelected = new Function("selectionMode", `return (${derivedExpr("newCardRowSelected")})`)
const showHint = new Function(
  "newCardRowSelected",
  "newCardBankForm",
  `return (${derivedExpr("showNewCardBankHint")})`
)

function slice(from, to) {
  const start = sheet.indexOf(from)
  const end = sheet.indexOf(to, start + from.length)
  assert.ok(start >= 0 && end > start, `срез ${from} … ${to}`)
  return sheet.slice(start, end)
}

describe("Картой + : выбор и подсказка банка", () => {
  it("флаг включён и режим new_card — подсказка есть, строка выбрана", () => {
    assert.equal(rowSelected("new_card"), true)
    assert.equal(showHint(true, true), true)
  })

  it("флаг выключен и режим new_card — подсказки нет, строка всё ещё выбрана", () => {
    assert.equal(rowSelected("new_card"), true)
    assert.equal(showHint(true, false), false)
    assert.equal(showHint(true, 0), false)
    assert.equal(showHint(true, ""), false)
  })

  it("другой способ оплаты — ни выбора «Картой +», ни подсказки", () => {
    for (const mode of ["saved_card", "sbp", "sbp_account"]) {
      assert.equal(rowSelected(mode), false, mode)
      assert.equal(showHint(false, true), false)
    }
  })

  it("шаблон: подсказка только внутри showNewCardBankHint, форма карты снаружи", () => {
    const block = slice(
      '{#if selectionMode === "new_card" && newCardState}',
      "{#if promoEligible}"
    )
    const hintIf = block.indexOf("{#if showNewCardBankHint}")
    const hintText = block.indexOf(HINT)
    const hintEnd = block.indexOf("{/if}", hintText)
    const form = block.indexOf("<NewCardForm bind:state={newCardState} bankForm={newCardBankForm} />")
    assert.ok(hintIf >= 0 && hintText > hintIf && hintEnd > hintText)
    assert.ok(form > hintEnd, "NewCardForm не должен быть внутри ветки подсказки")
    assert.equal(sheet.split(HINT).length, 2)
    assert.match(block, /data-testid="new-card-bank-hint"/)
    assert.match(block, /bind:this=\{newCardBlock\}/)
  })

  it("шаблон: галочка и рамка только от newCardRowSelected, не от флага", () => {
    const button = slice('class="pm-row pm-row--accent"', "</button>")
    assert.match(button, /class:pm-row--selected=\{newCardRowSelected\}/)
    assert.match(button, /aria-checked=\{newCardRowSelected\}/)
    assert.match(button, /data-selected=\{newCardRowSelected \? "true" : "false"\}/)
    assert.match(button, /\{#if newCardRowSelected\}/)
    assert.match(button, /data-testid="payment-method-new-card-selected"/)
    assert.doesNotMatch(button, /newCardBankForm/)
    assert.match(sheet, /\.pm-row--accent\.pm-row--selected\s*\{[^}]*box-shadow:\s*inset 0 0 0 2px #ff8c42/s)
  })

  it("прокрутка только тела шторки при появлении подсказки, без scrollIntoView и без закрытия", () => {
    const effect = slice("$effect(() => {", "})")
    assert.match(effect, /!showNewCardBankHint/)
    assert.match(effect, /body\.scrollTop \+= elRect\.top - bodyRect\.top/)
    assert.doesNotMatch(effect, /newCardState/)
    assert.doesNotMatch(effect, /scrollIntoView/)
    assert.match(sheet, /class="pm-sheet__body" bind:this=\{sheetBody\}/)
    const click = slice('data-testid="payment-method-new-card"', "aria-label={labelAddCard()}")
    assert.match(click, /onclick=\{\(\) => onSelectNewCard\?\.\(\)\}/)
    assert.doesNotMatch(click, /onClose/)
  })
})
