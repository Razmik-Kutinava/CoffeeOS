/**
 * TASK_94: ЛК history → Repeat → existing one-click pay flow.
 *
 * node --test test/javascript/lk_history_repeat_one_click_test.mjs
 */
import assert from "node:assert/strict"
import { describe, it, mock, beforeEach, afterEach } from "node:test"
import { readFileSync } from "node:fs"
import { dirname, join } from "node:path"
import { fileURLToPath } from "node:url"

const root = join(dirname(fileURLToPath(import.meta.url)), "../..")

describe("TASK_94 — Profile / OrderReceipt wire (not stub)", () => {
  it("Profile shop-lk-repeat-btn starts history repeat, not only openReceipt", () => {
    const src = readFileSync(join(root, "app/frontend/routes/Profile.svelte"), "utf8")
    assert.match(src, /data-testid="shop-lk-repeat-btn"/)
    assert.match(src, /runHistoryRepeatPayFlow|startHistoryRepeat/)
    // repeat button must not be solely openReceipt(order.id)
    const repeatBtn = src.match(
      /data-testid="shop-lk-repeat-btn"[^>]*onclick=\{([^}]+)\}/
    )
    assert.ok(repeatBtn, "repeat button onclick present")
    assert.doesNotMatch(repeatBtn[1], /openReceipt\(order\.id\)/)
  })

  it("OrderReceipt ПОВТОРИТЬ uses history pay flow, not empty stub", () => {
    const src = readFileSync(join(root, "app/frontend/routes/OrderReceipt.svelte"), "utf8")
    assert.match(src, /data-testid="shop-order-repeat-stub"/)
    assert.match(src, /runHistoryRepeatPayFlow|startHistoryRepeat/)
    assert.doesNotMatch(
      src,
      /function onRepeatStub\(\)\s*\{\s*\/\*\s*Subtask 12/
    )
  })
})

describe("TASK_94 — historyRepeatAdapter", () => {
  it("exports mapper + createOrder + runHistoryRepeatPayFlow using existing pay helpers", async () => {
    const src = readFileSync(
      join(root, "app/frontend/lib/historyRepeatAdapter.js"),
      "utf8"
    )
    assert.match(src, /export function historyOrderItemsToRepeatItems/)
    assert.match(src, /export async function createOrderFromHistoryOrder/)
    assert.match(src, /export async function runHistoryRepeatPayFlow/)
    assert.match(src, /createRepeatInlineOrder|addToCart/)
    assert.match(src, /runRepeatWidgetPayFlow/)
    assert.match(src, /patchRepeatInlinePayUi|repeatInlinePayUi/)
    // must not invent a second T-Bank client
    assert.doesNotMatch(src, /tinkoff|stripe|TBankAdapter/i)
  })

  it("maps historical order lines to product_id + modifiers + qty", async () => {
    const { historyOrderItemsToRepeatItems } = await import(
      "../../app/frontend/lib/historyRepeatAdapter.js"
    )
    const mapped = historyOrderItemsToRepeatItems({
      id: "hist-1",
      items: [
        {
          product_id: "p1",
          quantity: 2,
          selected_modifiers: [ { id: "m1", price: 10 } ],
          product_name: "Латте"
        },
        { product_id: "p2", quantity: 1, selected_modifiers: [], product_name: "Круассан" }
      ]
    })
    assert.equal(mapped.length, 2)
    assert.equal(mapped[0].product_id, "p1")
    assert.equal(mapped[0].quantity, 2)
    assert.deepEqual(mapped[0].modifier_options.selected_modifiers, [
      { id: "m1", price: 10 }
    ])
    assert.equal(mapped[1].product_id, "p2")
  })

  it("createOrderFromHistoryOrder clears cart, adds all lines, POSTs new order; does not PATCH historical", async () => {
    const mod = await import("../../app/frontend/lib/historyRepeatAdapter.js")
    const calls = []
    const api = async (path, opts = {}) => {
      calls.push({ path, method: opts.method || "GET", body: opts.body })
      if (path === "/cart" && opts.method === "DELETE") return {}
      if (path === "/orders" && opts.method === "POST") {
        return { order_id: "new-99", id: "new-99" }
      }
      throw new Error(`unexpected ${opts.method} ${path}`)
    }
    const addCalls = []
    const { orderId } = await mod.createOrderFromHistoryOrder(
      {
        id: "hist-1",
        items: [
          { product_id: "p1", quantity: 1, selected_modifiers: [] },
          { product_id: "p2", quantity: 2, selected_modifiers: [] }
        ]
      },
      {
        api,
        loadProfile: () => ({ name: "Test", email: "t@test.com" }),
        addToCartFn: async (payload) => {
          addCalls.push(payload)
          return {}
        }
      }
    )

    assert.equal(orderId, "new-99")
    assert.equal(addCalls.length, 2)
    assert.equal(addCalls[1].product_id, "p2")
    assert.equal(addCalls[1].quantity, 2)
    assert.ok(calls.some((c) => c.path === "/cart" && c.method === "DELETE"))
    assert.ok(calls.some((c) => c.path === "/orders" && c.method === "POST"))
    assert.ok(!calls.some((c) => String(c.path).includes("hist-1")))
    const post = calls.find((c) => c.path === "/orders" && c.method === "POST")
    const body = JSON.parse(post.body)
    assert.equal(body.defer_payment_init, true)
    assert.equal(body.email, "t@test.com")
    assert.equal(body.name, "Test")
  })
})

