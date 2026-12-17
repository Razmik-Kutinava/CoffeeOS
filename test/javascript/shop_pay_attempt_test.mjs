/**
 * node --test test/javascript/shop_pay_attempt_test.mjs
 */
import assert from "node:assert/strict"
import { describe, it } from "node:test"
import {
  PAY_ATTEMPT_STAGES,
  detectCheckoutBundle,
  classifyUa,
  reportPayAttempt
} from "../../app/frontend/lib/shopPayAttempt.js"
import {
  PAY_GATE_REASON,
  reportPayGateOnce,
  clearPayGateSentryFlagsForTests
} from "../../app/frontend/lib/shopPayGate.js"

describe("detectCheckoutBundle / classifyUa", () => {
  it("parses Checkout chunk hash", () => {
    assert.equal(
      detectCheckoutBundle([ "/vite/assets/Checkout-CdslTdX-.js" ]),
      "Checkout-CdslTdX-"
    )
    assert.equal(detectCheckoutBundle([ "/vite/assets/application-xx.js" ]), null)
  })

  it("classifies android inapp", () => {
    const r = classifyUa("Mozilla/5.0 (Linux; Android 13; wv)")
    assert.equal(r.ua_class, "android")
    assert.equal(r.inapp, true)
  })
})

describe("reportPayAttempt", () => {
  it("sends whitelist body and ignores unknown stage", () => {
    const calls = []
    const fetchFn = (url, opts) => {
      calls.push({ url, body: JSON.parse(opts.body), headers: opts.headers })
      return Promise.resolve({ ok: true })
    }
    assert.equal(
      reportPayAttempt(
        {
          stage: PAY_ATTEMPT_STAGES.TAP,
          reason: "ok",
          bundle: "Checkout-CdslTdX-",
          ua_class: "android",
          inapp: false,
          phone: "+7999"
        },
        { fetchFn, resolveUrl: (u) => u, beacon: null }
      ),
      true
    )
    assert.equal(calls.length, 1)
    assert.deepEqual(Object.keys(calls[0].body).sort(), [
      "bundle",
      "inapp",
      "reason",
      "stage",
      "ua_class"
    ])
    assert.equal(calls[0].body.phone, undefined)
    assert.equal(calls[0].headers["X-CSRF-Token"] !== undefined, true)
    assert.equal(reportPayAttempt({ stage: "nope" }, { fetchFn, beacon: null }), false)
    assert.equal(calls.length, 1)
  })

  it("tracker throw / reject does not throw to caller", () => {
    assert.doesNotThrow(() => {
      reportPayAttempt(
        { stage: "request_sent", reason: "ok" },
        {
          fetchFn: () => {
            throw new Error("offline")
          },
          beacon: () => {
            throw new Error("beacon boom")
          }
        }
      )
    })
    assert.doesNotThrow(() => {
      reportPayAttempt(
        { stage: "response", reason: "error", http_status: 500 },
        {
          fetchFn: () => Promise.reject(new Error("net")),
          beacon: null
        }
      )
    })
  })
})

describe("reportPayGateOnce → gate_blocked once", () => {
  it("второе событие той же причины не шлётся", () => {
    const storage = {
      _m: new Map(),
      getItem(k) {
        return this._m.has(k) ? this._m.get(k) : null
      },
      setItem(k, v) {
        this._m.set(k, String(v))
      },
      removeItem(k) {
        this._m.delete(k)
      }
    }
    clearPayGateSentryFlagsForTests(storage)
    const calls = []
    const send = (payload) => {
      calls.push(payload)
      return true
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
})
