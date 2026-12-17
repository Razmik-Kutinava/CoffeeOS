/**
 * Pay gate: silent-exit устранён — сообщение / открытие verify; once/session → POST.
 *
 * node --test test/javascript/checkout_sheet_pay_silent_exit_test.mjs
 */
import assert from "node:assert/strict"
import { describe, it } from "node:test"
import { readFileSync } from "node:fs"
import { fileURLToPath } from "node:url"
import { dirname, join } from "node:path"

import { PAY_FSM, isPayFsmClickable } from "../../app/frontend/lib/shopPayFsm.js"
import {
  PAY_GATE_REASON,
  resolvePayGateReason,
  payGateMessage,
  reportPayGateOnce,
  shouldApplyProfileResponse,
  clearPayGateSentryFlagsForTests
} from "../../app/frontend/lib/shopPayGate.js"

const root = join(dirname(fileURLToPath(import.meta.url)), "../..")
const read = (p) => readFileSync(join(root, p), "utf8")

function memStorage(map = new Map()) {
  return {
    getItem: (k) => (map.has(k) ? map.get(k) : null),
    setItem: (k, v) => map.set(k, String(v)),
    removeItem: (k) => map.delete(k),
    _map: map
  }
}

describe("shopPayGate resolve + messages", () => {
  const base = {
    identityReady: true,
    shopOpen: true,
    submitting: false,
    cardsLoading: false,
    payFsmState: PAY_FSM.DEFAULT,
    selectionMode: "new_card",
    selectedCardId: null,
    newCardBankForm: true,
    newCardState: { pan_masked: "", exp_date: "", cvv: "", save_card: true }
  }

  it("verified guest + bank form → null (POST может уйти)", () => {
    assert.equal(resolvePayGateReason(base), null)
  })

  it("гость без подтверждения → not_identity_ready + текст", () => {
    assert.equal(
      resolvePayGateReason({ ...base, identityReady: false }),
      PAY_GATE_REASON.NOT_IDENTITY_READY
    )
    assert.equal(payGateMessage(PAY_GATE_REASON.NOT_IDENTITY_READY), "Подтвердите телефон")
  })

  it("корзина 10 ₽ / promo 11 не в гейтах", () => {
    assert.equal(resolvePayGateReason({ ...base, cartTotalRub: 10, promoAmountRub: 11 }), null)
  })

  it("FSM busy / loading / closed", () => {
    assert.equal(
      resolvePayGateReason({ ...base, payFsmState: PAY_FSM.CONNECTING }),
      PAY_GATE_REASON.FSM_BUSY
    )
    assert.equal(
      resolvePayGateReason({ ...base, cardsLoading: true }),
      PAY_GATE_REASON.CARDS_LOADING
    )
    assert.equal(
      resolvePayGateReason({ ...base, shopOpen: false }),
      PAY_GATE_REASON.SHOP_CLOSED
    )
  })
})

describe("profile race: ignore pre-verify responses", () => {
  it("ответ до verify игнорируется; после — применяется", () => {
    const verifiedAt = 1_000
    assert.equal(shouldApplyProfileResponse(500, verifiedAt), false)
    assert.equal(shouldApplyProfileResponse(1_000, verifiedAt), true)
    assert.equal(shouldApplyProfileResponse(1_500, verifiedAt), true)
    assert.equal(shouldApplyProfileResponse(500, 0), true)
  })

  it("Checkout штампует identityVerifiedAtMs и фильтрует profile", () => {
    const src = read("app/frontend/routes/Checkout.svelte")
    assert.match(src, /identityVerifiedAtMs/)
    assert.match(src, /shouldApplyProfileResponse\(profileRequestedAt,\s*identityVerifiedAtMs\)/)
    assert.match(src, /identityVerifiedAtMs\s*=\s*Date\.now\(\)/)
    assert.doesNotMatch(src, /никогда не понижать|never downgrade/i)
  })
})

