// package com.example.manager_app.wa

// import android.accessibilityservice.AccessibilityService
// import android.content.Context
// import android.content.Intent
// import android.net.Uri
// import android.os.Bundle
// import android.os.PowerManager
// import android.os.SystemClock
// import android.view.accessibility.AccessibilityEvent
// import android.view.accessibility.AccessibilityNodeInfo
// import kotlinx.coroutines.CancellationException
// import kotlinx.coroutines.CoroutineScope
// import kotlinx.coroutines.Dispatchers
// import kotlinx.coroutines.Job
// import kotlinx.coroutines.SupervisorJob
// import kotlinx.coroutines.delay
// import kotlinx.coroutines.launch
// import kotlin.random.Random

// data class WaItem(val id: Long, val phone: String, val message: String)

// private data class SendResult(val ok: Boolean, val reason: String? = null)

// class WaAccessibilityService : AccessibilityService() {

//     private val scope = CoroutineScope(Dispatchers.Main + SupervisorJob())
//     private var runner: Job? = null
//     private var wakeLock: PowerManager.WakeLock? = null

//     companion object {
//         // Non-null only while the user has the service enabled in Settings.
//         @Volatile var instance: WaAccessibilityService? = null
//         // Wired to the EventChannel in MainActivity.
//         var onEvent: ((Map<String, Any?>) -> Unit)? = null
//     }

//     override fun onServiceConnected() {
//         super.onServiceConnected()
//         instance = this
//     }

//     override fun onAccessibilityEvent(event: AccessibilityEvent?) { /* we poll inside the coroutine */ }
//     override fun onInterrupt() {}

//     override fun onDestroy() {
//         runner?.cancel()
//         releaseScreenOn()
//         instance = null
//         super.onDestroy()
//     }

//     // ---------------------------------------------------------------- API

//     /** Sends one batch. Emits "sent"/"failed" per item, then "finished". */
//     fun start(items: List<WaItem>, pkg: String, minDelayMs: Long, maxDelayMs: Long) {
//         runner?.cancel()
//         runner = scope.launch {
//             acquireScreenOn()
//             try {
//                 emit("started", total = items.size)
//                 val hi = maxOf(maxDelayMs, minDelayMs + 1)
//                 for ((index, item) in items.withIndex()) {
//                     val result = try {
//                         sendOne(item, pkg)
//                     } catch (e: CancellationException) {
//                         throw e
//                     } catch (e: Exception) {
//                         SendResult(false, "exception")
//                     }
//                     emit(
//                         if (result.ok) "sent" else "failed",
//                         index = index, total = items.size,
//                         id = item.id, phone = item.phone, reason = result.reason
//                     )
//                     if (!result.ok) performGlobalAction(GLOBAL_ACTION_BACK) // close any stuck dialog/chat
//                     if (index < items.lastIndex) delay(Random.nextLong(minDelayMs, hi))
//                 }
//                 emit("finished", total = items.size)
//             } finally {
//                 releaseScreenOn()
//             }
//         }
//     }

//     fun stop() {
//         runner?.cancel()
//         emit("stopped")
//     }

//     /** Brings our own app back to the screen (used when a run ends). */
//     fun bringAppToFront() {
//         val intent = packageManager.getLaunchIntentForPackage(packageName) ?: return
//         intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
//         startActivity(intent)
//     }

//     // ------------------------------------------------------------- flow

//     private suspend fun sendOne(item: WaItem, pkg: String): SendResult {
//         // 0) If a previous chat is still open, leave it first
//         var tries = 0
//         while (findInput(pkg) != null && tries < 4) {
//             performGlobalAction(GLOBAL_ACTION_BACK)
//             delay(800)
//             tries++
//         }

//         // 1) Open the chat (no text here, we type it ourselves)
//         val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/${item.phone}"))
//             .setPackage(pkg)
//             .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
//         startActivity(intent)
//         delay(1500)

//         // 2) Wait for the input box (a "not on WhatsApp" dialog never shows one)
//         waitFor(10_000) { findInput(pkg) } ?: return SendResult(false, "chat_not_opened")
//         delay(Random.nextLong(600, 1200))

