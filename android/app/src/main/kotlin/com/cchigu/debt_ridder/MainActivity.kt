package com.cchigu.debt_ridder

import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

// A FragmentActivity so the fingerprint prompt (local_auth) can show.
// Also takes pictures shared to the app (a credit score screenshot): each is
// copied into the app's cache and its path handed to Flutter.
class MainActivity : FlutterFragmentActivity() {
    private var channel: MethodChannel? = null
    private var initialImage: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initialImage = sharedImage(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "debt_ridder/share").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "initial") {
                    result.success(initialImage)
                    initialImage = null
                } else {
                    result.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        sharedImage(intent)?.let { channel?.invokeMethod("image", it) }
    }

    private fun sharedImage(intent: Intent?): String? {
        if (intent?.action != Intent.ACTION_SEND || intent.type?.startsWith("image/") != true) return null
        val uri: Uri = (
            if (Build.VERSION.SDK_INT >= 33) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
        ) ?: return null
        // Handled once, even if the activity is recreated.
        intent.action = null
        return try {
            val dir = File(cacheDir, "shared").apply { mkdirs() }
            dir.listFiles()?.forEach { it.delete() }
            val file = File(dir, "score_${System.currentTimeMillis()}")
            contentResolver.openInputStream(uri)?.use { input -> file.outputStream().use { input.copyTo(it) } }
                ?: return ""
            file.absolutePath
        } catch (e: Exception) {
            // Still open the score entry; it says the picture couldn't be read.
            ""
        }
    }
}
