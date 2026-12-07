package ir.apexrush.game

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import ir.cafebazaar.poolakey.Connection
import ir.cafebazaar.poolakey.ConnectionState
import ir.cafebazaar.poolakey.Payment
import ir.cafebazaar.poolakey.config.PaymentConfiguration
import ir.cafebazaar.poolakey.config.SecurityCheck
import ir.cafebazaar.poolakey.request.PurchaseRequest
import java.security.MessageDigest

class MainActivity : FlutterFragmentActivity() {
    companion object {
        private const val BAZAAR_RSA_KEY =
            "MIHNMA0GCSqGSIb3DQEBAQUAA4G7ADCBtwKBrwCJ8eqVar/QY+R7fyYr02s7GQjjKRYvcAxrKMLNFGRRpnjem6Dbi6kg/u/RHAFYaZNREhfgfHqEpPDn6vjKT1P/hCqp1ZN0HeDV7APgBV8Wq2D6lTjdq2pwV4mSuad1UEaELwuYMIWpT7U0QH5tJjUzl4P6ro46lt3YkWajsNg9eslIwYVqG7Uon7EYh0sADpcqwOTjq+cOHt5xeaa0hO4MJjZOVcLNVSKOt6WjnWMCAwEAAQ=="
    }

    private var payment: Payment? = null
    private var paymentConnection: Connection? = null
    private var isConnectingBazaar = false
    private val pendingConnectCallbacks = mutableListOf<(Boolean, String?) -> Unit>()

    private fun flushConnectCallbacks(ok: Boolean, err: String?) {
        val list = pendingConnectCallbacks.toList()
        pendingConnectCallbacks.clear()
        isConnectingBazaar = false
        for (cb in list) {
            cb(ok, err)
        }
    }

    private fun ensureBazaarConnected(onReady: (Boolean, String?) -> Unit) {
        val pay = payment ?: Payment(
            context = this,
            config = PaymentConfiguration(
                localSecurityCheck = SecurityCheck.Enable(rsaPublicKey = BAZAAR_RSA_KEY)
            )
        ).also { payment = it }

        if (paymentConnection?.getState() == ConnectionState.Connected) {
            onReady(true, null)
            return
        }

        pendingConnectCallbacks.add(onReady)
        if (isConnectingBazaar) return
        isConnectingBazaar = true

        try {
            paymentConnection?.disconnect()
        } catch (_: Throwable) {}
        paymentConnection = null

        var conn: Connection? = null
        conn = pay.connect {
            connectionSucceed {
                runOnUiThread {
                    if (isConnectingBazaar) {
                        flushConnectCallbacks(true, null)
                    }
                }
            }
            connectionFailed { throwable ->
                runOnUiThread {
                    if (paymentConnection === conn) {
                        paymentConnection = null
                    }
                    if (isConnectingBazaar) {
                        flushConnectCallbacks(
                            false,
                            throwable.message ?: "اتصال به کافه‌بازار برقرار نشد. مطمئن شوید برنامه کافه‌بازار نصب است."
                        )
                    }
                }
            }
            disconnected {
                runOnUiThread {
                    if (paymentConnection === conn) {
                        paymentConnection = null
                    }
                    if (isConnectingBazaar) {
                        flushConnectCallbacks(false, "اتصال به کافه‌بازار قطع شد")
                    }
                }
            }
        }
        paymentConnection = conn
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ir.arefazad.mini_racer/links")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openUrl" -> {
                        val url = call.argument<String>("url")?.trim()
                        if (!url.isNullOrEmpty() && (url.startsWith("https://") || url.startsWith("tg://"))) {
                            try {
                                val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(intent)
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        } else {
                            result.success(false)
                        }
                    }
                    "getDeviceHash" -> {
                        try {
                            val androidId = Settings.Secure.getString(
                                contentResolver,
                                Settings.Secure.ANDROID_ID
                            ) ?: ""
                            if (androidId.isEmpty()) {
                                result.success("")
                            } else {
                                val bytes = MessageDigest.getInstance("SHA-256")
                                    .digest(androidId.toByteArray(Charsets.UTF_8))
                                val hex = bytes.joinToString("") { "%02x".format(it) }
                                result.success(hex)
                            }
                        } catch (e: Exception) {
                            result.success("")
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ir.apexrush.game/billing")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "purchaseProduct" -> {
                        val sku = call.argument<String>("sku")?.trim() ?: ""
                        val payload = call.argument<String>("payload") ?: ""
                        if (sku.isEmpty()) {
                            result.success(mapOf("ok" to false, "status" to "invalid", "message" to "شناسه محصول نامعتبر است"))
                            return@setMethodCallHandler
                        }
                        ensureBazaarConnected { ok, err ->
                            if (!ok || payment == null) {
                                runOnUiThread {
                                    result.success(mapOf("ok" to false, "status" to "connect_failed", "message" to (err ?: "خطا در اتصال به کافه‌بازار")))
                                }
                                return@ensureBazaarConnected
                            }
                            var replied = false
                            fun replyOnce(map: Map<String, Any?>) {
                                runOnUiThread {
                                    if (!replied) {
                                        replied = true
                                        result.success(map)
                                    }
                                }
                            }
                            payment!!.purchaseProduct(
                                registry = activityResultRegistry,
                                request = PurchaseRequest(
                                    productId = sku,
                                    payload = payload,
                                    dynamicPriceToken = null
                                )
                            ) {
                                failedToBeginFlow { t ->
                                    replyOnce(mapOf("ok" to false, "status" to "begin_failed", "message" to (t.message ?: "شروع درگاه کافه‌بازار ناموفق بود")))
                                }
                                purchaseSucceed { info ->
                                    replyOnce(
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
                                    replyOnce(mapOf("ok" to false, "status" to "canceled", "message" to "پرداخت توسط شما لغو شد"))
                                }
                                purchaseFailed { t ->
                                    replyOnce(mapOf("ok" to false, "status" to "failed", "message" to (t.message ?: "پرداخت ناموفق بود")))
                                }
                            }
                        }
                    }
                    "queryPurchased" -> {
                        var replied = false
                        fun replyOnce(payload: Map<String, Any?>) {
                            runOnUiThread {
                                if (!replied) {
                                    replied = true
                                    result.success(payload)
                                }
                            }
                        }
                        ensureBazaarConnected { ok, err ->
                            if (!ok || payment == null) {
                                replyOnce(mapOf("ok" to false, "message" to (err ?: "خطا در اتصال به کافه‌بازار"), "skus" to emptyList<String>()))
                                return@ensureBazaarConnected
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
                                    replyOnce(mapOf("ok" to true, "skus" to skus, "purchases" to details))
                                }
                                queryFailed { t ->
                                    replyOnce(mapOf("ok" to false, "message" to (t.message ?: "بررسی خریدها ناموفق بود"), "skus" to emptyList<String>()))
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        paymentConnection?.disconnect()
        paymentConnection = null
        super.onDestroy()
    }
}
