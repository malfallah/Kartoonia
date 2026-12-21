package com.kartoonia.kartoonia

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        MethodChannel(messenger, "kartoonia/app").setMethodCallHandler { call, result ->
            when (call.method) {
                // Hand a downloaded release APK to the system package installer
                // (in-app update; most TV boxes have no browser).
                "installApk" -> result.success(installApk(call.argument<String>("path")))
                // Total device RAM in bytes (-1 if unavailable): lets Dart scale
                // caches and stream quality down on cheap TV sticks.
                "totalMemBytes" -> result.success(totalMemBytes())
                else -> result.notImplemented()
            }
        }

        // TLS-1.2-pinned HTTP for the WCOFlix requests Cloudflare blocks on a
        // default TLS-1.3 client. See NetChannel.
        MethodChannel(messenger, "kartoonia/net").setMethodCallHandler { call, result ->
            @Suppress("UNCHECKED_CAST")
            val args = (call.arguments as? Map<String, Any?>) ?: emptyMap()
            NetChannel.handle(call.method, args, result)
        }
    }

    private fun installApk(path: String?): Boolean = try {
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", File(path!!))
        startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        true
    } catch (e: Throwable) {
        false
    }

    private fun totalMemBytes(): Long = try {
        val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }.totalMem
    } catch (e: Throwable) {
        -1L
    }
}
