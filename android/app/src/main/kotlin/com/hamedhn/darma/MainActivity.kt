package com.hamedhn.darma

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.content.SharedPreferences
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
    private val smsChannel = "darma/bank_sms"
    private val smsPermissionRequest = 7304

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, smsChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "hasReceivePermission" -> result.success(
                        ContextCompat.checkSelfPermission(this, Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED
                    )
                    "requestReceivePermission" -> {
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else {
                            ActivityCompat.requestPermissions(this, arrayOf(Manifest.permission.RECEIVE_SMS), smsPermissionRequest)
                            result.success(false)
                        }
                    }
                    "drainReceivedSms" -> {
                        val prefs = getSharedPreferences("darma_bank_sms", MODE_PRIVATE)
                        val queue = prefs.getString("pending_messages", "[]") ?: "[]"
                        prefs.edit().remove("pending_messages").apply()
                        result.success(JSONArray(queue).let { array ->
                            (0 until array.length()).map { array.getJSONObject(it).let { obj ->
                                mapOf("id" to obj.optString("id"), "sender" to obj.optString("sender"),
                                    "body" to obj.optString("body"), "timestamp" to obj.optLong("timestamp"))
                            } }
                        })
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
