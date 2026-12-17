/**
 * След оплаты: стадии tap → gate_blocked | request_sent → response → redirect.
 * Fire-and-forget (fetch keepalive + CSRF). Без PII. Оплата не ждёт ответ.
 */

import { withTenantQuery } from "./api.js"

export const PAY_ATTEMPT_STAGES = Object.freeze({
  TAP: "tap",
  GATE_BLOCKED: "gate_blocked",
  REQUEST_SENT: "request_sent",
  RESPONSE: "response",
  REDIRECT: "redirect"
})

const PATH = "/shop/api/payments/pay_attempt"
const BUNDLE_RE = /^[A-Za-z0-9._-]{1,64}$/

function csrfToken() {
  try {
    return document.querySelector('meta[name="csrf-token"]')?.getAttribute("content") || ""
  } catch {
    return ""
  }
}

/** Хеш/имя Checkout-чанка из script src. */
export function detectCheckoutBundle(scriptSrcList) {
  const list =
    scriptSrcList ||
    (typeof document !== "undefined"
      ? Array.from(document.querySelectorAll("script[src]")).map((el) => el.getAttribute("src") || "")
      : [])
  for (const src of list) {
    const m = String(src).match(/Checkout-([A-Za-z0-9_-]+)\.js/)
    if (m) {
      const token = `Checkout-${m[1]}`
      return BUNDLE_RE.test(token) ? token : null
    }
  }
  return null
}

/** android | ios | desktop | other + inapp */
export function classifyUa(uaString, opts = {}) {
  const ua = String(uaString || (typeof navigator !== "undefined" ? navigator.userAgent : "") || "")
  let ua_class = "other"
  if (/Android/i.test(ua)) ua_class = "android"
  else if (/iPhone|iPad|iPod/i.test(ua)) ua_class = "ios"
  else if (/Windows|Macintosh|Linux|CrOS/i.test(ua) && !/Mobile/i.test(ua)) ua_class = "desktop"

  let inapp = false
  if (typeof opts.inapp === "boolean") {
    inapp = opts.inapp
  } else if (/Android/i.test(ua) && /;\s*wv\)/i.test(ua)) {
    inapp = true
  } else if (/iPhone|iPad|iPod/i.test(ua) && /Mobile\//.test(ua) && !/Safari\//.test(ua)) {
    inapp = true
  }
  return { ua_class, inapp }
}

function sanitizePayload(input = {}) {
  const stage = String(input.stage || "").trim()
  if (!Object.values(PAY_ATTEMPT_STAGES).includes(stage)) return null

  const out = { stage }
  const reason = input.reason == null || input.reason === "" ? null : String(input.reason).trim()
  if (reason) out.reason = reason

  if (input.http_status != null && input.http_status !== "") {
    const n = Number(input.http_status)
    if (Number.isInteger(n) && n >= 100 && n <= 599) out.http_status = n
  }

  const bundle = String(input.bundle || detectCheckoutBundle() || "").trim().slice(0, 64)
  if (bundle && BUNDLE_RE.test(bundle)) out.bundle = bundle

  const classified = classifyUa(input.ua, { inapp: input.inapp })
  if (input.ua_class && [ "android", "ios", "desktop", "other" ].includes(String(input.ua_class))) {
    out.ua_class = String(input.ua_class)
  } else {
    out.ua_class = classified.ua_class
  }
  out.inapp = typeof input.inapp === "boolean" ? input.inapp : classified.inapp

  return out
}

function defaultFetch() {
  try {
    return typeof fetch === "function" ? fetch.bind(globalThis) : null
  } catch {
    return null
  }
}

/**
 * Неблокирующая отправка. Ошибки сети глотаются.
 * @returns {boolean} true если отправили (или поставили в очередь)
 */
export function reportPayAttempt(fields = {}, opts = {}) {
  const payload = sanitizePayload(fields)
  if (!payload) return false

  const body = JSON.stringify(payload)
  let url = PATH
  try {
    const resolveUrl = opts.resolveUrl || withTenantQuery
    url = resolveUrl(PATH)
  } catch {
    url = PATH
  }

  const fetchFn = "fetchFn" in opts ? opts.fetchFn : defaultFetch()
  const beacon =
    "beacon" in opts
      ? opts.beacon
      : typeof navigator !== "undefined" && typeof navigator.sendBeacon === "function"
        ? navigator.sendBeacon.bind(navigator)
        : null

  // Prefers fetch+CSRF (shop API auth). Beacon fallback (может 401 без CSRF).
  if (fetchFn) {
    try {
      Promise.resolve(
        fetchFn(url, {
          method: "POST",
          keepalive: true,
          credentials: "same-origin",
          headers: {
            Accept: "application/json",
            "Content-Type": "application/json",
            "X-CSRF-Token": csrfToken(),
            ...(opts.headers || {})
          },
          body
        })
      ).catch(() => {})
      return true
    } catch {
      /* fallback beacon */
    }
  }

  try {
    if (beacon && beacon(url, new Blob([ body ], { type: "application/json" }))) return true
  } catch {
    /* ignore */
  }
  return false
}
