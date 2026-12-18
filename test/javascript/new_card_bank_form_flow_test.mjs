/**
 * Сквозной сценарий «Картой +» / bank-form: без PAN·CVV → POST → /pay.
 * node --test test/javascript/new_card_bank_form_flow_test.mjs
 */
import assert from "node:assert/strict"
import { describe, it } from "node:test"
import { readFileSync } from "node:fs"
import { fileURLToPath } from "node:url"
import { dirname, join } from "node:path"

import { PAY_FSM } from "../../app/frontend/lib/shopPayFsm.js"
import { resolvePayGateReason } from "../../app/frontend/lib/shopPayGate.js"
import { beginCardBankRedirect } from "../../app/frontend/lib/shopCardBankPay.js"

const root = join(dirname(fileURLToPath(import.meta.url)), "../..")
const read = (p) => readFileSync(join(root, p), "utf8")

describe("new_card bank-form: pay without PAN/CVV", () => {
  it("pay gate allows new_card + bank form with empty card fields", () => {
    assert.equal(
      resolvePayGateReason({
        identityReady: true,
        shopOpen: true,
        submitting: false,
        cardsLoading: false,
        payFsmState: PAY_FSM.DEFAULT,
        selectionMode: "new_card",
        newCardBankForm: true,
        newCardState: { pan_masked: "", exp_date: "", cvv: "", save_card: true }
      }),
      null
    )
  })

  it("Checkout sheetCanPay is true for bank-form without isNewCardPayEnabled", () => {
    const src = read("app/frontend/routes/Checkout.svelte")
    const block = src.slice(src.indexOf("const sheetCanPay"), src.indexOf("const sheetCanPay") + 450)
    assert.match(block, /newCardBankForm\s*\n\s*\?\s*true/)
    assert.match(block, /isNewCardPayEnabled/)
  })

  it("Checkout new_card bank-form redirects via beginCardBankRedirect to /pay", () => {
    const src = read("app/frontend/routes/Checkout.svelte")
    assert.match(src, /beginCardBankRedirect/)
    assert.match(src, /selectionMode === "new_card" && newCardBankForm/)
    const redirects = []
    beginCardBankRedirect({
      orderId: "ord-nc-1",
      paymentUrl: "https://pay.tbank.ru/secret",
      redirect: (url) => redirects.push(url),
      savePending: () => {},
      location: { search: "?tenant_id=point-a" }
    })
    assert.equal(redirects.length, 1)
    assert.match(redirects[0], /^\/pay\/ord-nc-1\?/)
    assert.doesNotMatch(redirects[0], /secret/)
  })

  it("NewCardForm bankForm mode has no PAN/CVV fields requirement in template", () => {
    const src = read("app/frontend/components/NewCardForm.svelte")
    assert.match(src, /bankForm/)
    // В bank-form ветке нет input для pan/cvv
    const bankBranch = src.includes("{#if bankForm}")
      ? src.slice(src.indexOf("{#if bankForm}"), src.indexOf("{:else}"))
      : src
    assert.doesNotMatch(bankBranch, /data-testid="new-card-pan"|name="cvv"|data-testid="new-card-cvv"/)
  })
})
