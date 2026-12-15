package com.gostraight.icost_clone

import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "icost_clone/share"
    private var methodChannel: MethodChannel? = null
    private var pendingShared: Map<String, String>? = null
    private var dartReady = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialShared" -> {
                    dartReady = true
                    val pending = pendingShared
                    pendingShared = null
                    result.success(pending)
                }
                else -> result.notImplemented()
            }
        }
        // 冷启动分享：先暂存，等待 Flutter 端调用 getInitialShared 拉取
        handleIntent(intent, notify = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent, notify = true)
    }

    private fun handleIntent(intent: Intent?, notify: Boolean) {
        if (intent == null) return
        if (intent.action != Intent.ACTION_SEND) return
        val type = intent.type ?: ""
        val data: Map<String, String>? = when {
            type.startsWith("image/") -> {
                val uri: Uri? = if (Build.VERSION.SDK_INT >= 33) {
                    intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_STREAM) as? Uri
                }
                if (uri != null) {
                    val path = copyUriToCache(uri)
                    if (path != null) mapOf("imagePath" to path) else null
                } else null
            }
            type.startsWith("text/") -> {
                val text = intent.getStringExtra(Intent.EXTRA_TEXT)
                if (!text.isNullOrBlank()) mapOf("text" to text) else null
            }
            else -> null
        } ?: return

        val channel = methodChannel
        if (notify && dartReady && channel != null) {
            runOnUiThread { channel.invokeMethod("onShared", data) }
        } else {
            pendingShared = data
        }
    }

    private fun copyUriToCache(uri: Uri): String? {
        return try {
            val dir = File(cacheDir, "shared_images").apply { mkdirs() }
            val mime = contentResolver.getType(uri) ?: "image/jpeg"
            val ext = when {
                mime.contains("png") -> "png"
                mime.contains("webp") -> "webp"
                mime.contains("heic") || mime.contains("heif") -> "heic"
                else -> "jpg"
            }
            val file = File(dir, "shared_${System.currentTimeMillis()}.$ext")
            contentResolver.openInputStream(uri)?.use { input ->
                file.outputStream().use { output -> input.copyTo(output) }
            } ?: return null
            file.absolutePath
        } catch (e: Exception) {
            null
        }
    }
}
