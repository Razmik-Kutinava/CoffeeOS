/**
 * Новая карта через форму банка (PaymentURL full redirect), по образцу СБП.
 * FinishAuthorize / RSA остаются за флагом SHOP_NEW_CARD_BANK_FORM=0.
 */

import { savePendingOrder } from "./codeblackPendingOrder.js"

export const CARD_WAITING_FOR_BANK_MESSAGE =
  "Завершите оплату на странице банка и вернитесь в приложение."
export const CARD_INCOMPLETE_MESSAGE = "Оплата картой не завершена, попробовать снова"
export const CARD_I_PAID_LABEL = "Я оплатил"
export const CARD_LOADING_LABEL = "Переход к оплате картой…"

/** Разрешённые зоны банка: hostname == suffix или *.suffix (граница домена). */
export const TBANK_PAYMENT_HOST_SUFFIXES = Object.freeze([
  "tbank.ru",
  "tinkoff.ru",
  "tcsbank.ru",
  "tbank-online.com"
])

/**
 * Строгая проверка PaymentURL: только https, без userinfo,
 * хост равен суффиксу или оканчивается на «.»+суффикс.
 * Отклоняет evil-tbank.ru, tbank.ru.evil.com и https://user@host.
 *
 * @param {string} url
 * @returns {boolean}
 */
export function isAllowedTbankPaymentUrl(url) {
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
  if (!host || host.includes("..")) return false

  return TBANK_PAYMENT_HOST_SUFFIXES.some(
    (suffix) => host === suffix || host.endsWith(`.${suffix}`)
  )
}

/**
 * @param {string} url
 * @param {(href: string) => void} [assignFn]
 */
export function redirectToTbankPaymentUrl(url, assignFn) {
  const href = String(url || "").trim()
  if (!isAllowedTbankPaymentUrl(href)) {
    throw new Error("Недопустимый URL оплаты картой")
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