//                 // 3) Type character by character, a bit slower, like a person
//         val typed = StringBuilder()
//         for (cp in item.message.codePoints().toArray()) {
//             typed.appendCodePoint(cp)
//             val node = findInput(pkg) ?: return SendResult(false, "input_lost")
//             if (!setText(node, typed.toString())) return SendResult(false, "typing_failed")
//             // A slightly longer pause after a space or a new line
//             val extra = if (cp == ' '.code || cp == '\n'.code) Random.nextLong(60, 200) else 0L
//             delay(Random.nextLong(70, 180) + extra)
//         }
        
//         // // 3) Simulate typing in small chunks (code points keep emoji/Arabic intact)
//         // val codePoints = item.message.codePoints().toArray()
//         // var typedCount = 0
//         // while (typedCount < codePoints.size) {
//         //     typedCount = minOf(typedCount + Random.nextInt(2, 7), codePoints.size)
//         //     val node = findInput(pkg) ?: return SendResult(false, "input_lost")
//         //     if (!setText(node, String(codePoints, 0, typedCount))) {
//         //         return SendResult(false, "typing_failed")
//         //     }
//         //     delay(Random.nextLong(60, 160))
//         // }
//         // delay(Random.nextLong(400, 900))

//         // 4) Press send
//         val send = waitFor(4_000) { findSend(pkg) } ?: return SendResult(false, "send_button_not_found")
//         if (!send.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
//             return SendResult(false, "send_click_failed")
//         }

//         // 5) Give WhatsApp a moment to actually send
//         delay(1_500)
//         return SendResult(true)
//     }

//     // ---------------------------------------------------------- helpers

//     private fun findInput(pkg: String): AccessibilityNodeInfo? {
//         val root = rootInActiveWindow ?: return null
//         if (root.packageName?.toString() != pkg) return null
//         return root.findAccessibilityNodeInfosByViewId("$pkg:id/entry").firstOrNull()
//     }

//     private fun findSend(pkg: String): AccessibilityNodeInfo? {
//         val root = rootInActiveWindow ?: return null
//         if (root.packageName?.toString() != pkg) return null
//         root.findAccessibilityNodeInfosByViewId("$pkg:id/send").firstOrNull()?.let { return it }
//         for (label in listOf("Send", "إرسال")) {
//             root.findAccessibilityNodeInfosByText(label)
//                 .firstOrNull { it.isClickable }?.let { return it }
//         }
//         return null
//     }

//     private fun setText(node: AccessibilityNodeInfo, text: String): Boolean {
//         val args = Bundle().apply {
//             putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
//         }
//         return node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
//     }

//     private suspend fun <T> waitFor(timeoutMs: Long, block: () -> T?): T? {
//         val end = SystemClock.uptimeMillis() + timeoutMs
//         while (SystemClock.uptimeMillis() < end) {
//             block()?.let { return it }
//             delay(250)
//         }
//         return null
//     }

//     @Suppress("DEPRECATION")
//     private fun acquireScreenOn() {
//         if (wakeLock?.isHeld == true) return
//         val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
//         wakeLock = pm.newWakeLock(
//             PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
//             "manager_app:send"
//         ).apply { acquire(60 * 60 * 1000L) } // safety timeout; re-acquired for every batch
//     }

//     private fun releaseScreenOn() {
//         wakeLock?.let { if (it.isHeld) it.release() }
//         wakeLock = null
//     }

//     private fun emit(
//         status: String,
//         index: Int? = null,
//         total: Int? = null,
//         id: Long? = null,
//         phone: String? = null,
//         reason: String? = null
//     ) {
//         onEvent?.invoke(
//             mapOf(
//                 "status" to status, "index" to index, "total" to total,
//                 "id" to id, "phone" to phone, "reason" to reason
//             )
//         )
//     }
// }



// // package com.example.manager_app.wa // غيّر الـ package لاسم تطبيقك

// // import android.accessibilityservice.AccessibilityService
// // import android.content.Intent
// // import android.net.Uri
// // import android.os.Bundle
// // import android.os.SystemClock
// // import android.view.accessibility.AccessibilityEvent
// // import android.view.accessibility.AccessibilityNodeInfo
// // import kotlinx.coroutines.CancellationException
// // import kotlinx.coroutines.CoroutineScope
// // import kotlinx.coroutines.Dispatchers
// // import kotlinx.coroutines.Job
// // import kotlinx.coroutines.SupervisorJob
// // import kotlinx.coroutines.delay
// // import kotlinx.coroutines.launch
// // import kotlin.random.Random

// // data class WaItem(val phone: String, val message: String)

// // class WaAccessibilityService : AccessibilityService() {

