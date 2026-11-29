package com.example.manager_app.wa
import android.util.Log

import android.app.Notification
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

class WaNotificationListener : NotificationListenerService() {

    // WhatsApp re-posts the whole chat on every new message, so we remember the
    // latest captured messages to avoid queuing the same one twice.
    private val seen = object : LinkedHashMap<String, Boolean>(512, 0.75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<String, Boolean>?): Boolean =
            size > 500
    }

    // @Suppress("DEPRECATION")
    // override fun onNotificationPosted(sbn: StatusBarNotification?) {
    //     if (sbn == null) return
    //     if (sbn.packageName != "com.whatsapp" && sbn.packageName != "com.whatsapp.w4b") return

    //     val n = sbn.notification ?: return
    //     if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
    //     // Calls and system notices are not messages. (If no reply is ever
    //     // captured on your phone, try removing this line to investigate.)
    //     if (n.category != Notification.CATEGORY_MESSAGE) return
    //     val extras = n.extras ?: return
    //     if (extras.getBoolean(Notification.EXTRA_IS_GROUP_CONVERSATION, false)) return

    //     val title = (extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)
    //         ?: extras.getCharSequence(Notification.EXTRA_TITLE))?.toString() ?: return

    //     // Only people we messaged are kept; everything else is ignored right here.
    //     val contactId = ReplyStore.match(applicationContext, title) ?: return

    //     val messages = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
    //     if (messages != null && messages.isNotEmpty()) {
    //         for (item in messages) {
    //             val bundle = item as? Bundle ?: continue
    //             val text = bundle.getCharSequence("text")?.toString() ?: continue
    //             val sender = bundle.getCharSequence("sender")?.toString()
    //             if (sender != null && (sender.equals("You", true) || sender == "أنت")) continue
    //             capture(contactId, text, bundle.getLong("time", sbn.postTime))
    //         }
    //     } else {
    //         val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: return
    //         capture(contactId, text, sbn.postTime)
    //     }
    // }

        @Suppress("DEPRECATION")
    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        if (sbn.packageName != "com.whatsapp" && sbn.packageName != "com.whatsapp.w4b") return

        val n = sbn.notification ?: return
        val extras = n.extras ?: return
        val title = (extras.getCharSequence(Notification.EXTRA_CONVERSATION_TITLE)
            ?: extras.getCharSequence(Notification.EXTRA_TITLE))?.toString()

        Log.d(
            "WaReply",
            "posted title=$title category=${n.category} flags=${n.flags} " +
                "group=${extras.getBoolean(Notification.EXTRA_IS_GROUP_CONVERSATION, false)} " +
                "hasMessages=${extras.getParcelableArray(Notification.EXTRA_MESSAGES) != null}"
        )

        if (n.flags and Notification.FLAG_GROUP_SUMMARY != 0) { Log.d("WaReply", "skip: group summary"); return }
        // if (n.category != Notification.CATEGORY_MESSAGE) { Log.d("WaReply", "skip: category"); return }
        if (extras.getBoolean(Notification.EXTRA_IS_GROUP_CONVERSATION, false)) { Log.d("WaReply", "skip: group chat"); return }
        if (title == null) { Log.d("WaReply", "skip: no title"); return }

        val contactId = ReplyStore.match(applicationContext, title)
        if (contactId == null) { Log.d("WaReply", "skip: no match for '$title'"); return }
        Log.d("WaReply", "matched contact $contactId")

        val messages = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
        if (messages != null && messages.isNotEmpty()) {
            for (item in messages) {
                val bundle = item as? Bundle ?: continue
                val text = bundle.getCharSequence("text")?.toString() ?: continue
                val sender = bundle.getCharSequence("sender")?.toString()
                if (sender != null && (sender.equals("You", true) || sender == "أنت")) continue
                capture(contactId, text, bundle.getLong("time", sbn.postTime))
            }
                    } else {
            val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: return
            // Skip WhatsApp's own summary lines like "2 new messages".
            if (Regex("^\\d+ (new )?messages?.*", RegexOption.IGNORE_CASE).matches(text)) return
            capture(contactId, text, sbn.postTime)
        }
        // } else {
        //     val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString() ?: return
        //     capture(contactId, text, sbn.postTime)
        // }
    }

    private fun capture(contactId: Long, text: String, time: Long) {
        if (text.isBlank()) return
        if (seen.put("$contactId|$time|$text", true) != null) return
               Log.d("WaReply", "queued: $text")
        ReplyStore.enqueue(applicationContext, contactId, text, time)
    }
}