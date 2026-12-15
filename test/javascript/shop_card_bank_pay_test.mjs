/**
 * Card bank PaymentURL redirect — allowlist + waiting hash.
 * node --test test/javascript/shop_card_bank_pay_test.mjs
 */
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { describe, it, before } from "node:test"
import {
  isAllowedTbankPaymentUrl,
  redirectToTbankPaymentUrl,
  beginCardBankRedirect,
  reportPaymentFormFailure,
  PAYMENT_FORM_UNAVAILABLE_MESSAGE,
  CARD_WAITING_FOR_BANK_MESSAGE,
  CARD_INCOMPLETE_MESSAGE
} from "../../app/frontend/lib/shopCardBankPay.js"

const DEFAULT_HOSTS = [
  "pay.tbank-online.com",
  "pay.tbank.ru",
  "securepay.tinkoff.ru",
  "www.tbank.ru",
  "tcsbank.ru",
  "tbank-online.com"
]

function installHosts(list) {
  const content = list.join(",")
  globalThis.document = {
    querySelector(sel) {
      if (String(sel).includes("payment-form-allowed-hosts")) {
        return { getAttribute: () => content }
      }
      return null
    }
  }
}

describe("shopCardBankPay — host allowlist", () => {
  before(() => {
    installHosts(DEFAULT_HOSTS)
    globalThis.fetch = () => Promise.reject(new Error("no network in unit test"))
  })

  it("allows the current exact payment-form hosts", () => {
    assert.equal(isAllowedTbankPaymentUrl("https://pay.tbank.ru/abc"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://securepay.tinkoff.ru/v2/pay"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://tcsbank.ru/pay"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://www.tbank.ru/pay"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://pay.tbank-online.com/form"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://tbank-online.com/form"), true)
  })

  it("uses the runtime list, not a suffix mask", () => {
    installHosts(["only.example"])
    assert.equal(isAllowedTbankPaymentUrl("https://only.example/pay"), true)
    assert.equal(isAllowedTbankPaymentUrl("https://pay.tbank.ru/abc"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://foo.only.example/pay"), false)
    installHosts(DEFAULT_HOSTS)
  })

  it("does not embed payment hosts in the bundle source", () => {
    const src = readFileSync(new URL("../../app/frontend/lib/shopCardBankPay.js", import.meta.url), "utf8")
    assert.doesNotMatch(src, /tbank-online\.com|tbank\.ru|tinkoff\.ru|tcsbank\.ru/)
    assert.match(src, /payment-form-allowed-hosts/)
    assert.match(src, /Оплата временно недоступна/)
  })

  it("rejects http and non-bank hosts", () => {
    assert.equal(isAllowedTbankPaymentUrl("http://pay.tbank.ru/abc"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://evil.example/pay"), false)
    assert.equal(isAllowedTbankPaymentUrl("not-a-url"), false)
  })

  it("rejects a sibling subdomain that is not an exact host", () => {
    assert.equal(isAllowedTbankPaymentUrl("https://foo.tbank.ru/pay"), false)
    assert.equal(isAllowedTbankPaymentUrl("https://pay.tinkoff.ru/x"), false)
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
    assert.throws(
      () => redirectToTbankPaymentUrl("https://evil.example/x"),
      (err) => err.kind === "payment_form_unavailable" && err.message === PAYMENT_FORM_UNAVAILABLE_MESSAGE
    )
  })

  it("reports the rejected host and not the payment path", () => {
    let caught
    try {
      redirectToTbankPaymentUrl("https://evil.example/secret-path", () => {})
    } catch (err) {
      caught = err
    }
    assert.equal(caught.host, "evil.example")
    assert.equal(caught.message, PAYMENT_FORM_UNAVAILABLE_MESSAGE)

    const seen = []
    reportPaymentFormFailure({
      host: caught.host,
      reason: "host_rejected",
      send: (payload) => seen.push(payload)
    })
    assert.equal(seen[0].host, "evil.example")
    assert.equal(seen[0].component, "shopCardBankPay")
    assert.doesNotMatch(JSON.stringify(seen[0]), /secret-path/)
  })

  it("checkout shows the unavailable message instead of a blank pay", () => {
    const src = readFileSync(new URL("../../app/frontend/routes/Checkout.svelte", import.meta.url), "utf8")
    assert.match(src, /payment_form_unavailable/)
    assert.match(src, /sheetInlineError = e\.message/)
  })
})

describe("shopCardBankPay — beginCardBankRedirect", () => {
  before(() => installHosts(DEFAULT_HOSTS))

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

  it("does not navigate when the host is outside the list", () => {
    const nav = []
    const redirects = []
    assert.throws(
      () =>
        beginCardBankRedirect({
          orderId: "ord-bad",
          paymentUrl: "https://evil.example/form",
          navigate: (p) => nav.push(p),
          redirect: (u) => redirects.push(u),
          savePending: () => {},
          location: { hash: "" }
        }),
      (err) => err.message === PAYMENT_FORM_UNAVAILABLE_MESSAGE
    )
    assert.deepEqual(nav, [])
    assert.deepEqual(redirects, [])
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
