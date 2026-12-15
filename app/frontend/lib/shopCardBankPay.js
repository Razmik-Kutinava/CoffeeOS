/**
 * Новая карта через форму банка (PaymentURL full redirect), по образцу СБП.
 * FinishAuthorize / RSA остаются за флагом SHOP_NEW_CARD_BANK_FORM=0.
 *
 * Разрешённые хосты читаются в рантайме из meta payment-form-allowed-hosts
 * (сервер, PAYMENT_FORM_ALLOWED_HOSTS). В бандл список не зашит.
 */

import { savePendingOrder } from "./codeblackPendingOrder.js"

export const CARD_WAITING_FOR_BANK_MESSAGE =
  "Завершите оплату на странице банка и вернитесь в приложение."
export const CARD_INCOMPLETE_MESSAGE = "Оплата картой не завершена, попробовать снова"
export const CARD_I_PAID_LABEL = "Я оплатил"
export const CARD_LOADING_LABEL = "Переход к оплате картой…"
export const PAYMENT_FORM_UNAVAILABLE_MESSAGE = "Оплата временно недоступна"
export const PAYMENT_FORM_COMPONENT = "shopCardBankPay"
const HOSTS_META = "payment-form-allowed-hosts"

export function paymentFormAllowedHosts(doc = globalThis.document) {
  const raw = doc?.querySelector?.(`meta[name="${HOSTS_META}"]`)?.getAttribute("content") || ""
  return raw
    .split(",")
    .map((host) => host.trim().toLowerCase())
    .filter((host) => host && !host.includes("*") && !host.includes("/"))
}

function hostOf(url) {
  try {
    return new URL(String(url || "").trim()).hostname.toLowerCase()
  } catch {
    return ""
  }
}

/**
 * Строгая проверка PaymentURL: только https, без userinfo, хост точно из списка.
 *
 * @param {string} url
 * @param {string[]} [hosts]
 * @returns {boolean}
 */
export function isAllowedTbankPaymentUrl(url, hosts = paymentFormAllowedHosts()) {
  const href = String(url || "").trim()
  if (!href) return false

  let parsed
  try {
    parsed = new URL(href)
  } catch {
    return false
  }

  if (parsed.protocol !== "https:") return false
  if (parsed.username || parsed.password) return false

  const host = String(parsed.hostname || "").toLowerCase()
  if (!host || host.includes("..") || host.includes("*")) return false

  return hosts.includes(host)
}

function defaultReport(payload) {
  if (typeof document === "undefined" || typeof fetch !== "function") return null
  return import("./api.js").then(({ api }) =>
    api("/payments/form_event", {
      method: "POST",
      body: JSON.stringify(payload)
    })
  )
}

export function reportPaymentFormFailure({
  host,
  reason,
  component = PAYMENT_FORM_COMPONENT,
  send = defaultReport
} = {}) {
  const payload = {
    host: String(host || "").slice(0, 253),
    reason: reason === "form_load_failed" ? "form_load_failed" : "host_rejected",
    component: component === "tbankPayment" ? "tbankPayment" : PAYMENT_FORM_COMPONENT
  }
  try {
    const pending = send(payload)
    if (pending && typeof pending.then === "function") pending.catch(() => {})
  } catch {
    /* мониторинг не должен ломать оплату */
  }
}

export function paymentFormUnavailableError(url, reason, component = PAYMENT_FORM_COMPONENT) {
  const host = hostOf(url)
  reportPaymentFormFailure({ host, reason, component })
  const err = new Error(PAYMENT_FORM_UNAVAILABLE_MESSAGE)
  err.kind = "payment_form_unavailable"
  err.host = host
  return err
}

/**
 * @param {string} url
 * @param {(href: string) => void} [assignFn]
 */
export function redirectToTbankPaymentUrl(url, assignFn) {
  const href = String(url || "").trim()
  if (!isAllowedTbankPaymentUrl(href)) {
    throw paymentFormUnavailableError(href, "host_rejected")
  }
  const go =
    assignFn ||
    ((u) => {
      window.location.assign(u)
    })
  go(href)
}

/**
 * Pending + hash waiting (method=card) + location.assign на PaymentURL.
 * Хост вне списка не уводит со страницы оформления.
 *
 * @param {{
 *   orderId: string,
 *   paymentUrl: string,
 *   storage?: Storage,
 *   now?: number,
 *   navigate?: (path: string) => void,
 *   redirect?: (url: string) => void,
 *   savePending?: typeof savePendingOrder,
 *   location?: Location
 * }} opts
 */
export function beginCardBankRedirect({
  orderId,
  paymentUrl,
  storage,
  now,
  navigate,
  redirect,
  savePending = savePendingOrder,
  location
} = {}) {
  const id = String(orderId || "").trim()
  if (!id) throw new Error("Не указан orderId")
  if (!isAllowedTbankPaymentUrl(paymentUrl)) {
    throw paymentFormUnavailableError(paymentUrl, "host_rejected")
  }

  try {
    savePending(id, { storage, now })
  } catch {
    /* pending best-effort */
  }

  const waitingPath =
    `/payment-result?status=waiting&order_id=${encodeURIComponent(id)}&method=card`
  if (typeof navigate === "function") {
    navigate(waitingPath)
  }

  const loc =
    location ||
    (typeof window !== "undefined" && window.location ? window.location : null)
  if (loc) {
    try {
      loc.hash = `#${waitingPath}`
    } catch {
      /* ignore */
    }
  }

  const go = redirect || ((url) => redirectToTbankPaymentUrl(url))
  go(paymentUrl)
}
