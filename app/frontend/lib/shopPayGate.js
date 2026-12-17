/**
 * Гейт «Оплатить» до fetch: причина + текст + телеметрия once/session.
 * Без PII (телефон/email/имя не передаём).
 */

import { isPayFsmClickable } from "./shopPayFsm.js"
import { isPayEnabled as isNewCardPayEnabled } from "./shopNewCardForm.js"
import { reportPayAttempt, PAY_ATTEMPT_STAGES } from "./shopPayAttempt.js"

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

/**
 * gate_blocked once/session на причину (антишум soft-disabled).
 * @returns {boolean}
 */
export function reportPayGateOnce(
  reason,
  { storage = defaultSessionStore(), send } = {}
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

  reportedReasonsMemory.add(key)

  let ok = false
  try {
    if (typeof send === "function") {
      ok = !!send({ stage: PAY_ATTEMPT_STAGES.GATE_BLOCKED, reason: key })
    } else {
      ok = reportPayAttempt({ stage: PAY_ATTEMPT_STAGES.GATE_BLOCKED, reason: key })
    }
  } catch {
    reportedReasonsMemory.delete(key)
    return false
  }

  if (!ok) {
    reportedReasonsMemory.delete(key)
    return false
  }

  if (storage) {
    try {
      storage.setItem(flag, "1")
    } catch {
      /* квота/private — once в памяти */
    }
  }
  return true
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