describe("TASK_124 — history repeat without local name/email", () => {
  const histOrder = {
    id: "hist-1",
    items: [ { product_id: "p1", quantity: 1, selected_modifiers: [] } ]
  }

  function stubApi(calls, { postImpl } = {}) {
    return async (path, opts = {}) => {
      calls.push({ path, method: opts.method || "GET", body: opts.body })
      if (path === "/cart" && opts.method === "DELETE") return {}
      if (path === "/orders" && opts.method === "POST") {
        if (postImpl) return postImpl()
        return { order_id: "new-99", id: "new-99" }
      }
      throw new Error(`unexpected ${opts.method} ${path}`)
    }
  }

  it("Subtask 1: no localStorage profile still creates order", async () => {
    const mod = await import("../../app/frontend/lib/historyRepeatAdapter.js")
    const calls = []
    const { orderId } = await mod.createOrderFromHistoryOrder(histOrder, {
      api: stubApi(calls),
      loadProfile: () => null,
      addToCartFn: async () => ({})
    })
    assert.equal(orderId, "new-99")
    assert.ok(calls.some((c) => c.path === "/orders" && c.method === "POST"))
    const body = JSON.parse(calls.find((c) => c.path === "/orders" && c.method === "POST").body)
    assert.equal(body.email, undefined)
    assert.equal(body.defer_payment_init, true)
  })

  it("Subtask 2: name without email still creates order", async () => {
    const mod = await import("../../app/frontend/lib/historyRepeatAdapter.js")
    const calls = []
    const { orderId } = await mod.createOrderFromHistoryOrder(histOrder, {
      api: stubApi(calls),
      loadProfile: () => ({ name: "Ann" }),
      addToCartFn: async () => ({})
    })
    assert.equal(orderId, "new-99")
    const body = JSON.parse(calls.find((c) => c.path === "/orders" && c.method === "POST").body)
    assert.equal(body.name, "Ann")
    assert.equal(body.email, undefined)
  })

  it("Subtask 6: receipt uses same adapter; missing email does not block", async () => {
    const src = readFileSync(join(root, "app/frontend/routes/OrderReceipt.svelte"), "utf8")
    assert.match(src, /runHistoryRepeatPayFlow/)
    const adapter = readFileSync(join(root, "app/frontend/lib/historyRepeatAdapter.js"), "utf8")
    assert.doesNotMatch(adapter, /profile_required/)
    assert.doesNotMatch(adapter, /Укажите имя и email в профиле/)
  })

  it("Subtask 8: real POST error is not masked as missing profile", async () => {
    const mod = await import("../../app/frontend/lib/historyRepeatAdapter.js")
    const calls = []
    await assert.rejects(
      () =>
        mod.createOrderFromHistoryOrder(histOrder, {
          api: stubApi(calls, {
            postImpl: () => {
              throw Object.assign(new Error("Не удалось создать заказ"), {
                httpStatus: 500,
                error_code: "server_error"
              })
            }
          }),
          loadProfile: () => null,
          addToCartFn: async () => ({})
        }),
      (err) => err.code !== "profile_required" && err.httpStatus === 500
    )
  })

  it("Subtask 7: Quick Repeat still requires local name and email", () => {
    const src = readFileSync(join(root, "app/frontend/lib/createRepeatInlineOrder.js"), "utf8")
    assert.match(src, /profile_required/)
    assert.match(src, /!profile\?\.email \|\| !profile\?\.name/)
  })
})

