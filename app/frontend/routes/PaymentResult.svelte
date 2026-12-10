<script>
  import { onMount } from "svelte"
  import { push } from "svelte-spa-router"
  import { api } from "../lib/api.js"
  import {
    clearGuestOrderSession,
    reconnectGuestOrder,
    guestReconnectToken,
    saveGuestOrderSession
  } from "../lib/shopGuestSession.js"
  import {
    loadGuestProfile,
    loadReceiptEmail,
    saveReceiptEmail,
    clearReceiptEmail
  } from "../lib/shopGuestProfile.js"
  import { clearPaymentSession } from "../lib/tbankPayment.js"
  import { clearPendingOrder } from "../lib/codeblackPendingOrder.js"
  import {
    pollSbpPaymentStatus,
    isSbpReturnSuccessStatus,
    resolveWaitingScreenTransition,
    checkOrderStatus,
    SBP_INCOMPLETE_MESSAGE,
    SBP_WAITING_FOR_BANK_MESSAGE,
    SBP_I_PAID_LABEL
  } from "../lib/shopSbpPay.js"
  import {
    CARD_INCOMPLETE_MESSAGE,
    CARD_WAITING_FOR_BANK_MESSAGE,
    CARD_I_PAID_LABEL
  } from "../lib/shopCardBankPay.js"
  import OrderSuccessEmailBlock from "../components/OrderSuccessEmailBlock.svelte"
  import { submitOrderEmail, resolveReceiptEmailPrefill } from "../lib/emailCollection.js"
  import { clearSubscriptionOfferCtaCache } from "../lib/subscriptionOfferCta.js"

  let status = $state("fail")
  let orderId = $state("")
  let payMethod = $state("") // card | sbp | ""
  let message = $state("")
  let err = $state(null)
  let loading = $state(true)
  let waitingForBank = $state(false)
  let checkingPaid = $state(false)
  let emailSubmitting = $state(false)
  let prefillEmail = $state("")
  let askReceiptEmail = $state(true)
  let reconnectToken = $state("")
  let transitionRunning = false

  const isCardFlow = $derived(payMethod === "card")
  const waitingMessage = $derived(
    isCardFlow ? CARD_WAITING_FOR_BANK_MESSAGE : SBP_WAITING_FOR_BANK_MESSAGE
  )
  const incompleteMessage = $derived(
    isCardFlow ? CARD_INCOMPLETE_MESSAGE : SBP_INCOMPLETE_MESSAGE
  )
  const iPaidLabel = $derived(isCardFlow ? CARD_I_PAID_LABEL : SBP_I_PAID_LABEL)

  /**
   * reconnect_token из hash → LS, затем убрать из адреса (history.replaceState).
   * @param {URLSearchParams} params
   */
  function captureReconnectTokenFromHash(params) {
    const hashToken = String(params.get("reconnect_token") || "").trim()
    if (hashToken) {
      saveGuestOrderSession(orderId, hashToken)
      reconnectToken = hashToken
      params.delete("reconnect_token")
      const qs = params.toString()
      const newHash = qs ? `#/payment-result?${qs}` : "#/payment-result"
      try {
        const path = `${window.location.pathname}${window.location.search}${newHash}`
        window.history.replaceState(null, "", path)
      } catch {
        /* ignore */
      }
      return
    }
    reconnectToken = guestReconnectToken() || ""
  }

  /** После успешной оплаты: финализировать сессию, но остаться на экране с email-блоком. */
  async function prepareSuccessScreen() {
    try {
      await pollSbpPaymentStatus(api, { orderId, reconnectToken })
    } catch (e) {
      if (e?.kind === "sbp_timeout" || e?.kind === "sbp_terminal") {
        message = e.message || incompleteMessage
        err = null
        status = "fail"
        return false
      }
      throw e
    }
    clearPendingOrder()
    clearGuestOrderSession()
    // Патч 1: после growth 11₽ eligible_for_subscription_offer может стать true — сбросить CTA-кэш.
    clearSubscriptionOfferCtaCache()
    waitingForBank = false
    status = "ok"
    return true
  }

  async function onIPaid() {
    if (!orderId || checkingPaid) return
    checkingPaid = true
    err = null
    try {
      const st = await checkOrderStatus(api, { orderId, reconnectToken })
      if (st === "CONFIRMED") {
        const ok = await prepareSuccessScreen()
        if (!ok) return
        await maybeAutoReturnToCatalog()
        return
      }
      if (st === "REJECTED" || st === "CANCELED") {
        waitingForBank = false
        message = incompleteMessage
        return
      }
      // PENDING — остаёмся на WAITING_FOR_BANK
    } catch (e) {
      err = e.message || incompleteMessage
    } finally {
      checkingPaid = false
    }
  }

  /** TASK_86 Патч 1: recovery сменил status на уже смонтированном WAITING-экране. */
  async function applyWaitingTransition(action) {
    if (transitionRunning) return
    transitionRunning = true
    err = null
    try {
      if (action === "success") {
        const ok = await prepareSuccessScreen()
        if (!ok) {
          waitingForBank = false
          return
        }
        await maybeAutoReturnToCatalog()
        return
      }
      clearPendingOrder()
      waitingForBank = false
      status = "fail"
      message = incompleteMessage
    } catch (e) {
      err = e.message || incompleteMessage
    } finally {
      transitionRunning = false
    }
  }

  function syncWaitingWithHash() {
    if (loading || !waitingForBank) return
    const params = new URLSearchParams(window.location.hash.split("?")[1] || "")
    const action = resolveWaitingScreenTransition({
      currentStatus: status,
      nextStatus: params.get("status"),
      currentOrderId: orderId,
      nextOrderId: params.get("order_id")
    })
    if (action !== "none") applyWaitingTransition(action)
  }

  async function handleEmailSubmit({ email, marketing_consent }) {
    emailSubmitting = true
    try {
      await submitOrderEmail(api, {
        orderId,
        email,
        marketing_consent,
        reconnect_token: reconnectToken || undefined
      })
      if (String(email || "").trim()) saveReceiptEmail(email)
      else clearReceiptEmail()
      askReceiptEmail = false
      err = null
      await new Promise((r) => setTimeout(r, 800))
      push("/")
    } catch (e) {
      err = e.message || "Не удалось сохранить email"
    } finally {
      emailSubmitting = false
    }
  }

  async function handleEmailSkip() {
    await new Promise((r) => setTimeout(r, 200))
    push("/")
  }

  /** #93: email уже известен — не ждать клик «В каталог»; при askReceiptEmail остаёмся на блоке (#71). */
  async function maybeAutoReturnToCatalog() {
    if (askReceiptEmail) return
    await handleEmailSkip()
  }

  onMount(() => {
    window.addEventListener("hashchange", syncWaitingWithHash)
    return () => window.removeEventListener("hashchange", syncWaitingWithHash)
  })

  onMount(async () => {
    const query = window.location.hash.split("?")[1] || ""
    const params = new URLSearchParams(query)
    status = params.get("status") || "fail"
    orderId = params.get("order_id") || ""
    payMethod = String(params.get("method") || "").toLowerCase()

    if (!orderId) {
      err = "Не найден заказ"
      loading = false
      return
    }

    captureReconnectTokenFromHash(params)
    const savedReceipt = loadReceiptEmail()
    const profile = loadGuestProfile()

    try {
      await reconnectGuestOrder(api)
      clearPaymentSession()

      // #71 Патч_2: server receipt_email первичен; LS / guest profile — fallback.
      let serverEmail = ""
      try {
        const remote = await api("profile")
        serverEmail = remote?.receipt_email || ""
      } catch {
        /* 401 гость / 4xx / 5xx — success screen не блокируем, только fallback */
      }
      const resolved = resolveReceiptEmailPrefill({
        serverEmail,
        localEmail: savedReceipt,
        guestEmail: profile?.email
      })
      prefillEmail = resolved.prefill
      askReceiptEmail = resolved.ask

      if (status === "waiting") {
        waitingForBank = true
        loading = false
        // hash мог смениться, пока шёл reconnect/profile
        syncWaitingWithHash()
        return
      }

      // success / ok / ok_sbp — email-блок если нужен; иначе авто #/ (#93)
      if (status === "ok" || status === "ok_sbp" || isSbpReturnSuccessStatus(status)) {
        const ok = await prepareSuccessScreen()
        loading = false
        if (ok) await maybeAutoReturnToCatalog()
        return
      }

      if (status === "cancel") {
        clearPendingOrder()
        message = incompleteMessage
      } else {
        try {
          const abandonQ = reconnectToken
            ? `?reconnect_token=${encodeURIComponent(reconnectToken)}`
            : ""
          await api(`/orders/${orderId}/abandon${abandonQ}`, { method: "POST" })
        } catch {
          /* abandon best-effort */
        }
        clearPendingOrder()
        message = incompleteMessage
      }
    } catch (e) {
      if (e?.kind === "sbp_timeout" || e?.kind === "sbp_terminal") {
        message = e.message || incompleteMessage
        err = null
      } else {
        err = e.message || incompleteMessage
      }
    } finally {
      loading = false
    }
  })
