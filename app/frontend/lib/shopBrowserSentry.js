/**
 * Browser Sentry для витрины /shop.
 * Init только при meta sentry-browser-dsn; без DSN — no-op.
 */

const SENSITIVE_EXTRA_KEYS = new Set([
  "phone",
  "email",
  "token",
  "password",
  "card",
  "pan",
  "cvv",
  "payment_url",
  "paymentUrl",
  "authorization"
])

const SENSITIVE_QUERY_KEYS = new Set([
  "token",
  "email",
  "phone",
  "password",
  "card",
  "pan",
  "cvv",
  "authorization"
])

const DROP_MESSAGE_RE =
  /ResizeObserver loop|NetworkError when attempting to fetch|Failed to fetch|Load failed|net::ERR_|NS_ERROR_FAILURE|The Internet connection appears to be offline|network is offline/i

export function readMeta(name, doc = typeof document !== "undefined" ? document : null) {
  if (!doc || typeof doc.querySelector !== "function") return null
  const el = doc.querySelector(`meta[name="${name}"]`)
  if (!el) return null
  const content = el.getAttribute("content")
  return content == null || content === "" ? null : content
}

export function shouldDropBrowserEvent(event) {
  const msg = String(event?.message || "")
  if (DROP_MESSAGE_RE.test(msg)) return true

  const values = event?.exception?.values
  if (Array.isArray(values)) {
    for (const v of values) {
      const value = String(v?.value || "")
      const type = String(v?.type || "")
      if (DROP_MESSAGE_RE.test(value)) return true
      if (type === "TypeError" && /Failed to fetch|NetworkError|Load failed/i.test(value)) return true
    }
  }
  return false
}

function scrubQueryString(qs) {
  if (!qs || typeof qs !== "string") return qs
  return qs
    .split("&")
    .filter((pair) => {
      const key = decodeURIComponent((pair.split("=")[0] || "").toLowerCase())
      return key && !SENSITIVE_QUERY_KEYS.has(key)
    })
    .join("&")
}

export function scrubBrowserEvent(event) {
  if (!event || typeof event !== "object") return event

  if (event.extra && typeof event.extra === "object") {
    for (const key of Object.keys(event.extra)) {
      if (SENSITIVE_EXTRA_KEYS.has(key) || SENSITIVE_EXTRA_KEYS.has(key.toLowerCase())) {
        delete event.extra[key]
      }
    }
  }

  if (event.request && typeof event.request === "object") {
    if (typeof event.request.query_string === "string") {
      event.request.query_string = scrubQueryString(event.request.query_string)
    }
    if (typeof event.request.url === "string") {
      try {
        const u = new URL(event.request.url, "https://example.invalid")
        for (const key of [...u.searchParams.keys()]) {
          if (SENSITIVE_QUERY_KEYS.has(key.toLowerCase())) u.searchParams.delete(key)
        }
        const next = u.origin === "https://example.invalid" ? `${u.pathname}${u.search}` : u.toString()
        event.request.url = next
      } catch {
        /* keep url */
      }
    }
  }

  return event
}

export function probeAllowed({ search = "", environment = "", probeEnvEnabled = false } = {}) {
  if (!String(search || "").includes("sentry_probe=1")) return false
  if (String(environment) !== "production") return true
  return !!probeEnvEnabled
}

function wasProbed(session) {
  if (!session) return false
  if (typeof session.getItem === "function") return session.getItem("shop_sentry_probe_sent") === "1"
  return !!session._probed
}

function markProbed(session) {
  if (!session) return
  if (typeof session.setItem === "function") {
    session.setItem("shop_sentry_probe_sent", "1")
    return
  }
  session._probed = true
}

export function maybeCaptureShopProbe({
  Sentry,
  enabled,
  search = "",
  environment = "",
  probeEnvEnabled = false,
  session
} = {}) {
  if (!enabled || !Sentry) return null
  if (!probeAllowed({ search, environment, probeEnvEnabled })) return null
  if (wasProbed(session)) return null
  markProbed(session)
  const payload = {
    message: "shop_browser_sentry_probe",
    level: "info",
    tags: { probe: true },
    fingerprint: ["shop_browser_sentry_probe"]
  }
  // captureEvent — чистый title в UI; fallback на captureMessage.
  if (typeof Sentry.captureEvent === "function") return Sentry.captureEvent(payload)
  if (typeof Sentry.captureMessage === "function") {
    return Sentry.captureMessage("shop_browser_sentry_probe", {
      level: "info",
      tags: { probe: true },
      fingerprint: ["shop_browser_sentry_probe"]
    })
  }
  return null
}

/**
 * @param {object} opts
 * @param {typeof import("@sentry/browser")} opts.Sentry
 * @returns {{ enabled: boolean }}
 */
export function initShopBrowserSentry(opts = {}) {
  const doc = opts.document ?? (typeof document !== "undefined" ? document : null)
  const loc = opts.location ?? (typeof window !== "undefined" ? window.location : { search: "" })
  const Sentry = opts.Sentry
  const dsn = readMeta("sentry-browser-dsn", doc)
  if (!dsn || !Sentry || typeof Sentry.init !== "function") {
    return { enabled: false }
  }

  const environment = readMeta("sentry-environment", doc) || "development"
  const tenantId = readMeta("shop-tenant-id", doc)
  const tags = { surface: "shop" }
  if (tenantId) tags.tenant_id = tenantId

  Sentry.init({
    dsn,
    environment,
    sendDefaultPii: false,
    initialScope: { tags },
    beforeSend(event, hint) {
      if (shouldDropBrowserEvent(event)) return null
      return scrubBrowserEvent(event)
    }
  })

  const probeEnvEnabled = readMeta("sentry-browser-probe", doc) === "1"
  const session =
    opts.session ??
    (typeof sessionStorage !== "undefined" ? sessionStorage : { _probed: false })

  maybeCaptureShopProbe({
    Sentry,
    enabled: true,
    search: loc.search || "",
    environment,
    probeEnvEnabled,
    session
  })

  return { enabled: true }
}

/** Async boot: dynamic import SDK только при DSN. */
export async function bootShopBrowserSentry(opts = {}) {
  const doc = opts.document ?? (typeof document !== "undefined" ? document : null)
  const dsn = readMeta("sentry-browser-dsn", doc)
  if (!dsn) return { enabled: false }

  const Sentry = opts.Sentry ?? (await import("@sentry/browser"))
  return initShopBrowserSentry({ ...opts, Sentry, document: doc })
}
