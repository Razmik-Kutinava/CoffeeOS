/**
 * Новая карта: полный переход на /pay/:order_id.
 * Адрес формы остаётся на сервере.
 */

import { savePendingOrder } from "./codeblackPendingOrder.js"

export const CARD_WAITING_FOR_BANK_MESSAGE =
  "Завершите оплату на странице банка и вернитесь в приложение."
export const CARD_INCOMPLETE_MESSAGE = "Оплата картой не завершена, попробовать снова"
export const CARD_I_PAID_LABEL = "Я оплатил"
export const CARD_LOADING_LABEL = "Переход к оплате картой…"
export const PAYMENT_FORM_UNAVAILABLE_MESSAGE = "Оплата временно недоступна"
export const PAYMENT_GATEWAY_DOWN_MESSAGE = "Не удалось связаться с банком. Повторите попытку."
export const PAYMENT_FORM_COMPONENT = "shopCardBankPay"

function hostOf(url) {
  try {
    return new URL(String(url || "").trim()).host.split(":")[0].toLowerCase()
  } catch {
    return ""
  }
}

function tenantQuery(location) {
  const search = location?.search ?? (typeof window !== "undefined" ? window.location?.search : "") ?? ""
  const params = new URLSearchParams(search)
  if (params.has("tenant_id")) {
    return `tenant_id=${encodeURIComponent((params.get("tenant_id") || "").trim())}`
  }
  const tid =
    typeof document !== "undefined"
      ? document.querySelector('meta[name="shop-tenant-id"]')?.getAttribute("content") || ""
      : ""
  return tid ? `tenant_id=${encodeURIComponent(tid)}` : ""
}

export function cardPayPath(orderId, location) {
  const id = encodeURIComponent(String(orderId || "").trim())
  const path = `/pay/${id}`
  const query = tenantQuery(location)
  return query ? `${path}?${query}` : path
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

export function paymentGatewayDownMessage(body) {
  const alternatives = Array.isArray(body?.alternatives) ? body.alternatives : []
  const lines = [ PAYMENT_GATEWAY_DOWN_MESSAGE ]
  if (alternatives.includes("sbp")) lines.push("Можно оплатить через СБП.")
  if (alternatives.includes("cash")) lines.push("Можно оплатить при получении.")
  return lines.join(" ")
}

/**
 * Сохраняет ожидающий заказ и уводит браузер на серверный редирект.
 *
 * @param {{
 *   orderId: string,
 *   storage?: Storage,
 *   now?: number,
 *   redirect?: (url: string) => void,
 *   savePending?: typeof savePendingOrder,
 *   location?: { search?: string }
 * }} opts
 */
export function beginCardBankRedirect({
  orderId,
  storage,
  now,
  redirect,
  savePending = savePendingOrder,
  location
} = {}) {
  const id = String(orderId || "").trim()
  if (!id) throw new Error("Не указан orderId")

  try {
    savePending(id, { storage, now })
  } catch {
    /* pending best-effort */
  }

  const href = cardPayPath(id, location)
  const go =
    redirect ||
    ((url) => {
      window.location.assign(url)
    })
  go(href)
  return href
}
