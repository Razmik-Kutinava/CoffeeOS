/**
 * #75 / Патч 1: promo UI strings from amount_rub (не hardcoded 11).
 * Новая карта / bank-form: не обещать 11 ₽, если cart ≤ promo (сервер не применит).
 * node --test test/javascript/payment_method_promo_11rub_i18n_test.mjs
 */
import assert from "node:assert/strict"
import { describe, it } from "node:test"
import { readFileSync } from "node:fs"
import { fileURLToPath } from "node:url"
import { dirname, join } from "node:path"
import {
  labelSbpBoundUsual,
  promoSaveToday,
  promoNudgeInsteadOf,
  promoOfferVisible,
  bindingBlockedMessage,
  bindingStepUpMessage,
  bindingRateLimitedMessage
} from "../../app/frontend/lib/paymentMethodI18n.js"

const root = join(dirname(fileURLToPath(import.meta.url)), "../..")
const read = (p) => readFileSync(join(root, p), "utf8")

describe("#75 promo / binding TOV (Патч 1 amount_rub)", () => {
  it("promo checked text uses amount_rub", () => {
    assert.equal(promoSaveToday(11), "Сохрани — счёт сегодня 11 ₽.")
    assert.equal(promoSaveToday(15), "Сохрани — счёт сегодня 15 ₽.")
  })

  it("promo nudge uses amount_rub instead of hardcoded 11", () => {
    assert.equal(
      promoNudgeInsteadOf(450, 11),
      "Сохрани — счёт станет 11 ₽ вместо 450 ₽."
    )
    assert.equal(
      promoNudgeInsteadOf(450, 15),
      "Сохрани — счёт станет 15 ₽ вместо 450 ₽."
    )
  })

  it("blocked / step-up / rate-limit messages", () => {
    assert.equal(bindingBlockedMessage(), "Код не принят. Попробуй другой способ.")
    assert.equal(bindingStepUpMessage(), "Нужно подтверждение. Ещё раз код с SMS.")
    assert.equal(
      bindingRateLimitedMessage(),
      "Слишком часто. Следующая попытка — через 15 мин."
    )
  })

  it("saved SBP TOV without last4", () => {
    assert.equal(labelSbpBoundUsual(), "СБП · как обычно")
  })
})

describe("promoOfferVisible — UI согласован с сервером (cart > promo)", () => {
  it("false when ineligible or cart at/below promo amount", () => {
    assert.equal(
      promoOfferVisible({ promoEligible: false, cartTotalRub: 450, promoAmountRub: 11 }),
      false
    )
    assert.equal(
      promoOfferVisible({ promoEligible: true, cartTotalRub: 10, promoAmountRub: 11 }),
      false
    )
    assert.equal(
      promoOfferVisible({ promoEligible: true, cartTotalRub: 11, promoAmountRub: 11 }),
      false
    )
    assert.equal(
      promoOfferVisible({ promoEligible: true, cartTotalRub: 0, promoAmountRub: 11 }),
      false
    )
  })

  it("true only when eligible and cart exceeds promo", () => {
    assert.equal(
      promoOfferVisible({ promoEligible: true, cartTotalRub: 12, promoAmountRub: 11 }),
      true
    )
    assert.equal(
      promoOfferVisible({ promoEligible: true, cartTotalRub: 450, promoAmountRub: 11 }),
      true
    )
  })

  it("PaymentMethodsSheet gates promo blocks via promoOfferVisible", () => {
    const src = read("app/frontend/components/PaymentMethodsSheet.svelte")
    assert.match(src, /promoOfferVisible/)
    assert.match(src, /\{#if showPromoOffer\}/)
    assert.doesNotMatch(
      src,
      /\{#if promoEligible\}\s*\n\s*<p class="pm-promo"/
    )
  })
})
