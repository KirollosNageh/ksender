// package com.example.ksender

// import io.flutter.embedding.android.FlutterActivity

// class MainActivity : FlutterActivity()


package com.example.ksender

import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import com.example.ksender.wa.SendOutbox
import com.example.ksender.wa.WaAccessibilityService
import com.example.ksender.wa.WaBatchConfig
import com.example.ksender.wa.WaItem
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        const val METHOD_CHANNEL = "com.example.ksender/wa"
        const val EVENT_CHANNEL = "com.example.ksender/wa_events"

        private const val WHATSAPP = "com.whatsapp"
        private const val WHATSAPP_BUSINESS = "com.whatsapp.w4b"
        private val SUPPORTED_PACKAGES = setOf(WHATSAPP, WHATSAPP_BUSINESS)

        // Safety floor: a delay below this is almost certainly a mistake.
        private const val MIN_ALLOWED_DELAY_MS = 5_000L
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, METHOD_CHANNEL).setMethodCallHandler { call, result ->
            handle(call, result)
        }

        EventChannel(messenger, EVENT_CHANNEL).setStreamHandler(
            object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    WaAccessibilityService.onEvent = { event ->
                        try {
                            events?.success(event)
                        } catch (_: Exception) {
                            // Flutter is gone: durable events wait in SendOutbox.
                        }
                    }
                }

                override fun onCancel(arguments: Any?) {
                    WaAccessibilityService.onEvent = null
                }
            }
        )
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        WaAccessibilityService.onEvent = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // ---------------------------------------------------------- commands

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getSetupStatus" -> result.success(setupStatus())

                "openAccessibilitySettings" -> {
                    startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
                    result.success(true)
                }

                "openBatterySettings" -> {
                    startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                    result.success(true)
                }

                "startBatch" -> startBatch(call, result)

                "pauseBatch" ->
                    result.success(WaAccessibilityService.instance?.pause() ?: false)

                "resumeBatch" ->
                    result.success(WaAccessibilityService.instance?.resume() ?: false)

                "stopBatch" -> {
                    WaAccessibilityService.instance?.stop()
                    result.success(true)
                }

                "getBatchStatus" -> {
                    val service = WaAccessibilityService.instance
                    result.success(
                        mapOf(
                            "running" to (service?.isRunning ?: false),
                            "paused" to (service?.isPaused ?: false),
                            "batchId" to service?.activeBatchId,
                            "attemptId" to service?.activeAttemptId,
                        )
                    )
                }

                "getPendingEvents" -> result.success(SendOutbox.pending(applicationContext))

                "ackEvents" -> {
                    val seqs = (call.argument<List<Any?>>("seqs") ?: emptyList())
                        .mapNotNull { (it as? Number)?.toLong() }
                        .toSet()
                    SendOutbox.ack(applicationContext, seqs)
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            result.error("native_error", e.message, null)
        }
    }

    @Suppress("UNCHECKED_CAST")
    private fun startBatch(call: MethodCall, result: MethodChannel.Result) {
        val service = WaAccessibilityService.instance
        if (service == null) {
            result.error("accessibility_disabled", "Accessibility service is not running", null)
            return
        }

        val pkg = call.argument<String>("package")
        if (pkg == null || pkg !in SUPPORTED_PACKAGES) {
            result.error("invalid_package", "Unsupported WhatsApp package: $pkg", null)
            return
        }
        if (!isInstalled(pkg)) {
            result.error("app_not_installed", "$pkg is not installed", null)
            return
        }

        val batchId = call.argument<Number>("batchId")?.toLong()
        val rawItems = call.argument<List<Map<String, Any?>>>("items")
        if (batchId == null || rawItems.isNullOrEmpty()) {
            result.error("invalid_items", "A batch id and at least one item are required", null)
            return
        }

        val phonePattern = Regex("^\\d{8,15}$")
        val items = ArrayList<WaItem>()
        for (raw in rawItems) {
            val attemptId = (raw["attemptId"] as? Number)?.toLong()
            val contactId = (raw["contactId"] as? Number)?.toLong()
            val phone = raw["phone"] as? String
            val message = raw["message"] as? String
            if (attemptId == null || contactId == null || phone == null ||
                message.isNullOrBlank() || !phonePattern.matches(phone)
            ) {
                result.error("invalid_items", "An item has a missing or invalid field", null)
                return
            }
            items.add(WaItem(attemptId, contactId, phone, message))
        }

        val minDelay = (call.argument<Number>("minDelayMs")?.toLong() ?: 30_000L)
            .coerceAtLeast(MIN_ALLOWED_DELAY_MS)
        val maxDelay = (call.argument<Number>("maxDelayMs")?.toLong() ?: 60_000L)
            .coerceAtLeast(minDelay)
        val maxFailures = call.argument<Number>("maxConsecutiveFailures")?.toInt() ?: 3

        val config = WaBatchConfig(batchId, pkg, minDelay, maxDelay, maxFailures)
        if (!service.start(items, config)) {
            result.error("already_running", "A batch is already running", null)
            return
        }
        result.success(true)
    }

    // ----------------------------------------------------------- helpers

    private fun setupStatus(): Map<String, Any?> {
        val power = getSystemService(POWER_SERVICE) as PowerManager
        return mapOf(
            "accessibilityEnabled" to isAccessibilityEnabledInSettings(),
            "accessibilityConnected" to (WaAccessibilityService.instance != null),
            "messengerInstalled" to isInstalled(WHATSAPP),
            "businessInstalled" to isInstalled(WHATSAPP_BUSINESS),
            "ignoringBatteryOptimizations" to power.isIgnoringBatteryOptimizations(packageName),
            "sdkInt" to Build.VERSION.SDK_INT,
        )
    }

    /** True when the user switched our service on in Android settings. */
    private fun isAccessibilityEnabledInSettings(): Boolean {
        val enabled = Settings.Secure.getInt(
            contentResolver, Settings.Secure.ACCESSIBILITY_ENABLED, 0
        ) == 1
        if (!enabled) return false
        val list = Settings.Secure.getString(
            contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES
        ) ?: return false
        val me = ComponentName(this, WaAccessibilityService::class.java)
        return list.split(':').any { ComponentName.unflattenFromString(it) == me }
    }

    @Suppress("DEPRECATION")
    private fun isInstalled(pkg: String): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= 33) {
                packageManager.getPackageInfo(pkg, PackageManager.PackageInfoFlags.of(0))
            } else {
                packageManager.getPackageInfo(pkg, 0)
            }
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
    }
}