package ir.apexrush.game

import androidx.activity.ComponentActivity
import ir.cafebazaar.poolakey.Connection
import ir.cafebazaar.poolakey.ConnectionState
import ir.cafebazaar.poolakey.Payment
import ir.cafebazaar.poolakey.config.PaymentConfiguration
import ir.cafebazaar.poolakey.config.SecurityCheck
import ir.cafebazaar.poolakey.request.PurchaseRequest

class StoreBilling(private val activity: ComponentActivity) {
    companion object {
        private const val BAZAAR_RSA_KEY =
            "MIHNMA0GCSqGSIb3DQEBAQUAA4G7ADCBtwKBrwCJ8eqVar/QY+R7fyYr02s7GQjjKRYvcAxrKMLNFGRRpnjem6Dbi6kg/u/RHAFYaZNREhfgfHqEpPDn6vjKT1P/hCqp1ZN0HeDV7APgBV8Wq2D6lTjdq2pwV4mSuad1UEaELwuYMIWpT7U0QH5tJjUzl4P6ro46lt3YkWajsNg9eslIwYVqG7Uon7EYh0sADpcqwOTjq+cOHt5xeaa0hO4MJjZOVcLNVSKOt6WjnWMCAwEAAQ=="
    }

    private var payment: Payment? = null
    private var paymentConnection: Connection? = null
    private var isConnecting = false
    private val pendingCallbacks = mutableListOf<(Boolean, String?) -> Unit>()

    private fun flushCallbacks(ok: Boolean, err: String?) {
        val list = pendingCallbacks.toList()
        pendingCallbacks.clear()
        isConnecting = false
        for (cb in list) cb(ok, err)
    }

    private fun ensureConnected(onReady: (Boolean, String?) -> Unit) {
        val pay = payment ?: Payment(
            context = activity,
            config = PaymentConfiguration(
                localSecurityCheck = SecurityCheck.Enable(rsaPublicKey = BAZAAR_RSA_KEY)
            )
        ).also { payment = it }

        if (paymentConnection?.getState() == ConnectionState.Connected) {
            onReady(true, null)
            return
        }

        pendingCallbacks.add(onReady)
        if (isConnecting) return
        isConnecting = true

        try {
            paymentConnection?.disconnect()
        } catch (_: Throwable) {}
        paymentConnection = null

        var conn: Connection? = null
        conn = pay.connect {
            connectionSucceed {
                activity.runOnUiThread {
                    if (isConnecting) flushCallbacks(true, null)
                }
            }
            connectionFailed { throwable ->
                activity.runOnUiThread {
                    if (paymentConnection === conn) paymentConnection = null
                    if (isConnecting) {
                        flushCallbacks(false, throwable.message ?: "اتصال به کافه‌بازار برقرار نشد. مطمئن شوید برنامه کافه‌بازار نصب است.")
                    }
                }
            }
            disconnected {
                activity.runOnUiThread {
                    if (paymentConnection === conn) paymentConnection = null
                    if (isConnecting) flushCallbacks(false, "اتصال به کافه‌بازار قطع شد")
                }
            }
        }
        paymentConnection = conn
    }

    fun purchaseProduct(sku: String, payload: String, reply: (Map<String, Any?>) -> Unit) {
        ensureConnected { ok, err ->
            if (!ok || payment == null) {
                reply(mapOf("ok" to false, "status" to "connect_failed", "message" to (err ?: "خطا در اتصال به کافه‌بازار")))
                return@ensureConnected
            }
            payment!!.purchaseProduct(
                registry = activity.activityResultRegistry,
                request = PurchaseRequest(
                    productId = sku,
                    payload = payload,
                    dynamicPriceToken = null
                )
            ) {
                failedToBeginFlow { t ->
                    reply(mapOf("ok" to false, "status" to "begin_failed", "message" to (t.message ?: "شروع درگاه کافه‌بازار ناموفق بود")))
                }
                purchaseSucceed { info ->
                    reply(
                        mapOf(
                            "ok" to true,
                            "status" to "purchased",
                            "sku" to info.productId,
                            "purchaseToken" to info.purchaseToken,
                            "orderId" to info.orderId,
                            "dataSignature" to info.dataSignature,
                            "originalJson" to info.originalJson
                        )
                    )
                }
                purchaseCanceled {
                    reply(mapOf("ok" to false, "status" to "canceled", "message" to "پرداخت توسط شما لغو شد"))
                }
                purchaseFailed { t ->
                    reply(mapOf("ok" to false, "status" to "failed", "message" to (t.message ?: "پرداخت ناموفق بود")))
                }
            }
        }
    }

    fun queryPurchased(reply: (Map<String, Any?>) -> Unit) {
        ensureConnected { ok, err ->
            if (!ok || payment == null) {
                reply(mapOf("ok" to false, "message" to (err ?: "خطا در اتصال به کافه‌بازار"), "skus" to emptyList<String>()))
                return@ensureConnected
            }
            payment!!.getPurchasedProducts {
                querySucceed { list ->
                    val skus = list.map { it.productId }
                    val details = list.map {
                        mapOf(
                            "sku" to it.productId,
                            "purchaseToken" to it.purchaseToken,
                            "orderId" to it.orderId,
                            "dataSignature" to it.dataSignature,
                            "originalJson" to it.originalJson
                        )
                    }
                    reply(mapOf("ok" to true, "skus" to skus, "purchases" to details))
                }
                queryFailed { t ->
                    reply(mapOf("ok" to false, "message" to (t.message ?: "بررسی خریدها ناموفق بود"), "skus" to emptyList<String>()))
                }
            }
        }
    }

    fun dispose() {
        try {
            paymentConnection?.disconnect()
        } catch (_: Throwable) {}
        paymentConnection = null
    }
}