// //     private val scope = CoroutineScope(Dispatchers.Main + SupervisorJob())
// //     private var runner: Job? = null

// //     companion object {
// //         // بتبقى non-null بس لما المستخدم يكون فعّل الخدمة من الإعدادات
// //         @Volatile var instance: WaAccessibilityService? = null
// //         // بيتم ربطها بالـ EventChannel في MainActivity
// //         var onEvent: ((Map<String, Any?>) -> Unit)? = null
// //     }

// //     override fun onServiceConnected() {
// //         super.onServiceConnected()
// //         instance = this
// //     }

// //     override fun onAccessibilityEvent(event: AccessibilityEvent?) { /* بنشتغل بالـ polling جوه الـ coroutine */ }
// //     override fun onInterrupt() {}

// //     override fun onDestroy() {
// //         runner?.cancel()
// //         instance = null
// //         super.onDestroy()
// //     }

// //     // ---------------------------------------------------------------- API

// //     fun start(items: List<WaItem>, pkg: String, minDelayMs: Long, maxDelayMs: Long) {
// //         runner?.cancel()
// //         runner = scope.launch {
// //             emit("started", total = items.size)
// //             for ((index, item) in items.withIndex()) {
// //                 val ok = try {
// //                     sendOne(item, pkg)
// //                 } catch (e: CancellationException) {
// //                     throw e
// //                 } catch (e: Exception) {
// //                     false
// //                 }
// //                 emit(if (ok) "sent" else "failed", index = index, total = items.size, phone = item.phone)
// //                 if (!ok) performGlobalAction(GLOBAL_ACTION_BACK) // اقفل أي dialog/شات عالق
// //                 if (index < items.lastIndex) delay(Random.nextLong(minDelayMs, maxDelayMs))
// //             }
// //             emit("finished", total = items.size)
// //         }
// //     }

// //     fun stop() {
// //         runner?.cancel()
// //         emit("stopped")
// //     }

// //     // ------------------------------------------------------------- الفلو

// //     // private suspend fun sendOne(item: WaItem, pkg: String): Boolean {
// //     //     // 1) افتح الشات من غير نص (النص هنكتبه بنفسنا عشان نحاكي الـ typing)
// //     //     val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/${item.phone}"))
// //     //         .setPackage(pkg)
// //     //         .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
// //     //     startActivity(intent)

// //     //     // 2) استنى خانة الكتابة (لو الرقم مش على واتساب هتظهر dialog وتفشل هنا)
// //     //     waitFor(10_000) { findInput(pkg) } ?: return false
// //     //     delay(Random.nextLong(600, 1200))

// //     //     // 3) محاكاة الكتابة حرف حرف (بنستخدم codePoints عشان الإيموجي والعربي)
// //     //     val typed = StringBuilder()
// //     //     for (cp in item.message.codePoints().toArray()) {
// //     //         typed.appendCodePoint(cp)
// //     //         val node = findInput(pkg) ?: return false
// //     //         if (!setText(node, typed.toString())) return false
// //     //         delay(Random.nextLong(40, 140))
// //     //     }
// //     //     delay(Random.nextLong(400, 900))

// //     //     // 4) اضغط إرسال
// //     //     val send = waitFor(4_000) { findSend(pkg) } ?: return false
// //     //     if (!send.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return false

// //     //     // 5) استنى الرسالة تتبعت (خانة الكتابة بتفضى)
// //     //     delay(1_500)
// //     //     return true
// //     // }

// //     // استبدل دالة sendOne القديمة بالكامل بالدالة دي داخل WaAccessibilityService.kt
// // // (الـ imports اللي فوق في الملف كافية، مفيش حاجة جديدة تضيفها)

// // private suspend fun sendOne(item: WaItem, pkg: String): Boolean {
// //     // 0) لو فيه شات قديم لسه مفتوح، اخرج منه الأول
// //     var tries = 0
// //     while (findInput(pkg) != null && tries < 4) {
// //         performGlobalAction(GLOBAL_ACTION_BACK)
// //         delay(800)
// //         tries++
// //     }

// //     // 1) افتح الشات الجديد من الصفر (من غير نص، لأننا هنكتبه بنفسنا)
// //     val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/${item.phone}"))
// //         .setPackage(pkg)
// //         .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
// //     startActivity(intent)
// //     delay(1500) // وقت كافي لفتح الشات الجديد