describe("telemetry once per reason per session (POST)", () => {
  it("второе событие той же причины не шлётся", () => {
    const storage = memStorage()
    clearPayGateSentryFlagsForTests(storage)
    const calls = []
    const send = (payload) => {
      calls.push(payload)
      return Promise.resolve()
    }
    assert.equal(
      reportPayGateOnce(PAY_GATE_REASON.NOT_IDENTITY_READY, { storage, send }),
      true
    )
    assert.equal(
      reportPayGateOnce(PAY_GATE_REASON.NOT_IDENTITY_READY, { storage, send }),
      false
    )
    assert.equal(calls.length, 1)
    assert.equal(calls[0].stage, "gate_blocked")
    assert.equal(calls[0].reason, "not_identity_ready")
  })

  it("разные причины — по одному разу", () => {
    const storage = memStorage()
    clearPayGateSentryFlagsForTests(storage)
    const calls = []
    const send = (payload) => {
      calls.push(payload)
      return Promise.resolve()
    }
    assert.equal(reportPayGateOnce(PAY_GATE_REASON.NOT_IDENTITY_READY, { storage, send }), true)
    assert.equal(reportPayGateOnce(PAY_GATE_REASON.SHOP_CLOSED, { storage, send }), true)
    assert.equal(calls.length, 2)
  })

  it("без sessionStorage — once в памяти", () => {
    clearPayGateSentryFlagsForTests(null)
    const calls = []
    const send = (payload) => {
      calls.push(payload)
      return Promise.resolve()
    }
    assert.equal(
      reportPayGateOnce(PAY_GATE_REASON.CARDS_LOADING, { storage: null, send }),
      true
    )
    assert.equal(
      reportPayGateOnce(PAY_GATE_REASON.CARDS_LOADING, { storage: null, send }),
      false
    )
    assert.equal(calls.length, 1)
  })

  it("send вернул null — не глушит причину навсегда", () => {
    const storage = memStorage()
    clearPayGateSentryFlagsForTests(storage)
    assert.equal(
      reportPayGateOnce(PAY_GATE_REASON.NO_SELECTION, { storage, send: () => null }),
      false
    )
    const calls = []
    const send = (payload) => {
      calls.push(payload)
      return Promise.resolve()
    }
    assert.equal(
      reportPayGateOnce(PAY_GATE_REASON.NO_SELECTION, { storage, send }),
      true
    )
    assert.equal(calls.length, 1)
    assert.equal(calls[0].reason, "no_selection")
  })

  it("gate_blocked once — без PII и без client Sentry", () => {
    const storage = memStorage()
    clearPayGateSentryFlagsForTests(storage)
    const calls = []
    const send = (payload) => {
      calls.push(payload)
      return Promise.resolve()
    }
    reportPayGateOnce(PAY_GATE_REASON.FSM_BUSY, { storage, send })
    assert.deepEqual(Object.keys(calls[0]).sort(), ["reason", "stage"])
    const src = read("app/frontend/lib/shopPayGate.js")
    assert.match(src, /reportPayAttempt|shopPayAttempt/)
    assert.doesNotMatch(src, /window\.Sentry|captureMessage/)
  })
})

