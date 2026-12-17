/**
 * Гейт «Оплатить» до fetch: причина + текст + Sentry once/session.
 * Без PII (телефон/email/имя не передаём).
 */

import { isPayFsmClickable } from "./shopPayFsm.js"
import { isPayEnabled as isNewCardPayEnabled } from "./shopNewCardForm.js"

export const PAY_GATE_REASON = Object.freeze({
  NOT_IDENTITY_READY: "not_identity_ready",
  SHOP_CLOSED: "shop_closed",
  SUBMITTING: "submitting",
  FSM_BUSY: "fsm_busy",
  CARDS_LOADING: "cards_loading",
  NO_SELECTION: "no_selection"
})

const SENTRY_SESSION_PREFIX = "shop_pay_gate_sentry:"

/** In-memory dedup (sessionStorage недоступен / throw / private mode). */
const reportedReasonsMemory = new Set()

export function resolvePayGateReason({
  identityReady = false,
  shopOpen = true,
  submitting = false,
  cardsLoading = false,
  payFsmState = 0,
  selectionMode = "saved_card",
  selectedCardId = null,
  newCardBankForm = false,
  newCardState = null
} = {}) {
  if (cardsLoading) return PAY_GATE_REASON.CARDS_LOADING
  if (submitting) return PAY_GATE_REASON.SUBMITTING
  if (!isPayFsmClickable(payFsmState)) return PAY_GATE_REASON.FSM_BUSY
  if (!shopOpen) return PAY_GATE_REASON.SHOP_CLOSED
  if (!identityReady) return PAY_GATE_REASON.NOT_IDENTITY_READY
  if (selectionMode === "saved_card" && !selectedCardId) return PAY_GATE_REASON.NO_SELECTION
  if (
    selectionMode === "new_card" &&
    !newCardBankForm &&
    !isNewCardPayEnabled(newCardState)
  ) {
    return PAY_GATE_REASON.NO_SELECTION
  }
  return null
}

export function payGateMessage(reason, { closedMessage = null } = {}) {
  switch (reason) {
    case PAY_GATE_REASON.NOT_IDENTITY_READY:
      return "Подтвердите телефон"
    case PAY_GATE_REASON.SHOP_CLOSED:
      return closedMessage || "Сейчас нельзя оформить заказ"
    case PAY_GATE_REASON.SUBMITTING:
      return "Оплата уже выполняется"
    case PAY_GATE_REASON.FSM_BUSY:
      return "Оплата уже выполняется"
    case PAY_GATE_REASON.CARDS_LOADING:
      return "Загружаем способы оплаты…"
    case PAY_GATE_REASON.NO_SELECTION:
      return "Выберите способ оплаты"
    default:
      return "Сейчас нельзя оплатить"
  }
}

/**
 * Игнорировать ответ profile, если запрос начат до локального подтверждения.
 * Ответ после подтверждения — источник правды (может снять verify).
 */
export function shouldApplyProfileResponse(requestedAtMs, identityVerifiedAtMs) {
  const requested = Number(requestedAtMs) || 0
  const verifiedAt = Number(identityVerifiedAtMs) || 0
  if (verifiedAt <= 0) return true
  return requested >= verifiedAt
}

function defaultSessionStore() {
  try {
    if (typeof sessionStorage === "undefined") return null
    return sessionStorage
  } catch {
    return null
  }
}

function defaultSentry() {
  try {
    if (typeof window === "undefined") return null
    return window.Sentry || null
  } catch {
    return null
  }
}

/**
 * Одно событие на причину за вкладку/сессию. Без PII.
 * In-memory Set всегда; sessionStorage — доп. dedup между soft-reload вкладки.
 * Флаг ставим только при реальной отправке (если Sentry ещё нет — не глушим навсегда).
 * @returns {boolean} true если событие отправили
 */
export function reportPayGateOnce(
  reason,
  { storage = defaultSessionStore(), sentry = defaultSentry(), level = "warning" } = {}
) {
  const key = String(reason || "").trim()
  if (!key || !Object.values(PAY_GATE_REASON).includes(key)) return false

  const flag = `${SENTRY_SESSION_PREFIX}${key}`
  if (reportedReasonsMemory.has(key)) return false

  if (storage) {
    try {
      if (storage.getItem(flag)) {
        reportedReasonsMemory.add(key)
        return false
      }
    } catch {
      /* ignore read */
    }
  }

  const client = typeof sentry === "function" ? null : sentry
  if (!client || typeof client.captureMessage !== "function") return false

  // Помечаем до capture, чтобы повторные тапы не спамили при throw/медленном SDK.
  reportedReasonsMemory.add(key)
  if (storage) {
    try {
      storage.setItem(flag, "1")
    } catch {
      /* квота/private — держим once в памяти */
    }
  }

  try {
    if (typeof client.addBreadcrumb === "function") {
      client.addBreadcrumb({
        category: "pay_gate",
        level,
        message: "checkout_pay_blocked",
        data: { reason: key }
      })
    }
    client.captureMessage("checkout_pay_blocked", {
      level,
      tags: { pay_gate_reason: key },
      extra: { reason: key }
    })
    return true
  } catch {
    return false
  }
}

/** @internal тест: сброс once-флагов */
export function clearPayGateSentryFlagsForTests(storage = defaultSessionStore()) {
  reportedReasonsMemory.clear()
  if (!storage) return
  for (const reason of Object.values(PAY_GATE_REASON)) {
    try {
      storage.removeItem(`${SENTRY_SESSION_PREFIX}${reason}`)
    } catch {
      /* ignore */
    }
  }
}
