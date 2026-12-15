/**
 * Карта: клиент уходит на /pay/:order_id и не видит PaymentURL.
 * node --test test/javascript/shop_card_bank_pay_test.mjs
 */
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { describe, it } from "node:test"
import {
  beginCardBankRedirect,
  paymentGatewayDownMessage,
  reportPaymentFormFailure,
  CARD_WAITING_FOR_BANK_MESSAGE,
  CARD_INCOMPLETE_MESSAGE,
  PAYMENT_GATEWAY_DOWN_MESSAGE
} from "../../app/frontend/lib/shopCardBankPay.js"

function read(rel) {
  return readFileSync(new URL(rel, import.meta.url), "utf8")
}

describe("shopCardBankPay — server redirect, no raw url", () => {
  it("client source does not carry a payment url or compare hosts", () => {
    const pay = read("../../app/frontend/lib/shopCardBankPay.js")
    const checkout = read("../../app/frontend/routes/Checkout.svelte")
    const widget = read("../../app/frontend/lib/tbankPayment.js")

    assert.doesNotMatch(pay, /paymentUrl|PaymentURL|isAllowed|hostname|payment-form-allowed-hosts/)
    assert.doesNotMatch(checkout, /orderRes\.payment_url|isAllowedTbankPaymentUrl/)
    assert.doesNotMatch(widget, /isAllowedTbankPaymentUrl|payment-form-allowed-hosts/)
    assert.match(pay, /\/pay\//)
  })

  it("beginCardBankRedirect assigns /pay/:id and ignores a bank url", () => {
    const redirects = []
    beginCardBankRedirect({
      orderId: "ord-card-1",
      paymentUrl: "https://pay.secret.example/token",
      redirect: (url) => redirects.push(url),
      savePending: () => {},
      location: { search: "?tenant_id=point-a" }
    })

    assert.equal(redirects.length, 1)
    assert.match(redirects[0], /^\/pay\/ord-card-1\?/)
    assert.match(redirects[0], /tenant_id=point-a/)
    assert.doesNotMatch(redirects[0], /secret|pay\.secret/)
  })

  it("gateway down message offers retry and only listed alternatives", () => {
    assert.equal(paymentGatewayDownMessage({}), PAYMENT_GATEWAY_DOWN_MESSAGE)
    assert.match(paymentGatewayDownMessage({ alternatives: [ "sbp" ] }), /СБП/)
    assert.doesNotMatch(paymentGatewayDownMessage({ alternatives: [ "sbp" ] }), /получении/)
    assert.match(paymentGatewayDownMessage({ alternatives: [ "cash" ] }), /получении/)
    assert.doesNotMatch(paymentGatewayDownMessage({ alternatives: [] }), /СБП|получении/)
  })

  it("failure report still sends only the host", () => {
    const seen = []
    reportPaymentFormFailure({
      host: "evil.example",
      reason: "form_load_failed",
      send: (payload) => seen.push(payload)
    })
    assert.equal(seen[0].host, "evil.example")
    assert.equal(seen[0].reason, "form_load_failed")
    assert.doesNotMatch(JSON.stringify(seen[0]), /secret/)
  })

  it("exports card waiting copy", () => {
    assert.match(CARD_WAITING_FOR_BANK_MESSAGE, /странице банка/i)
    assert.match(CARD_INCOMPLETE_MESSAGE, /картой/i)
  })
})
