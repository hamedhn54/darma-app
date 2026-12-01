package com.hamedhn.darma

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import org.json.JSONArray
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val attachmentChannel = "darma/attachments"
    private val bankSmsChannel = "darma/bank_sms"
    private var pendingSmsPermissionResult: MethodChannel.Result? = null
    private val smsPermissionRequestCode = 4107

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == smsPermissionRequestCode) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingSmsPermissionResult?.success(granted)
            pendingSmsPermissionResult = null
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, bankSmsChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasReceivePermission" -> result.success(
                        ContextCompat.checkSelfPermission(this, Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED
                    )
                    "requestReceivePermission" -> {
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else if (pendingSmsPermissionResult != null) {
                            result.error("PERMISSION_PENDING", "درخواست مجوز قبلی هنوز پاسخ داده نشده است", null)
                        } else {
                            pendingSmsPermissionResult = result
                            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.RECEIVE_SMS), smsPermissionRequestCode)
                        }
                    }
                    "drainReceivedSms" -> {
                        try {
                            val prefs = getSharedPreferences("darma_bank_sms", MODE_PRIVATE)
                            val queue = JSONArray(prefs.getString("pending_messages", "[]"))
                            val messages = ArrayList<Map<String, Any?>>()
                            for (index in 0 until queue.length()) {
                                val item = queue.optJSONObject(index) ?: continue
                                messages.add(mapOf(
                                    "id" to item.optString("id"),
                                    "sender" to item.optString("sender"),
                                    "body" to item.optString("body"),
                                    "timestamp" to item.optLong("timestamp")
                                ))
                            }
                            result.success(messages)
                        } catch (error: Exception) {
                            result.error("SMS_QUEUE_READ_FAILED", error.message, null)
                        }
                    }
                    "clearReceivedSmsQueue" -> {
                        getSharedPreferences("darma_bank_sms", MODE_PRIVATE)
                            .edit()
                            .remove("pending_messages")
                            .apply()
                        result.success(true)
                    }
                    "acknowledgeReceivedSms" -> {
                        val acknowledged = call.argument<List<String>>("ids")?.toSet() ?: emptySet()
                        val prefs = getSharedPreferences("darma_bank_sms", MODE_PRIVATE)
                        synchronized(BankSmsReceiver.LOCK) {
                            val queue = JSONArray(prefs.getString("pending_messages", "[]"))
                            val remaining = JSONArray()
                            for (index in 0 until queue.length()) {
                                val item = queue.optJSONObject(index) ?: continue
                                if (!acknowledged.contains(item.optString("id"))) {
                                    remaining.put(item)
                                }
                            }
                            prefs.edit().putString("pending_messages", remaining.toString()).apply()
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, attachmentChannel)
            .setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("INVALID_PATH", "مسیر فایل معتبر نیست", null)
                    return@setMethodCallHandler
                }
                val file = File(path)
                if (!file.isFile) {
                    result.error("FILE_NOT_FOUND", "فایل پیوست پیدا نشد", null)
                    return@setMethodCallHandler
                }
                try {
                    val extension = file.extension.lowercase()
                    val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "*/*"
                    val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, mime)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    startActivity(intent)
                    result.success(true)
                } catch (error: android.content.ActivityNotFoundException) {
                    result.error("NO_VIEWER", "برنامه‌ای برای بازکردن این نوع فایل نصب نیست", null)
                } catch (error: Exception) {
                    result.error("OPEN_FAILED", error.message, null)
                }
            }
    }
}
