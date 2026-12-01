package com.hamedhn.darma

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest

class BankSmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        val messages = Telephony.Sms.Intents.getMessagesFromIntent(intent)
        if (messages.isEmpty()) return
        val sender = messages.firstOrNull()?.originatingAddress.orEmpty()
        val body = messages.joinToString(separator = "") { it.messageBody.orEmpty() }
        if (sender.isBlank() || body.isBlank()) return

        val timestamp = messages.first().timestampMillis
        val digest = MessageDigest.getInstance("SHA-256")
            .digest("$sender|$timestamp|$body".toByteArray())
            .joinToString("") { "%02x".format(it) }
        val preferences = context.getSharedPreferences("darma_bank_sms", Context.MODE_PRIVATE)
        synchronized(LOCK) {
            val queue = try {
                JSONArray(preferences.getString(KEY_QUEUE, "[]"))
            } catch (_: Exception) {
                JSONArray()
            }
            queue.put(JSONObject().apply {
                put("id", digest)
                put("sender", sender)
                put("body", body)
                put("timestamp", timestamp)
            })
            // Bound storage in case the user does not open the app for a long time.
            val bounded = JSONArray()
            val start = (queue.length() - MAX_PENDING).coerceAtLeast(0)
            for (index in start until queue.length()) bounded.put(queue.getJSONObject(index))
            preferences.edit().putString(KEY_QUEUE, bounded.toString()).commit()
        }
    }

    companion object {
        private const val KEY_QUEUE = "pending_messages"
        private const val MAX_PENDING = 300
        internal val LOCK = Any()
    }
}