</script>

{#if loading}
  <div class="py-8 text-center" data-testid="payment-result-loading">
    <p class="text-[#a0a0a0]">Проверяем оплату…</p>
  </div>
{:else if waitingForBank}
  <div class="py-8 text-center font-mono" data-testid="payment-waiting-for-bank">
    <p class="mb-6 text-[#a0a0a0]">{waitingMessage}</p>
    {#if err}
      <p class="mb-4 text-red-400" role="alert">{err}</p>
    {/if}
    <button
      type="button"
      class="border border-[#333] px-4 py-2 text-[#e0e0e0] hover:border-[#666]"
      data-testid="payment-i-paid"
      disabled={checkingPaid}
      onclick={onIPaid}
    >
      [ {checkingPaid ? "…" : iPaidLabel} ]
    </button>
  </div>
{:else if status === "ok" || status === "ok_sbp"}
  <div class="py-8" data-testid="payment-result-success">
    <div class="mb-4 text-center">
      <p class="text-lg font-medium text-green-400">✔ Чек сформирован</p>
    </div>

    {#if askReceiptEmail}
      <OrderSuccessEmailBlock
        {orderId}
        email={prefillEmail}
        marketingConsent={false}
        loading={emailSubmitting}
        onSubmit={handleEmailSubmit}
        onSkip={handleEmailSkip}
      />
    {:else}
      <div class="mt-4 text-center">
        <button
          type="button"
          class="text-[#ff8c42]"
          data-testid="payment-result-continue"
          onclick={handleEmailSkip}
        >
          В каталог
        </button>
      </div>
    {/if}

    {#if err}
      <p class="mt-4 text-sm text-red-400" role="alert">{err}</p>
    {/if}
  </div>
{:else if err}
  <p class="mb-4 text-red-400" role="alert">{err}</p>
  <button type="button" class="text-[#ff8c42]" onclick={() => push("/orders")}>История заказов</button>
{:else}
  <div class="py-8 text-center" data-testid="payment-result-incomplete">
    <p class="mb-4 text-[#a0a0a0]">{message}</p>
    <button type="button" class="text-[#ff8c42]" onclick={() => push("/")}>В каталог</button>
  </div>
{/if}
