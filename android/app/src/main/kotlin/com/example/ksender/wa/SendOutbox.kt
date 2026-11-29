package com.example.ksender.wa

import android.content.Context
import org.json.JSONObject
import java.io.File

/**
 * A small file that keeps every important sending event until Flutter has
 * saved it in its database.
 *
 * Why it exists: events sent live to Flutter are lost if the app was closed
 * or restarted while a batch was running. Every durable event is written
 * here FIRST, then sent live. Flutter saves the event, then acknowledges it
 * (ack). On the next app start Flutter reads whatever is still pending.
 */
object SendOutbox {
    private val lock = Any()
    private var lastSeq = 0L

    private fun file(context: Context) = File(context.filesDir, "send_outbox.jsonl")

    /** Stores one event and returns its sequence number (unique, increasing). */
    fun append(context: Context, event: Map<String, Any?>): Long {
        synchronized(lock) {
            val seq = maxOf(lastSeq + 1, System.currentTimeMillis())
            lastSeq = seq
            val line = JSONObject(event).put("seq", seq).toString()
            file(context).appendText(line + "\n")
            return seq
        }
    }

    /** Everything that was not acknowledged yet, oldest first. */
    fun pending(context: Context): List<Map<String, Any?>> {
        synchronized(lock) {
            val f = file(context)
            if (!f.exists()) return emptyList()
            val out = ArrayList<Map<String, Any?>>()
            f.forEachLine { line ->
                if (line.isNotBlank()) {
                    try {
                        out.add(toMap(JSONObject(line)))
                    } catch (_: Exception) {
                        // A damaged line cannot be recovered, so it is skipped.
                    }
                }
            }
            return out
        }
    }

    /** Removes the events Flutter has already saved. */
    fun ack(context: Context, seqs: Set<Long>) {
        if (seqs.isEmpty()) return
        synchronized(lock) {
            val f = file(context)
            if (!f.exists()) return

            val keep = ArrayList<String>()
            f.forEachLine { line ->
                try {
                    val seq = JSONObject(line).getLong("seq")
                    if (seq !in seqs) keep.add(line)
                } catch (_: Exception) {
                    // Damaged line: dropped.
                }
            }

            if (keep.isEmpty()) {
                f.delete()
                return
            }
            val content = keep.joinToString("\n", postfix = "\n")
            val tmp = File(f.parentFile, f.name + ".tmp")
            tmp.writeText(content)
            if (!tmp.renameTo(f)) {
                f.writeText(content)
                tmp.delete()
            }
        }
    }

    private fun toMap(o: JSONObject): Map<String, Any?> {
        val m = HashMap<String, Any?>()
        val keys = o.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            m[k] = if (o.isNull(k)) null else o.get(k)
        }
        return m
    }
}