// //     // 2) استنى خانة الكتابة (لو الرقم مش على واتساب هتظهر dialog وتفشل هنا)
// //     waitFor(10_000) { findInput(pkg) } ?: return false
// //     delay(Random.nextLong(600, 1200))

// //     // 3) محاكاة الكتابة حرف حرف (codePoints عشان الإيموجي والعربي)
// //     val typed = StringBuilder()
// //     for (cp in item.message.codePoints().toArray()) {
// //         typed.appendCodePoint(cp)
// //         val node = findInput(pkg) ?: return false
// //         if (!setText(node, typed.toString())) return false
// //         delay(Random.nextLong(40, 140))
// //     }
// //     delay(Random.nextLong(400, 900))

// //     // 4) اضغط إرسال
// //     val send = waitFor(4_000) { findSend(pkg) } ?: return false
// //     if (!send.performAction(AccessibilityNodeInfo.ACTION_CLICK)) return false

// //     // 5) استنى الرسالة تتبعت
// //     delay(1_500)
// //     return true
// // }

// //     // --------------------------------------------------------- مساعدات

// //     private fun findInput(pkg: String): AccessibilityNodeInfo? {
// //         val root = rootInActiveWindow ?: return null
// //         if (root.packageName?.toString() != pkg) return null
// //         return root.findAccessibilityNodeInfosByViewId("$pkg:id/entry").firstOrNull()
// //     }

// //     private fun findSend(pkg: String): AccessibilityNodeInfo? {
// //         val root = rootInActiveWindow ?: return null
// //         if (root.packageName?.toString() != pkg) return null
// //         root.findAccessibilityNodeInfosByViewId("$pkg:id/send").firstOrNull()?.let { return it }
// //         for (label in listOf("Send", "إرسال")) {
// //             root.findAccessibilityNodeInfosByText(label)
// //                 .firstOrNull { it.isClickable }?.let { return it }
// //         }
// //         return null
// //     }

// //     private fun setText(node: AccessibilityNodeInfo, text: String): Boolean {
// //         val args = Bundle().apply {
// //             putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
// //         }
// //         return node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
// //     }

// //     private suspend fun <T> waitFor(timeoutMs: Long, block: () -> T?): T? {
// //         val end = SystemClock.uptimeMillis() + timeoutMs
// //         while (SystemClock.uptimeMillis() < end) {
// //             block()?.let { return it }
// //             delay(250)
// //         }
// //         return null
// //     }

// //     private fun emit(
// //         status: String, index: Int? = null, total: Int? = null, phone: String? = null
// //     ) {
// //         onEvent?.invoke(mapOf("status" to status, "index" to index, "total" to total, "phone" to phone))
// //     }
// // }


package com.example.ksender.wa

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.PowerManager
import android.os.SystemClock
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.random.Random

/**
 * One message to send.
 * [attemptId] is the row in send_attempts, [contactId] the row in contacts.
 * [phone] is digits only with the country code (e.g. 966538454228).
 */
data class WaItem(
    val attemptId: Long,
    val contactId: Long,
    val phone: String,
    val message: String,
)

/** Settings of one batch. [pkg] is com.whatsapp or com.whatsapp.w4b. */
data class WaBatchConfig(
    val batchId: Long,
    val pkg: String,
    val minDelayMs: Long,
    val maxDelayMs: Long,
    /** Stop the batch after this many technical failures in a row. 0 = never. */
    val maxConsecutiveFailures: Int,
)

/**
 * Result policy:
 *  SENT        -> the Send button was pressed and the message box was emptied.
 *                 This proves the send ACTION started, not that the message
 *                 was delivered.
 *  UNCONFIRMED -> the button was pressed but we could not confirm the box was
 *                 emptied. Needs a manual check.
 *  FAILED      -> the message was not sent.
 */
private enum class Outcome(val wire: String) {
    SENT("sent"),
    UNCONFIRMED("unconfirmed"),
    FAILED("failed"),
}

private data class SendResult(
    val outcome: Outcome,
    val reason: String? = null,
    val detail: String? = null,
)

private sealed class ChatState {
    object Ready : ChatState()
    object Timeout : ChatState()
    data class Dialog(val text: String) : ChatState()
}

class WaAccessibilityService : AccessibilityService() {

    private val scope = CoroutineScope(Dispatchers.Main + SupervisorJob())
    private var runner: Job? = null
    private var wakeLock: PowerManager.WakeLock? = null