describe("TASK_94 Патч 1 — результат оплаты ЛК → Repeat", () => {
  const histOrder = {
    id: "hist-1",
    items: [
      { product_id: "p1", quantity: 1, selected_modifiers: [] },
      { product_id: "p2", quantity: 2, selected_modifiers: [] }
    ]
  }

  function payOut(state, extra = {}) {
    return {
      fsm: { state },
      state,
      statusText: "",
      errorText: state === "SUCCESS" ? "" : "Ошибка оплаты",
      showFallbackMethods: state !== "SUCCESS",
      showRetry: false,
      openPaymentSheet: false,
      savedCards: [ { id: "c1" }, { id: "c2" } ],
      resetAfterMs: 3000,
      error_code: state === "SUCCESS" ? "" : "1051",
      ...extra
    }
  }

  // TASK_121 Subtask 12–13: превью с теми же ценами — дальше поведение Патча 1 без изменений.
  const samePricesPreview = {
    order_id: "hist-1",
    items: [
      { product_id: "p1", quantity: 1, price: 100, unit_total: 100, line_total: 100, unavailable: false },
      { product_id: "p2", quantity: 2, price: 50, unit_total: 50, line_total: 100, unavailable: false }
    ],
    total: 200,
    previous_total: 200,
    previous_discount: 0
  }

  async function runWith(out) {
    const mod = await import("../../app/frontend/lib/historyRepeatAdapter.js")
    const store = await import("../../app/frontend/lib/repeatInlinePayUiStore.js")
    const navigate = mock.fn(async () => {})
    const openPaymentSheet = mock.fn(async () => {})
    const setTimeoutFn = mock.fn(() => 0)
    const result = await mod.runHistoryRepeatPayFlow({
      order: histOrder,
      api: async () => ({}),
      previewRepeat: async () => samePricesPreview,
      createOrder: async () => ({ orderId: "new-99" }),
      payFlow: async () => out,
      navigate,
      openPaymentSheet,
      setTimeoutFn
    })
    let ui
    const unsub = store.repeatInlinePayUi.subscribe((v) => { ui = v })
    unsub()
    return { result, navigate, openPaymentSheet, setTimeoutFn, ui }
  }

  it("CONFIRMED → главный экран `/`, таймеры не ставятся, inline UI сброшен", async () => {
    const r = await runWith(payOut("SUCCESS"))
    assert.equal(r.navigate.mock.callCount(), 1)
    assert.equal(r.navigate.mock.calls[0].arguments[0], "/")
    assert.equal(r.openPaymentSheet.mock.callCount(), 0)
    assert.equal(r.setTimeoutFn.mock.callCount(), 0, "reset-таймер после CONFIRMED не должен жить")
    assert.equal(r.ui.busy, false)
    assert.equal(r.ui.activeKey, null)
  })

  it("REJECTED → существующий экран оплаты (карты/СБП), не `/`", async () => {
    const r = await runWith(payOut("FALLBACK"))
    assert.equal(r.navigate.mock.callCount(), 0)
    assert.equal(r.openPaymentSheet.mock.callCount(), 1)
    const [item, opts] = r.openPaymentSheet.mock.calls[0].arguments
    assert.equal(item.product_id, "p1")
    assert.equal(opts?.preferNewCard, false, "сохранённые карты остаются доступны")
  })

  it("REJECTED → history activeKey не остаётся в общем store (Quick Repeat на `/` не подхватит)", async () => {
    const r = await runWith(payOut("FALLBACK"))
    assert.equal(r.ui.activeKey, null)
    assert.equal(r.ui.showFallbackMethods, false)
  })

  it("CANCELED → те же гарантии, что REJECTED", async () => {
    const r = await runWith(payOut("ERROR", { error_code: "CANCELED" }))
    assert.equal(r.navigate.mock.callCount(), 0)
    assert.equal(r.openPaymentSheet.mock.callCount(), 1)
  })

  it("нет карт (существующая ветка openPaymentSheet) → форма новой карты, не `/`", async () => {
    const r = await runWith(payOut("FALLBACK", { openPaymentSheet: true, savedCards: [] }))
    assert.equal(r.navigate.mock.callCount(), 0)
    assert.equal(r.openPaymentSheet.mock.callCount(), 1)
    assert.equal(r.openPaymentSheet.mock.calls[0].arguments[1]?.preferNewCard, true)
  })

  it("сеть/timeout (showRetry) → остаёмся с повтором, без навигации", async () => {
    const r = await runWith(payOut("ERROR", { showRetry: true, showFallbackMethods: false }))
    assert.equal(r.navigate.mock.callCount(), 0)
    assert.equal(r.openPaymentSheet.mock.callCount(), 0)
  })
})

