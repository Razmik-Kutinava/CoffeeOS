/**
 * node --test test/javascript/shop_browser_sentry_test.mjs
 *
 * Browser Sentry на витрине: init при DSN / no-op без DSN / filter / probe gate.
 */
import assert from "node:assert/strict"
import { describe, it, beforeEach } from "node:test"
import {
  readMeta,
  shouldDropBrowserEvent,
  scrubBrowserEvent,
  probeAllowed,
  initShopBrowserSentry,
  maybeCaptureShopProbe
} from "../../app/frontend/lib/shopBrowserSentry.js"

function metaDoc(entries) {
  return {
    querySelector(sel) {
      const m = /^meta\[name="([^"]+)"\]$/.exec(sel)
      if (!m) return null
      const content = entries[m[1]]
      if (content == null || content === "") return null
      return { getAttribute: (k) => (k === "content" ? content : null) }
    }
  }
}

describe("readMeta", () => {
  it("reads meta content by name", () => {
    const doc = metaDoc({ "shop-tenant-id": "tid-1", "sentry-browser-dsn": "https://k@o.ingest.sentry.io/1" })
    assert.equal(readMeta("shop-tenant-id", doc), "tid-1")
    assert.equal(readMeta("sentry-browser-dsn", doc), "https://k@o.ingest.sentry.io/1")
    assert.equal(readMeta("missing", doc), null)
  })
})

describe("initShopBrowserSentry", () => {
  let inits
  let mockSentry

  beforeEach(() => {
    inits = []
    mockSentry = {
      init(cfg) {
        inits.push(cfg)
      },
      setTag() {},
      captureMessage() {
        return "evt"
      }
    }
  })

  it("no-ops when DSN meta empty — does not call Sentry.init", () => {
    const r = initShopBrowserSentry({
      Sentry: mockSentry,
      document: metaDoc({}),
      location: { search: "" }
    })
    assert.equal(r.enabled, false)
    assert.equal(inits.length, 0)
  })

  it("inits when DSN present with surface=shop, sendDefaultPii false, tags", () => {
    const doc = metaDoc({
      "sentry-browser-dsn": "https://key@o.ingest.sentry.io/99",
      "shop-tenant-id": "2fdee1ac-4674-41ee-b89e-87b45643f789",
      "sentry-environment": "development"
    })
    const r = initShopBrowserSentry({
      Sentry: mockSentry,
      document: doc,
      location: { search: "" }
    })
    assert.equal(r.enabled, true)
    assert.equal(inits.length, 1)
    const cfg = inits[0]
    assert.equal(cfg.dsn, "https://key@o.ingest.sentry.io/99")
    assert.equal(cfg.sendDefaultPii, false)
    assert.equal(cfg.environment, "development")
    assert.equal(typeof cfg.beforeSend, "function")
    assert.equal(cfg.initialScope?.tags?.surface, "shop")
    assert.equal(cfg.initialScope?.tags?.tenant_id, "2fdee1ac-4674-41ee-b89e-87b45643f789")
  })

  it("beforeSend drops noise and scrubs; keeps real Error", () => {
    const doc = metaDoc({ "sentry-browser-dsn": "https://k@o.ingest.sentry.io/1" })
    initShopBrowserSentry({ Sentry: mockSentry, document: doc, location: { search: "" } })
    const beforeSend = inits[0].beforeSend

    assert.equal(
      beforeSend({ message: "ResizeObserver loop limit exceeded" }, {}),
      null
    )
    assert.equal(
      beforeSend({ message: "Failed to fetch", exception: { values: [{ type: "TypeError", value: "Failed to fetch" }] } }, {}),
      null
    )

    const kept = beforeSend(
      {
        message: "boom",
        exception: { values: [{ type: "Error", value: "boom" }] },
        request: { url: "https://x/pay?token=secret", query_string: "token=secret&phone=%2B7999" },
        extra: { phone: "+79991234567", email: "a@b.c", card: "4111" }
      },
      { originalException: new Error("boom") }
    )
    assert.ok(kept)
    assert.equal(kept.extra?.phone, undefined)
    assert.equal(kept.extra?.email, undefined)
    assert.equal(kept.extra?.card, undefined)
    assert.ok(!String(kept.request?.query_string || "").includes("token=secret"))
    assert.ok(!String(kept.request?.query_string || "").includes("phone="))
  })
})