    @Volatile private var paused = false
    @Volatile private var currentBatchId: Long? = null
    @Volatile private var currentItem: WaItem? = null
    @Volatile private var stopReason: String = "user"

    companion object {
        // Non-null only while the user has the service enabled in Settings.
        @Volatile var instance: WaAccessibilityService? = null

        // Wired to the EventChannel in MainActivity. Null when Flutter is not
        // listening: durable events are still kept in SendOutbox.
        var onEvent: ((Map<String, Any?>) -> Unit)? = null

        private val whitespace = Regex("\\s+")

        // Phrases of the WhatsApp dialog shown for a number that is not on
        // WhatsApp. These can change with the WhatsApp version and language.
        private val notOnWhatsappPhrases = listOf(
            "not on whatsapp",
            "isn't on whatsapp",
            "isn\u2019t on whatsapp",
            "is not on whatsapp",
            "not a whatsapp",
            "invalid",
            "غير صالح",
            "ليس على واتساب",
            "غير مسجل",
        )
    }

    override fun onServiceConnected() {
        super.onServiceConnected()
        instance = this
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) { /* we poll inside the coroutine */ }
    override fun onInterrupt() {}

    override fun onDestroy() {
        stopReason = "service_disconnected"
        runner?.cancel()
        releaseScreenOn()
        instance = null
        super.onDestroy()
    }

    // ---------------------------------------------------------------- API

    val isRunning: Boolean get() = runner?.isActive == true
    val isPaused: Boolean get() = isRunning && paused
    val activeBatchId: Long? get() = if (isRunning) currentBatchId else null
    val activeAttemptId: Long? get() = if (isRunning) currentItem?.attemptId else null

    /** Starts a batch. Returns false if one is already running. */
    fun start(items: List<WaItem>, config: WaBatchConfig): Boolean {
        if (isRunning) return false
        paused = false
        stopReason = "user"
        currentBatchId = config.batchId
        runner = scope.launch { runBatch(items, config) }
        return true
    }

    /** Takes effect BETWEEN messages: the message being sent is finished first. */
    fun pause(): Boolean {
        if (!isRunning || paused) return false
        paused = true
        return true
    }

    fun resume(): Boolean {
        if (!isRunning || !paused) return false
        paused = false
        return true
    }

    /** Stops the batch. The "stopped" event is emitted when the coroutine ends. */
    fun stop() {
        stopReason = "user"
        runner?.cancel()
    }

