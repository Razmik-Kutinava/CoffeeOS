/**
 * TASK_123: при смене телефона checkout сбрасывает savedCards предыдущего аккаунта.
 *
 * node --test test/javascript/checkout_saved_cards_account_switch_test.mjs
 */
import assert from "node:assert/strict"
import { describe, it } from "node:test"
import { readFileSync } from "node:fs"
import { fileURLToPath } from "node:url"
import { dirname, join } from "node:path"

const root = join(dirname(fileURLToPath(import.meta.url)), "../..")
const checkout = readFileSync(join(root, "app/frontend/routes/Checkout.svelte"), "utf8")

function fnBody(src, name) {
  const start = src.indexOf(`function ${name}`)
  assert.ok(start >= 0, `нет function ${name}`)
  const brace = src.indexOf(") {", start)
  assert.ok(brace >= 0, `нет тела ${name}`)
  const open = brace + 2
  let depth = 0
  for (let i = open; i < src.length; i += 1) {
    if (src[i] === "{") depth += 1
    if (src[i] === "}") {
      depth -= 1
      if (depth === 0) return src.slice(open, i + 1)
    }
  }
  throw new Error(`не закрыта ${name}`)
}

describe("TASK_123 checkout savedCards isolation", () => {
  it("смена телефона очищает savedCards", () => {
    const body = fnBody(checkout, "onWizardPhoneChange")
    assert.match(body, /savedCards\s*=\s*\[\]/)
  })

  it("новая верификация очищает savedCards до загрузки карт", () => {
    const body = fnBody(checkout, "onWizardVerified")
    assert.match(body, /savedCards\s*=\s*\[\]/)
    const clearAt = body.search(/savedCards\s*=\s*\[\]/)
    const loadAt = body.indexOf("openPaymentSheet")
    assert.ok(clearAt >= 0 && loadAt > clearAt, "сброс карт должен быть до открытия оплаты")
  })
})