describe("TASK_121 — проверка цен перед повтором из истории", () => {
  const histOrder = {
    id: "hist-1",
    items: [
      { product_id: "p1", quantity: 1, price: 100, line_total: 100, selected_modifiers: [] },
      { product_id: "p2", quantity: 2, price: 50, line_total: 100, selected_modifiers: [] }
    ],
    total: 200
  }

  function previewWith(over = {}) {
    return {
      order_id: "hist-1",
      items: [
        { product_id: "p1", quantity: 1, price: 100, unit_total: 100, line_total: 100, unavailable: false },
        { product_id: "p2", quantity: 2, price: 50, unit_total: 50, line_total: 100, unavailable: false }
      ],
      total: 200,
      previous_total: 200,
      previous_discount: 0,
      ...over
    }
  }

  async function readUi() {
    const store = await import("../../app/frontend/lib/repeatInlinePayUiStore.js")
    let v
    store.repeatInlinePayUi.subscribe((s) => { v = s })()
    return v
  }

  async function readNotice() {
    const check = await import("../../app/frontend/lib/historyRepeatPriceCheck.js")
    let v
    check.historyRepeatNotice.subscribe((s) => { v = s })()
    return v
  }

  beforeEach(async () => {
    const check = await import("../../app/frontend/lib/historyRepeatPriceCheck.js")
    check.dismissHistoryRepeatNotice()
  })

  it("превью запрашивается до DELETE /cart и до создания заказа (Subtask 1, 13)", async () => {
    const mod = await import("../../app/frontend/lib/historyRepeatAdapter.js")
    const calls = []
    const api = async (path, opts = {}) => {
      calls.push(`${opts.method || "GET"} ${path}`)
      if (path === "/orders/hist-1/repeat_preview") return previewWith()
      if (path === "/cart" && opts.method === "DELETE") return {}
      if (path === "/orders" && opts.method === "POST") return { order_id: "new-99" }
      throw new Error(`unexpected ${opts.method} ${path}`)
    }
    await mod.runHistoryRepeatPayFlow({
      order: histOrder,
      api,
      createOrder: (order, opts) =>
        mod.createOrderFromHistoryOrder(order, {
          ...opts,
          loadProfile: () => ({ name: "Test", email: "t@test.com" }),
          addToCartFn: async (p) => { calls.push(`ADD ${p.product_id}`) }
        }),
      payFlow: async () => ({ fsm: { state: "SUCCESS" } }),
      navigate: async () => {}
    })
    assert.equal(calls[0], "GET /orders/hist-1/repeat_preview")
    assert.ok(calls.indexOf("DELETE /cart") > 0)
    assert.ok(calls.indexOf("POST /orders") > calls.indexOf("DELETE /cart"))
  })

  for (const [name, preview, reason, text] of [
    [ "цены изменились", previewWith({ items: [ { product_id: "p1", quantity: 1, price: 100, unit_total: 120, line_total: 120, unavailable: false } ], total: 120, previous_total: 100 }), "prices", "Повторить заказ нельзя: цены изменились" ],
    [ "заказ по акции", previewWith({ previous_total: 11, previous_discount: 189 }), "promo", "Повторить заказ нельзя: он был оформлен по акции" ],
    [ "позиции нет в точке", previewWith({ items: [ { product_id: "p1", quantity: 1, price: 100, unit_total: null, line_total: null, unavailable: true } ], total: 0 }), "unavailable", "Повторить заказ нельзя: некоторых позиций нет в этой точке" ]
  ]) {
    it(`${name} → без корзины, заказа и оплаты; главная + сообщение (Subtask 3–6)`, async () => {
      const mod = await import("../../app/frontend/lib/historyRepeatAdapter.js")
      const apiCalls = []
      const createOrder = mock.fn(async () => ({ orderId: "new-99" }))
      const payFlow = mock.fn(async () => ({ fsm: { state: "SUCCESS" } }))
      const navigate = mock.fn(async () => {})
      const out = await mod.runHistoryRepeatPayFlow({
        order: histOrder,
        api: async (path, opts = {}) => { apiCalls.push(`${opts.method || "GET"} ${path}`); return {} },
        previewRepeat: async () => preview,
        createOrder,
        payFlow,
        navigate
      })
      assert.equal(out.repeatBlocked, reason)
      assert.equal(createOrder.mock.callCount(), 0)
      assert.equal(payFlow.mock.callCount(), 0)
      assert.ok(!apiCalls.some((c) => c.includes("/cart")), "корзина гостя не трогается")
      assert.equal(navigate.mock.callCount(), 1)
      assert.equal(navigate.mock.calls[0].arguments[0], "/")
      assert.deepEqual(await readNotice(), { reason, text })
      const ui = await readUi()
      assert.equal(ui.busy, false)
      assert.equal(ui.activeKey, null, "history:* не остаётся в общем store")
    })
  }

  it("ошибка превью → без заказа и перехода; текст для кнопки, кнопка снова доступна (Subtask 9)", async () => {
    const mod = await import("../../app/frontend/lib/historyRepeatAdapter.js")
    const createOrder = mock.fn(async () => ({ orderId: "new-99" }))
    const navigate = mock.fn(async () => {})
    await assert.rejects(
      mod.runHistoryRepeatPayFlow({
        order: histOrder,
        api: async () => ({}),
        previewRepeat: async () => { throw Object.assign(new Error("Server error"), { httpStatus: 500 }) },
        createOrder,
        payFlow: async () => ({}),
        navigate
      }),
      { message: "Не удалось проверить цены. Попробуйте ещё раз." }
    )
    assert.equal(createOrder.mock.callCount(), 0)
    assert.equal(navigate.mock.callCount(), 0)
    assert.equal(await readNotice(), null)
    const ui = await readUi()
    assert.equal(ui.busy, false)
    assert.equal(ui.activeKey, null)
    assert.equal(ui.errorText, "")
  })

  it("битый ответ превью — как ошибка превью", async () => {
    const mod = await import("../../app/frontend/lib/historyRepeatAdapter.js")
    const createOrder = mock.fn(async () => ({ orderId: "new-99" }))
    await assert.rejects(
      mod.runHistoryRepeatPayFlow({
        order: histOrder,
        api: async () => ({}),
        previewRepeat: async () => ({}),
        createOrder,
        payFlow: async () => ({}),
        navigate: async () => {}
      }),
      { message: "Не удалось проверить цены. Попробуйте ещё раз." }
    )
    assert.equal(createOrder.mock.callCount(), 0)
  })

  it("проверка не в общем widgetRepeatPayFlow и не в Quick Repeat (Subtask 13)", () => {
    for (const rel of [ "app/frontend/lib/widgetRepeatPayFlow.js", "app/frontend/components/RepeatSection.svelte", "app/frontend/lib/createRepeatInlineOrder.js" ]) {
      const src = readFileSync(join(root, rel), "utf8")
      assert.doesNotMatch(src, /repeat_preview|historyRepeatPriceCheck/, rel)
    }
  })
})