describe("shouldDropBrowserEvent / scrubBrowserEvent", () => {
  it("drops ResizeObserver and offline/network noise", () => {
    assert.equal(shouldDropBrowserEvent({ message: "ResizeObserver loop completed with undelivered notifications." }), true)
    assert.equal(shouldDropBrowserEvent({ message: "NetworkError when attempting to fetch resource." }), true)
    assert.equal(shouldDropBrowserEvent({ message: "Load failed" }), true)
    assert.equal(
      shouldDropBrowserEvent({ exception: { values: [{ type: "Error", value: "checkout crashed" }] } }),
      false
    )
  })

  it("scrubs PII keys from extra and sensitive query params", () => {
    const scrubbed = scrubBrowserEvent({
      extra: { phone: "+1", email: "x", payment_url: "https://pay/x", ok: 1 },
      request: { query_string: "a=1&token=abc&email=x%40y.z" }
    })
    assert.equal(scrubbed.extra.phone, undefined)
    assert.equal(scrubbed.extra.email, undefined)
    assert.equal(scrubbed.extra.payment_url, undefined)
    assert.equal(scrubbed.extra.ok, 1)
    assert.equal(scrubbed.request.query_string.includes("token="), false)
    assert.equal(scrubbed.request.query_string.includes("email="), false)
    assert.equal(scrubbed.request.query_string.includes("a=1"), true)
  })
})

describe("probeAllowed / maybeCaptureShopProbe", () => {
  it("blocks probe in production unless probe env meta is on", () => {
    assert.equal(
      probeAllowed({ search: "?sentry_probe=1", environment: "production", probeEnvEnabled: false }),
      false
    )
    assert.equal(
      probeAllowed({ search: "?sentry_probe=1", environment: "production", probeEnvEnabled: true }),
      true
    )
    assert.equal(
      probeAllowed({ search: "?sentry_probe=1", environment: "development", probeEnvEnabled: false }),
      true
    )
    assert.equal(
      probeAllowed({ search: "", environment: "development", probeEnvEnabled: false }),
      false
    )
  })

  it("captures probe message once when allowed and sentry enabled", () => {
    const calls = []
    const Sentry = {
      captureMessage(msg, opts) {
        calls.push({ msg, opts })
        return "probe-event-id"
      }
    }
    const id = maybeCaptureShopProbe({
      Sentry,
      enabled: true,
      search: "?sentry_probe=1",
      environment: "development",
      probeEnvEnabled: false,
      session: { _probed: false }
    })
    assert.equal(id, "probe-event-id")
    assert.equal(calls.length, 1)
    assert.equal(calls[0].msg, "shop_browser_sentry_probe")
    assert.equal(calls[0].opts.level, "info")
    assert.equal(calls[0].opts.tags?.probe, true)

    const again = maybeCaptureShopProbe({
      Sentry,
      enabled: true,
      search: "?sentry_probe=1",
      environment: "development",
      probeEnvEnabled: false,
      session: { _probed: true }
    })
    assert.equal(again, null)
    assert.equal(calls.length, 1)
  })

  it("does not capture when disabled or probe not allowed", () => {
    const calls = []
    const Sentry = {
      captureMessage(...args) {
        calls.push(args)
      }
    }
    assert.equal(
      maybeCaptureShopProbe({
        Sentry,
        enabled: false,
        search: "?sentry_probe=1",
        environment: "development",
        probeEnvEnabled: false,
        session: {}
      }),
      null
    )
    assert.equal(calls.length, 0)
  })
})
