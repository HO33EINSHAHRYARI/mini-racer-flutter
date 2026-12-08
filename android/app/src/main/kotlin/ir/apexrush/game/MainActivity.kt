package ir.apexrush.game

import android.content.Intent
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class MainActivity : FlutterFragmentActivity() {
    private val storeBilling by lazy { StoreBilling(this) }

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
                    "getStore" -> {
                        result.success(BuildConfig.STORE)
                    }
                    "purchaseProduct" -> {
                        val sku = call.argument<String>("sku")?.trim() ?: ""
                        val payload = call.argument<String>("payload") ?: ""
                        if (sku.isEmpty()) {
                            result.success(mapOf("ok" to false, "status" to "invalid", "message" to "شناسه محصول نامعتبر است"))
                            return@setMethodCallHandler
                        }
                        var replied = false
                        storeBilling.purchaseProduct(sku, payload) { map ->
                            runOnUiThread {
                                if (!replied) {
                                    replied = true
                                    result.success(map)
                                }
                            }
                        }
                    }
                    "queryPurchased" -> {
                        var replied = false
                        storeBilling.queryPurchased { map ->
                            runOnUiThread {
                                if (!replied) {
                                    replied = true
                                    result.success(map)
                                }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        storeBilling.dispose()
        super.onDestroy()
    }
}
