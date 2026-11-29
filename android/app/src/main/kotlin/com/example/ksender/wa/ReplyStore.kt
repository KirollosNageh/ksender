package com.example.manager_app.wa

import android.content.Context
import org.json.JSONObject
import java.io.File

/**
 * Shared by the notification listener (writes) and MainActivity (reads).
 *  - watch list: the people we messaged (the only ones whose replies we keep)
 *  - queue: captured replies waiting for the Flutter side to save them
 */
object ReplyStore {
    private val lock = Any()
    private var phones: Map<String, Long> = emptyMap() // digits -> contact id
    private var names: Map<String, Long> = emptyMap()  // normalized name -> contact id
    private var loaded = false

    /** Called (on any thread) when a new reply was queued. */
    @Volatile
    var onChanged: (() -> Unit)? = null

    private fun watchFile(c: Context) = File(c.filesDir, "reply_watch.json")
    private fun queueFile(c: Context) = File(c.filesDir, "reply_queue.jsonl")

    private fun normalizeName(s: String) = s.trim().lowercase().replace(Regex("\\s+"), " ")

    /** Keeps only ASCII digits (also converts Arabic-Indic digits). */
    private fun asciiDigits(s: String): String {
        val sb = StringBuilder()
        for (ch in s) {
            val d = Character.digit(ch, 10)
            if (d >= 0) sb.append(('0' + d))
        }
        return sb.toString()
    }

    // -------------------------------------------------------- watch list

    /** entries: [{id, phone, name}] */
    fun setWatchList(context: Context, entries: List<Map<String, Any?>>) {
        val newPhones = HashMap<String, Long>()
        val newNames = HashMap<String, Long>()
        val nameCount = HashMap<String, Int>()

        for (e in entries) {
            val id = (e["id"] as? Number)?.toLong() ?: continue
            val phone = e["phone"] as? String
            if (!phone.isNullOrEmpty()) newPhones[phone] = id
            val name = normalizeName(e["name"] as? String ?: "")
            if (name.isNotEmpty()) {
                nameCount[name] = (nameCount[name] ?: 0) + 1
                newNames[name] = id
            }
        }
        // A name shared by several contacts is ambiguous: never match by name.
        newNames.keys.removeAll { (nameCount[it] ?: 0) > 1 }

        synchronized(lock) {
            phones = newPhones
            names = newNames
            loaded = true
            val root = JSONObject()
            root.put("phones", JSONObject(newPhones as Map<*, *>))
            root.put("names", JSONObject(newNames as Map<*, *>))
            watchFile(context).writeText(root.toString())
        }
    }

    private fun ensureLoaded(context: Context) {
        synchronized(lock) {
            if (loaded) return
            val f = watchFile(context)
            if (f.exists()) {
                try {
                    val root = JSONObject(f.readText())
                    phones = readMap(root.optJSONObject("phones"))
                    names = readMap(root.optJSONObject("names"))
                } catch (_: Exception) {
                    // A broken file just means an empty watch list.
                }
            }
            loaded = true
        }
    }

    private fun readMap(o: JSONObject?): Map<String, Long> {
        val m = HashMap<String, Long>()
        o?.keys()?.forEach { m[it] = o.getLong(it) }
        return m
    }

    /** Contact id for a WhatsApp conversation title, or null if we do not care. */
    fun match(context: Context, title: String): Long? {
        ensureLoaded(context)
        val digits = asciiDigits(title)
        val looksLikeNumber = digits.length >= 8 && title.none { it.isLetter() }
        synchronized(lock) {
            return if (looksLikeNumber) phones[digits] else names[normalizeName(title)]
        }
    }

    // ------------------------------------------------------------ queue

    fun enqueue(context: Context, contactId: Long, text: String, timeMs: Long) {
        val line = JSONObject()
            .put("contactId", contactId)
            .put("text", text)
            .put("time", timeMs)
            .toString()
        synchronized(lock) {
            val f = queueFile(context)
            if (f.exists() && f.length() > 2_000_000) f.delete() // Safety cap.
            f.appendText(line + "\n")
        }
        onChanged?.invoke()
    }

    /** Returns everything queued so far and empties the queue. */
    fun drain(context: Context): List<Map<String, Any>> {
        synchronized(lock) {
            val f = queueFile(context)
            if (!f.exists()) return emptyList()
            val out = ArrayList<Map<String, Any>>()
            f.forEachLine { line ->
                try {
                    val o = JSONObject(line)
                    out.add(
                        mapOf(
                            "contactId" to o.getLong("contactId"),
                            "text" to o.getString("text"),
                            "time" to o.getLong("time"),
                        )
                    )
                } catch (_: Exception) {
                    // Skip a broken line.
                }
            }
            f.delete()
            return out
        }
    }
}