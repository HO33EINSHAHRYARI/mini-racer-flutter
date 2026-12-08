package ir.apexrush.game

import androidx.activity.ComponentActivity
import ir.myket.billingclient.IabHelper

class StoreBilling(private val activity: ComponentActivity) {
    companion object {
        private const val MYKET_RSA_KEY =
            "MIGfMA0GCSqGSIb3DQEBAQUAA4GNADCBiQKBgQCUdIfLSbfHY8SAgxZHJvdbwXa/aCTiVYnrIZE1InpBXir3IXFsbRjCLPXtAtKbpzF4hoapi9Ifj8mPd4BFyN7ByN1Cm9AK22G0bK37EDYxeV6Tov4ONxajBhJMpEFeblt0YwmZlkthb/60xH7FLEQBsKfJK4F708UwtolaGuSMUQIDAQAB"
    }

    private var helper: IabHelper? = null
    private var isSetupDone = false
    private var isConnecting = false
    private var isOpInProgress = false
    private val pendingCallbacks = mutableListOf<(Boolean, String?) -> Unit>()

    private fun flushCallbacks(ok: Boolean, err: String?) {
        val list = pendingCallbacks.toList()
        pendingCallbacks.clear()
        isConnecting = false
        for (cb in list) cb(ok, err)
    }

    private fun ensureConnected(onReady: (Boolean, String?) -> Unit) {
        if (helper != null && isSetupDone) {
            onReady(true, null)
            return
        }
        pendingCallbacks.add(onReady)
        if (isConnecting) return
        isConnecting = true

        try {
            helper?.dispose()
        } catch (_: Throwable) {}

        val h = IabHelper(activity, MYKET_RSA_KEY)
        helper = h
        try {
            h.startSetup { result ->
                activity.runOnUiThread {
                    if (result.isSuccess) {
                        isSetupDone = true
                        flushCallbacks(true, null)
                    } else {
                        isSetupDone = false
                        flushCallbacks(
                            false,
                            result.message ?: "اتصال به مایکت برقرار نشد. مطمئن شوید برنامه مایکت نصب است."
                        )
                    }
                }
            }
        } catch (t: Throwable) {
            isSetupDone = false
            flushCallbacks(false, t.message ?: "خطا در اتصال به مایکت")
        }
    }

    fun purchaseProduct(sku: String, payload: String, reply: (Map<String, Any?>) -> Unit) {
        if (isOpInProgress) {
            reply(mapOf("ok" to false, "status" to "busy", "message" to "یک عملیات پرداخت در حال انجام است؛ چند لحظه صبر کنید."))
            return
        }
        ensureConnected { ok, err ->
            val h = helper
            if (!ok || h == null) {
                reply(mapOf("ok" to false, "status" to "connect_failed", "message" to (err ?: "خطا در اتصال به مایکت")))
                return@ensureConnected
            }
            if (isOpInProgress) {
                reply(mapOf("ok" to false, "status" to "busy", "message" to "یک عملیات پرداخت در حال انجام است؛ چند لحظه صبر کنید."))
                return@ensureConnected
            }
            isOpInProgress = true
            val safePayload = payload.take(800)
            try {
                h.launchPurchaseFlow(activity, sku, { result, purchase ->
                    if (result.isSuccess && purchase != null) {
                        isOpInProgress = false
                        reply(
                            mapOf(
                                "ok" to true,
                                "status" to "purchased",
                                "sku" to purchase.sku,
                                "purchaseToken" to purchase.token,
                                "orderId" to purchase.orderId,
                                "dataSignature" to purchase.signature,
                                "originalJson" to purchase.originalJson
                            )
                        )
                    } else if (result.response == IabHelper.BILLING_RESPONSE_RESULT_ITEM_ALREADY_OWNED) {
                        h.queryInventoryAsync(false, listOf(sku)) { qRes, inv ->
                            isOpInProgress = false
                            val existing = inv?.getPurchase(sku)
                            if (qRes.isSuccess && existing != null) {
                                reply(
                                    mapOf(
                                        "ok" to true,
                                        "status" to "purchased",
                                        "sku" to existing.sku,
                                        "purchaseToken" to existing.token,
                                        "orderId" to existing.orderId,
                                        "dataSignature" to existing.signature,
                                        "originalJson" to existing.originalJson
                                    )
                                )
                            } else {
                                reply(mapOf("ok" to false, "status" to "already_owned", "message" to "این محصول قبلاً خریداری شده است؛ از دکمه بازیابی استفاده کنید."))
                            }
                        }
                    } else if (result.response == IabHelper.IABHELPER_USER_CANCELLED ||
                        result.response == IabHelper.BILLING_RESPONSE_RESULT_USER_CANCELED
                    ) {
                        isOpInProgress = false
                        reply(mapOf("ok" to false, "status" to "canceled", "message" to "پرداخت توسط شما لغو شد"))
                    } else {
                        isOpInProgress = false
                        reply(mapOf("ok" to false, "status" to "failed", "message" to (result.message ?: "پرداخت ناموفق بود")))
                    }
                }, safePayload)
            } catch (t: Throwable) {
                isOpInProgress = false
                reply(mapOf("ok" to false, "status" to "begin_failed", "message" to (t.message ?: "شروع درگاه مایکت ناموفق بود")))
            }
        }
    }

    fun queryPurchased(reply: (Map<String, Any?>) -> Unit) {
        if (isOpInProgress) {
            reply(mapOf("ok" to false, "message" to "یک عملیات پرداخت در حال انجام است", "skus" to emptyList<String>()))
            return
        }
        ensureConnected { ok, err ->
            val h = helper
            if (!ok || h == null) {
                reply(mapOf("ok" to false, "message" to (err ?: "خطا در اتصال به مایکت"), "skus" to emptyList<String>()))
                return@ensureConnected
            }
            if (isOpInProgress) {
                reply(mapOf("ok" to false, "message" to "یک عملیات پرداخت در حال انجام است", "skus" to emptyList<String>()))
                return@ensureConnected
            }
            isOpInProgress = true
            try {
                h.queryInventoryAsync(false, listOf("premium_pass", "vip_pass")) { result, inventory ->
                    isOpInProgress = false
                    if (result.isFailure || inventory == null) {
                        reply(mapOf("ok" to false, "message" to (result.message ?: "بررسی خریدها ناموفق بود"), "skus" to emptyList<String>()))
                        return@queryInventoryAsync
                    }
                    val owned = listOfNotNull(
                        inventory.getPurchase("premium_pass"),
                        inventory.getPurchase("vip_pass")
                    )
                    val skus = owned.map { it.sku }
                    val details = owned.map {
                        mapOf(
                            "sku" to it.sku,
                            "purchaseToken" to it.token,
                            "orderId" to it.orderId,
                            "dataSignature" to it.signature,
                            "originalJson" to it.originalJson
                        )
                    }
                    reply(mapOf("ok" to true, "skus" to skus, "purchases" to details))
                }
            } catch (t: Throwable) {
                isOpInProgress = false
                reply(mapOf("ok" to false, "message" to (t.message ?: "بررسی خریدها ناموفق بود"), "skus" to emptyList<String>()))
            }
        }
    }

    fun dispose() {
        try {
            helper?.dispose()
        } catch (_: Throwable) {}
        helper = null
        isSetupDone = false
        isOpInProgress = false
    }
}
