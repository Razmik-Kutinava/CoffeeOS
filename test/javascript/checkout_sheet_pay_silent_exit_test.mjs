/**
 * Расследование prod 2026-12-17: «Оплатить» (new_card + bank form) → тишина, POST /orders нет.
 * Фиксирует текущие silent-exit до fetch и матрицу, когда сеть не уходит.
 *
 * node --test test/javascript/checkout_sheet_pay_silent_exit_test.mjs
 */
import assert from "node:assert/strict"
import { describe, it } from "node:test"
import { readFileSync } from "node:fs"
import { fileURLToPath } from "node:url"
import { dirname, join } from "node:path"

import {
  PAY_FSM,
  isPayFsmClickable,
  shouldLockPaymentMethods
} from "../../app/frontend/lib/shopPayFsm.js"
import {
  CODEBLACK_PENDING_KEY,
  savePendingOrder,
  loadPendingOrder,
  clearPendingOrder
} from "../../app/frontend/lib/codeblackPendingOrder.js"
import { isPayEnabled as isNewCardPayEnabled } from "../../app/frontend/lib/shopNewCardForm.js"

const root = join(dirname(fileURLToPath(import.meta.url)), "../..")
const read = (p) => readFileSync(join(root, p), "utf8")

/** Зеркало гейтов Checkout.svelte до первого await/fetch (без Svelte runtime). */
function sheetCanPay({
  identityReady,
  submitting,
  shopOpen,
  selectionMode,
  selectedCardId,
  newCardBankForm,
  newCardState
}) {
  const canPay = identityReady && !submitting && shopOpen
  if (!canPay) return false
  if (selectionMode === "sbp" || selectionMode === "sbp_account") return true
  if (selectionMode === "saved_card") return !!selectedCardId
  if (selectionMode === "new_card") {
    return newCardBankForm ? true : isNewCardPayEnabled(newCardState)
  }
  return false
}

function payButtonDisabled({ canPay, loading, fsmState }) {
  const locked = shouldLockPaymentMethods(fsmState)
  const payDisabled = !canPay || loading || locked
  // PaymentMethodsSheet.svelte: disabled={payDisabled && fsmState === DEFAULT}
  return payDisabled && fsmState === PAY_FSM.DEFAULT
}

/**
 * Симуляция: уйдёт ли fetch /orders при клике.
 * Возвращает { network, guestSees, reason }.
 */
function simulatePayClick(state) {
  const canPay = sheetCanPay(state)
  const disabled = payButtonDisabled({
    canPay,
    loading: !!state.cardsLoading,
    fsmState: state.payFsmState
  })

  if (disabled) {
    return {
      network: false,
      guestSees: "кнопка disabled, без сообщения и без лоадера",
      reason: "CheckoutPayButton/PaymentMethodsSheet: disabled click swallowed"
    }
  }

  // CheckoutPayButton handleClick: if (disabled) return — уже выше
  if (!canPay) {
    // кнопка могла быть enabled при error-FSM + !canPay
    return {
      network: false,
      guestSees: "тишина (onSheetPay early return)",
      reason: "Checkout.svelte onSheetPay: if (!sheetCanPay) return"
    }
  }
  if (!isPayFsmClickable(state.payFsmState)) {
    return {
      network: false,
      guestSees: "тишина или busy UI",
      reason: "Checkout.svelte onSheetPay: if (!isPayFsmClickable) return"
    }
  }

  if (state.selectionMode === "new_card" && state.newCardBankForm) {
    return {
      network: true,
      guestSees: "лоадер CONNECTING → POST /orders",
      reason: "bank form path reached apiWithPayTimeout(/orders)"
    }
  }

  return {
    network: true,
    guestSees: "другой pay path (не bank form)",
    reason: "non-bank-form branch"
  }
}