describe("Checkout / PayButton wiring (source)", () => {
  it("onSheetPay зовёт resolvePayGateReason и openIdentityStep", () => {
    const src = read("app/frontend/routes/Checkout.svelte")
    const idx = src.indexOf("async function onSheetPay()")
    const body = src.slice(idx, idx + 1600)
    assert.match(body, /resolvePayGateReason/)
    assert.match(body, /applyPayGate/)
    assert.match(body, /PAY_ATTEMPT_STAGES\.TAP|reportPayAttempt/)
    assert.match(body, /REQUEST_SENT/)
    assert.doesNotMatch(body, /if\s*\(\s*!sheetCanPay\s*\)\s*return/)
    assert.match(src, /function openIdentityStep/)
    assert.match(src, /editContact\s*=\s*true/)
  })

  it("PaymentMethodsSheet: disabled={payDisabled} во всех FSM", () => {
    const src = read("app/frontend/components/PaymentMethodsSheet.svelte")
    assert.match(src, /disabled=\{payDisabled\}/)
    assert.doesNotMatch(src, /payDisabled && fsmState === PAY_FSM\.DEFAULT/)
  })

  it("CheckoutPayButton: soft-disabled клик → onPay (не silent return)", () => {
    const src = read("app/frontend/components/CheckoutPayButton.svelte")
    assert.match(src, /hardDisabled/)
    assert.match(src, /disabled && fsmState === PAY_FSM\.DEFAULT/)
    assert.match(src, /onPay\(\)/)
    assert.doesNotMatch(src, /if\s*\(disabled\)\s*return/)
  })
})

describe("матрица сценариев приёмки", () => {
  function simulatePayTap({ identityReady }) {
    let editContact = false
    let paymentSheetOpen = true
    let err = null
    let postOrders = false

    const reason = resolvePayGateReason({
      identityReady,
      shopOpen: true,
      submitting: false,
      cardsLoading: false,
      payFsmState: PAY_FSM.DEFAULT,
      selectionMode: "new_card",
      newCardBankForm: true
    })

    if (reason === PAY_GATE_REASON.NOT_IDENTITY_READY) {
      err = payGateMessage(reason)
      editContact = true
      paymentSheetOpen = false
      return { postOrders, editContact, paymentSheetOpen, err, reason }
    }
    if (reason) {
      return {
        postOrders,
        editContact,
        paymentSheetOpen,
        err,
        sheetInlineError: payGateMessage(reason),
        reason
      }
    }
    postOrders = true
    return { postOrders, editContact, paymentSheetOpen, err, reason: null }
  }

  it("гость без подтверждения: тап открывает подтверждение, POST нет", () => {
    const out = simulatePayTap({ identityReady: false })
    assert.equal(out.postOrders, false)
    assert.equal(out.editContact, true)
    assert.equal(out.paymentSheetOpen, false)
    assert.equal(out.err, "Подтвердите телефон")
  })

  it("гость подтверждён: POST уходит", () => {
    const out = simulatePayTap({ identityReady: true })
    assert.equal(out.postOrders, true)
    assert.equal(out.reason, null)
  })

  it("поздний stale profile после открытия шторки не убивает кнопку навсегда", () => {
    // verify at 100; profile requested at 50 → ignore → остаётся verified → POST
    let identityVerifiedAtMs = 100
    let phoneVerified = true
    const staleRequestedAt = 50
    if (shouldApplyProfileResponse(staleRequestedAt, identityVerifiedAtMs)) {
      phoneVerified = false
    }
    assert.equal(phoneVerified, true)
    const reason = resolvePayGateReason({
      identityReady: phoneVerified,
      shopOpen: true,
      submitting: false,
      cardsLoading: false,
      payFsmState: PAY_FSM.DEFAULT,
      selectionMode: "new_card",
      newCardBankForm: true
    })
    assert.equal(reason, null)
    assert.equal(isPayFsmClickable(PAY_FSM.DEFAULT), true)
  })

  it("ответ profile ПОСЛЕ verify может снять verify (источник правды)", () => {
    const verifiedAt = 100
    const requestedAt = 200
    assert.equal(shouldApplyProfileResponse(requestedAt, verifiedAt), true)
    // сервер сказал false → гость снова на подтверждение, не silent
    const reason = resolvePayGateReason({
      identityReady: false,
      shopOpen: true,
      submitting: false,
      cardsLoading: false,
      payFsmState: PAY_FSM.DEFAULT,
      selectionMode: "new_card",
      newCardBankForm: true
    })
    assert.equal(reason, PAY_GATE_REASON.NOT_IDENTITY_READY)
  })
})