    /** Brings our own app back to the screen (used when a run ends). */
    fun bringAppToFront() {
        val intent = packageManager.getLaunchIntentForPackage(packageName) ?: return
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_REORDER_TO_FRONT)
        startActivity(intent)
    }

    // ------------------------------------------------------------- batch

    private suspend fun runBatch(items: List<WaItem>, config: WaBatchConfig) {
        var endStatus = "finished"
        var endReason: String? = null
        var consecutiveFailures = 0
        val hi = maxOf(config.maxDelayMs, config.minDelayMs + 1)
        // Long enough for one message plus the pause that follows it.
        val lockMs = maxOf(config.maxDelayMs, config.minDelayMs) + 5 * 60_000L

        try {
            emit("started", config.batchId, total = items.size)

            for ((index, item) in items.withIndex()) {
                awaitIfPaused(config.batchId, items.size)
                renewScreenOn(lockMs)

                currentItem = item
                // Saved before we touch WhatsApp, so a crash leaves a trace.
                emit("item_started", config.batchId, durable = true,
                    index = index, total = items.size, item = item)

                val result = try {
                    sendOne(item, config.pkg)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    SendResult(Outcome.FAILED, "exception", e.javaClass.simpleName)
                }

                emit(result.outcome.wire, config.batchId, durable = true,
                    index = index, total = items.size, item = item,
                    reason = result.reason, detail = result.detail)
                currentItem = null

                if (result.outcome != Outcome.SENT) {
                    performGlobalAction(GLOBAL_ACTION_BACK) // close any stuck dialog/chat
                }

                // A number that is not on WhatsApp is a problem with that
                // contact. Anything else failing repeatedly means something
                // is wrong with WhatsApp or the phone, so we stop.
                val technicalFailure =
                    result.outcome == Outcome.FAILED && result.reason != "not_on_whatsapp"
                consecutiveFailures = if (technicalFailure) consecutiveFailures + 1 else 0
                if (config.maxConsecutiveFailures > 0 &&
                    consecutiveFailures >= config.maxConsecutiveFailures
                ) {
                    endStatus = "stopped"
                    endReason = "too_many_failures"
                    break
                }

                if (index < items.lastIndex) {
                    delay(Random.nextLong(config.minDelayMs, hi))
                }
            }
        } catch (e: CancellationException) {
            endStatus = "stopped"
            endReason = stopReason
            throw e
        } catch (e: Exception) {
            endStatus = "stopped"
            endReason = "internal_error"
        } finally {
            // If a message was in progress, its attemptId is in this event so
            // Flutter can mark it "unconfirmed" (we cannot know if it left).
            emit(endStatus, config.batchId, durable = true,
                total = items.size, item = currentItem, reason = endReason)
            currentItem = null
            currentBatchId = null
            paused = false
            releaseScreenOn()
            bringAppToFront()
        }
    }

    private suspend fun awaitIfPaused(batchId: Long, total: Int) {
        if (!paused) return
        releaseScreenOn() // do not keep the screen on while paused
        emit("paused", batchId, total = total)
        while (paused) delay(300)
        emit("resumed", batchId, total = total)
        // The wake lock is renewed right after this call.
    }

    // ------------------------------------------------------------- flow

    private suspend fun sendOne(item: WaItem, pkg: String): SendResult {
        if (item.message.isBlank()) return SendResult(Outcome.FAILED, "empty_message")

        // 0) If a previous chat is still open, leave it first.
        var tries = 0
        while (findInput(pkg) != null && tries < 4) {
            performGlobalAction(GLOBAL_ACTION_BACK)
            delay(800)
            tries++
        }

        // 1) Open the chat (no text in the link: we set it ourselves).
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://wa.me/${item.phone}"))
            .setPackage(pkg)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
        startActivity(intent)
        delay(1500)

        // 2) Wait for the message box, or for a WhatsApp dialog.
        when (val state = waitForChat(pkg, 12_000)) {
            is ChatState.Dialog -> return dialogResult(state.text)
            ChatState.Timeout -> return SendResult(Outcome.FAILED, "chat_not_opened")
            ChatState.Ready -> Unit
        }
        delay(Random.nextLong(600, 1200))

        // 3) Type progressively, one Unicode code point at a time.
        val typed = StringBuilder()
        for (codePoint in item.message.codePoints().toArray()) {
            typed.appendCodePoint(codePoint)
            val input = findInput(pkg) ?: return SendResult(Outcome.FAILED, "input_lost")
            if (!setText(input, typed.toString())) {
                return SendResult(Outcome.FAILED, "typing_failed")
            }
            val extraDelay = if (codePoint == ' '.code || codePoint == '\n'.code) {
                Random.nextLong(80, 160)
            } else {
                0L
            }
            delay(Random.nextLong(120, 220) + extraDelay)
        }
        delay(500)

        // 4) Press send.
        val send = waitFor(4_000) { findSend(pkg) }
            ?: return SendResult(Outcome.FAILED, "send_button_not_found")
        if (!send.performAction(AccessibilityNodeInfo.ACTION_CLICK)) {
            return SendResult(Outcome.FAILED, "send_click_failed")
        }

        // 5) Check that the message box was emptied.
        return verifySent(pkg, item.message)
    }

    /**
     * After the click, the message box should be empty. We compare the start of
     * the text instead of the exact text, because WhatsApp may adjust spaces.
     */
    private suspend fun verifySent(pkg: String, message: String): SendResult {
        val prefix = normalize(message).take(20)
        val end = SystemClock.uptimeMillis() + 3_000
        var sawInput = false
        while (SystemClock.uptimeMillis() < end) {
            val node = findInput(pkg)
            if (node != null) {
                sawInput = true
                if (!normalize(node.text).contains(prefix)) return SendResult(Outcome.SENT)
            }
            delay(300)
        }
        return SendResult(
            Outcome.UNCONFIRMED,
            if (sawInput) "input_not_cleared" else "input_gone_after_send",
        )
    }

    private fun dialogResult(text: String): SendResult {
        val lower = text.lowercase()
        val notOnWhatsapp = notOnWhatsappPhrases.any { lower.contains(it) }
        return SendResult(
            Outcome.FAILED,
            if (notOnWhatsapp) "not_on_whatsapp" else "whatsapp_dialog",
            text.take(200),
        )
    }

    // ---------------------------------------------------------- helpers

    private fun findInput(pkg: String): AccessibilityNodeInfo? {
        val root = rootInActiveWindow ?: return null
        if (root.packageName?.toString() != pkg) return null
        return root.findAccessibilityNodeInfosByViewId("$pkg:id/entry").firstOrNull()
    }

    private fun findSend(pkg: String): AccessibilityNodeInfo? {
        val root = rootInActiveWindow ?: return null
        if (root.packageName?.toString() != pkg) return null
        root.findAccessibilityNodeInfosByViewId("$pkg:id/send").firstOrNull()?.let { return it }
        for (label in listOf("Send", "إرسال")) {
            root.findAccessibilityNodeInfosByText(label)
                .firstOrNull { it.isClickable }?.let { return it }
        }
        return null
    }

    /** The text of a WhatsApp dialog, if one is on the screen. */
    private fun findDialogText(pkg: String): String? {
        val root = rootInActiveWindow ?: return null
        if (root.packageName?.toString() != pkg) return null

        // Standard dialog message ids (platform dialog and app-compat dialog).
        for (id in listOf("android:id/message", "$pkg:id/message")) {
            val text = root.findAccessibilityNodeInfosByViewId(id)
                .firstOrNull()?.text?.toString()
            if (!text.isNullOrBlank()) return text
        }

        // Fallback: look through a limited number of nodes for a known phrase.
        val queue = ArrayDeque<AccessibilityNodeInfo>()
        queue.add(root)
        var visited = 0
        while (queue.isNotEmpty() && visited < 250) {
            val node = queue.removeFirst()
            visited++
            val text = node.text?.toString()
            if (!text.isNullOrBlank()) {
                val lower = text.lowercase()
                if (notOnWhatsappPhrases.any { lower.contains(it) }) return text
            }
            for (i in 0 until node.childCount) {
                node.getChild(i)?.let { queue.add(it) }
            }
        }
        return null
    }

    private suspend fun waitForChat(pkg: String, timeoutMs: Long): ChatState {
        val end = SystemClock.uptimeMillis() + timeoutMs
        while (SystemClock.uptimeMillis() < end) {
            if (findInput(pkg) != null) return ChatState.Ready
            findDialogText(pkg)?.let { return ChatState.Dialog(it) }
            delay(250)
        }
        return ChatState.Timeout
    }

    private fun setText(node: AccessibilityNodeInfo, text: String): Boolean {
        val args = Bundle().apply {
            putCharSequence(AccessibilityNodeInfo.ACTION_ARGUMENT_SET_TEXT_CHARSEQUENCE, text)
        }
        return node.performAction(AccessibilityNodeInfo.ACTION_SET_TEXT, args)
    }

    private suspend fun <T> waitFor(timeoutMs: Long, block: () -> T?): T? {
        val end = SystemClock.uptimeMillis() + timeoutMs
        while (SystemClock.uptimeMillis() < end) {
            block()?.let { return it }
            delay(250)
        }
        return null
    }

    private fun normalize(s: CharSequence?): String =
        s?.toString().orEmpty().replace(whitespace, " ").trim()

    /** Releases and re-acquires the lock, so it never expires in a long batch. */
    @Suppress("DEPRECATION")
    private fun renewScreenOn(timeoutMs: Long) {
        releaseScreenOn()
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(
            PowerManager.SCREEN_BRIGHT_WAKE_LOCK or PowerManager.ACQUIRE_CAUSES_WAKEUP,
            "ksender:send"
        ).apply {
            setReferenceCounted(false)
            acquire(timeoutMs)
        }
    }

    private fun releaseScreenOn() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
    }

    /**
     * Builds an event and sends it to Flutter.
     * [durable] events are also written to SendOutbox first, so they survive
     * an app restart. The event then carries its "seq" number for the ack.
     */
    private fun emit(
        status: String,
        batchId: Long?,
        durable: Boolean = false,
        index: Int? = null,
        total: Int? = null,
        item: WaItem? = null,
        reason: String? = null,
        detail: String? = null,
    ) {
        val event = HashMap<String, Any?>()
        event["status"] = status
        event["batchId"] = batchId
        event["index"] = index
        event["total"] = total
        event["attemptId"] = item?.attemptId
        event["contactId"] = item?.contactId
        event["phone"] = item?.phone
        event["reason"] = reason
        event["detail"] = detail
        event["time"] = System.currentTimeMillis()
        if (durable) {
            event["seq"] = SendOutbox.append(applicationContext, event)
        }
        onEvent?.invoke(event)
    }
}