describe("silent exits до POST /orders (source contract)", () => {
  it("onSheetPay: два ранних return без сообщения", () => {
    const src = read("app/frontend/routes/Checkout.svelte")
    const idx = src.indexOf("async function onSheetPay()")
    assert.ok(idx > 0)
    const body = src.slice(idx, idx + 400)
    assert.match(body, /if\s*\(\s*!sheetCanPay\s*\)\s*return/)
    assert.match(body, /if\s*\(\s*!isPayFsmClickable\(payFsmState\)\s*\)\s*return/)
    const beforeSubmit = body.slice(0, body.indexOf("submitting = true"))
    assert.doesNotMatch(beforeSubmit, /showPayError\(/)
    assert.doesNotMatch(beforeSubmit, /err\s*=\s*"/)
  })

  it("PaymentMethodsSheet: disabled только в DEFAULT — error FSM кликабелен даже при !canPay", () => {
    const src = read("app/frontend/components/PaymentMethodsSheet.svelte")
    assert.match(src, /disabled=\{payDisabled && fsmState === PAY_FSM\.DEFAULT\}/)
  })

  it("CheckoutPayButton: disabled → return без feedback", () => {
    const src = read("app/frontend/components/CheckoutPayButton.svelte")
    assert.match(src, /function handleClick\(\)\s*\{[\s\S]*?if\s*\(disabled\)\s*return/)
  })

  it("new_card + bankForm: sheetCanPay не требует PAN", () => {
    const src = read("app/frontend/routes/Checkout.svelte")
    const start = src.indexOf("const sheetCanPay = $derived(")
    const slice = src.slice(start, start + 350)
    assert.match(slice, /newCardBankForm\s*\n\s*\?\s*true/)
    assert.match(slice, /isNewCardPayEnabled\(newCardState\)/)
  })

  it("до fetch bank form нет проверки cartTotal / promo / MIN_CHARGE", () => {
    const src = read("app/frontend/routes/Checkout.svelte")
    const start = src.indexOf("if (selectionMode === \"new_card\" && newCardBankForm)")
    const end = src.indexOf("beginCardBankRedirect", start)
    const slice = src.slice(start, end)
    assert.doesNotMatch(slice, /cartTotal|promoAmount|MIN_CHARGE|final_amount|growth_promo/)
    assert.match(slice, /apiWithPayTimeout\(api,\s*"\/orders"/)
  })

  it("pending order / recover не стоят в onSheetPay до fetch", () => {
    const src = read("app/frontend/routes/Checkout.svelte")
    const start = src.indexOf("async function onSheetPay()")
    const end = src.indexOf("beginCardBankRedirect", start)
    const slice = src.slice(start, end)
    assert.doesNotMatch(slice, /recoverPending|loadPendingOrder|lastGuestOrderId|codeblack/)
  })
})

describe("матрица: clean guest new_card + bankForm", () => {
  const base = {
    identityReady: true,
    submitting: false,
    shopOpen: true,
    selectionMode: "new_card",
    selectedCardId: null,
    newCardBankForm: true,
    newCardState: { pan_masked: "", exp_date: "", cvv: "", save_card: true },
    cardsLoading: false,
    payFsmState: PAY_FSM.DEFAULT
  }

  it("clean happy: сеть должна уйти", () => {
    const out = simulatePayClick(base)
    assert.equal(out.network, true, out.reason)
  })

  it("корзина 10 ₽ при promo 11 не меняет gate (нет суммы в гейтах)", () => {
    const out = simulatePayClick({ ...base, cartTotalRub: 10, promoAmountRub: 11 })
    assert.equal(out.network, true)
  })

  it("!identityReady → disabled + тишина (ноль запросов)", () => {
    const out = simulatePayClick({ ...base, identityReady: false })
    assert.equal(out.network, false)
    assert.match(out.guestSees, /disabled|тишина/)
  })

  it("submitting true → disabled + тишина", () => {
    const out = simulatePayClick({ ...base, submitting: true })
    assert.equal(out.network, false)
    assert.equal(payButtonDisabled({ canPay: false, loading: false, fsmState: PAY_FSM.DEFAULT }), true)
  })

  it("cardsLoading → disabled без лоадера FSM", () => {
    const out = simulatePayClick({ ...base, cardsLoading: true })
    assert.equal(out.network, false)
    assert.match(out.guestSees, /disabled/)
  })

  it("CONNECTING: кнопка busy (не «тишина DEFAULT»)", () => {
    assert.equal(isPayFsmClickable(PAY_FSM.CONNECTING), false)
    assert.equal(
      payButtonDisabled({ canPay: true, loading: false, fsmState: PAY_FSM.CONNECTING }),
      false
    )
  })

  it("error FSM + !canPay: кнопка НЕ disabled → silent return в onSheetPay", () => {
    assert.equal(
      payButtonDisabled({ canPay: false, loading: false, fsmState: PAY_FSM.NET_ERROR }),
      false
    )
    const out = simulatePayClick({
      ...base,
      identityReady: false,
      payFsmState: PAY_FSM.NET_ERROR
    })
    assert.equal(out.network, false)
    assert.match(out.reason, /sheetCanPay/)
  })
})

describe("residual pending localStorage не блокирует gate", () => {
  it("fresh pending в storage не участвует в sheetCanPay / simulatePayClick", () => {
    const storage = new Map()
    const mem = {
      getItem: (k) => (storage.has(k) ? storage.get(k) : null),
      setItem: (k, v) => storage.set(k, String(v)),
      removeItem: (k) => storage.delete(k)
    }
    clearPendingOrder({ storage: mem })
    savePendingOrder("order-residual-1", { storage: mem, now: Date.now() })
    const pending = loadPendingOrder({ storage: mem, now: Date.now() })
    assert.equal(pending?.orderId, "order-residual-1")
    assert.equal(storage.has(CODEBLACK_PENDING_KEY), true)

    const out = simulatePayClick({
      identityReady: true,
      submitting: false,
      shopOpen: true,
      selectionMode: "new_card",
      selectedCardId: null,
      newCardBankForm: true,
      newCardState: { save_card: true },
      cardsLoading: false,
      payFsmState: PAY_FSM.DEFAULT,
      residualPending: pending
    })
    assert.equal(out.network, true, "pending не должен глушить POST на checkout")
  })
})
