/**
 * Card bank PaymentURL redirect — allowlist + waiting hash.
 * node --test test/javascript/shop_card_bank_pay_test.mjs
 */
import assert from "node:assert/strict"
import { describe, it } from "node:test"
import {
  isAllowedTbankPaymentUrl,
  redirectToTbankPaymentUrl,
  beginCardBankRedirect,
  CARD_WAITING_FOR_BANK_MESSAGE,
  CARD_INCOMPLETE_MESSAGE
} from "../../app/frontend/lib/shopCardBankPay.js"

describe("shopCardBankPay — host allowlist", () => {
  it("allows https pay.tbank.ru / securepay.tinkoff.ru / pay.tbank-online.com", () => {
    assert.equal(isAllowedTbankPaymentUrl("https://pay.tbank.ru/abc"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://securepay.tinkoff.ru/v2/pay"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://tcsbank.ru/pay"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://www.tbank.ru/pay"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://pay.tbank-online.com/form"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://tbank-online.com/form"), true)
  })

  it("rejects http and non-bank hosts", () => {
    assert.equal(isAllowedTbankPaymentUrl("http://pay.tbank.ru/abc"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://evil.example/pay"), false)
    assert.equal(isAllowedTbankPaymentUrl("not-a-url"), false)
  })

  it("rejects domain spoofs (suffix without boundary)", () => {
    assert.equal(isAllowedTbankPaymentUrl("https://evil-tbank.ru/pay"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://tbank.ru.evil.com/pay"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://tinkoff.ru.evil.com/x"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://mytbank.ru/x"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://evil-tbank-online.com/pay"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://tbank-online.com.evil.com/pay"), false)
    assert.equal(isAllowedTbankPaymentUrl("http://pay.tbank-online.com/form"), false)
  })

  it("rejects userinfo even when the host looks allowed", () => {
    assert.equal(isAllowedTbankPaymentUrl("https://user@evil.com/"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://user@pay.tbank-online.com/form"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://user:secret@pay.tbank.ru/abc"), false)
  })

  it("redirectToTbankPaymentUrl assigns only allowed https URL", () => {
    const hits = []
    redirectToTbankPaymentUrl("https://pay.tbank.ru/ok", (href) => hits.push(href))
    assert.deepEqual(hits, ["https://pay.tbank.ru/ok"])
    assert.throws(() => redirectToTbankPaymentUrl("https://evil-tbank.ru/x"), /недопустим/i)
  })
})

describe("shopCardBankPay — beginCardBankRedirect", () => {
  it("sets waiting hash with method=card and redirects", () => {
    const pending = []
    const nav = []
    const redirects = []
    const loc = { hash: "" }

    beginCardBankRedirect({
      orderId: "ord-card-1",
      paymentUrl: "https://pay.tbank.ru/form",
      navigate: (p) => nav.push(p),
      redirect: (u) => redirects.push(u),
      savePending: (id) => pending.push(id),
      location: loc
    })

    assert.deepEqual(pending, ["ord-card-1"])
    assert.match(nav[0], /payment-result\?status=waiting&order_id=ord-card-1&method=card/)
    assert.match(loc.hash, /method=card/)
    assert.deepEqual(redirects, ["https://pay.tbank.ru/form"])
  })

  it("exports card waiting/incomplete copy (not SBP bank app)", () => {
    assert.match(CARD_WAITING_FOR_BANK_MESSAGE, /странице банка/i)
    assert.doesNotMatch(CARD_WAITING_FOR_BANK_MESSAGE, /приложении банка/i)
    assert.match(CARD_INCOMPLETE_MESSAGE, /картой/i)
  })
})

describe("PaymentResult reconnect_token from hash (unit helpers)", () => {
  it("saveGuestOrderSession stores reconnect_token for later finalize", async () => {
    const { saveGuestOrderSession, guestReconnectToken, clearGuestOrderSession } =
      await import("../../app/frontend/lib/shopGuestSession.js")

    const store = new Map()
    globalThis.sessionStorage = {
      setItem: (k, v) => store.set(k, v),
      getItem: (k) => store.get(k) ?? null,
      removeItem: (k) => store.delete(k)
    }

    saveGuestOrderSession("o1", "tok-from-hash")
    assert.equal(guestReconnectToken(), "tok-from-hash")
    clearGuestOrderSession()
    assert.equal(guestReconnectToken(), null)
  })
})