describe("TASK_94 Патч 1 — уход с экрана ЛК не оставляет history activeKey", () => {
  it("releaseHistoryRepeatUi сбрасывает history:* (не busy), чужой ключ не трогает", async () => {
    const mod = await import("../../app/frontend/lib/historyRepeatAdapter.js")
    const store = await import("../../app/frontend/lib/repeatInlinePayUiStore.js")
    const read = () => {
      let v
      store.repeatInlinePayUi.subscribe((s) => { v = s })()
      return v
    }

    store.patchRepeatInlinePayUi({ activeKey: "history:hist-1", busy: false, showRetry: true })
    mod.releaseHistoryRepeatUi()
    assert.equal(read().activeKey, null)

    store.patchRepeatInlinePayUi({ activeKey: "history:hist-1", busy: true })
    mod.releaseHistoryRepeatUi()
    assert.equal(read().activeKey, "history:hist-1", "идущую оплату не обрываем")

    store.patchRepeatInlinePayUi({ activeKey: "p1::", busy: false })
    mod.releaseHistoryRepeatUi()
    assert.equal(read().activeKey, "p1::", "Quick Repeat ключ не наш")
    store.resetRepeatInlinePayUi()
  })

  it("Profile и OrderReceipt вызывают releaseHistoryRepeatUi при unmount", () => {
    for (const rel of [ "app/frontend/routes/Profile.svelte", "app/frontend/routes/OrderReceipt.svelte" ]) {
      const src = readFileSync(join(root, rel), "utf8")
      assert.match(src, /releaseHistoryRepeatUi/, rel)
      assert.match(src, /return \(\) => \{[^}]*releaseHistoryRepeatUi\(\)/, rel)
    }
  })
})

describe("TASK_94 Патч 1 — regression: checkout и Quick Repeat вне ЛК", () => {
  it("Checkout успех по-прежнему через /payment-result, отказ — status=fail", () => {
    const src = readFileSync(join(root, "app/frontend/routes/Checkout.svelte"), "utf8")
    assert.match(src, /push\(`\/payment-result\?status=ok&order_id=\$\{orderId\}`\)/)
    assert.match(src, /push\(`\/payment-result\?status=fail&order_id=\$\{orderId\}`\)/)
    assert.doesNotMatch(src, /historyRepeatAdapter/)
  })

  it("RepeatSection (Quick Repeat) не использует навигацию ЛК-повтора", () => {
    const src = readFileSync(join(root, "app/frontend/components/RepeatSection.svelte"), "utf8")
    assert.doesNotMatch(src, /historyRepeatAdapter/)
    assert.match(src, /runRepeatWidgetPayFlow/)
  })
})
