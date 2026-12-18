package com.daitaina.oshaberinikki

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executors

class MainActivity: FlutterActivity() {
    private var voice: VoiceBridge? = null
    private val reader = Executors.newSingleThreadExecutor()
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "com.daitaina.oshaberi/links").setMethodCallHandler { call, result ->
            try {
                val intent = when (call.method) {
                    "support" -> android.content.Intent(android.content.Intent.ACTION_SENDTO,
                        android.net.Uri.parse("mailto:taikipapa1019@yahoo.co.jp"))
                    "openWeb" -> {
                        val raw = call.arguments as? String
                        if (raw != "https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/" &&
                            raw != "https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/privacy/") {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(raw))
                            .addCategory(android.content.Intent.CATEGORY_BROWSABLE)
                    }
                    else -> { result.notImplemented(); return@setMethodCallHandler }
                }
                startActivity(intent)
                result.success(true)
            } catch (_: Exception) { result.success(false) }
        }
        MethodChannel(messenger, "com.daitaina.oshaberi/legacy_storage").setMethodCallHandler { call, result ->
            if (call.method != "readLegacy") { result.notImplemented(); return@setMethodCallHandler }
            reader.execute {
                try { val value = LegacyStorage(applicationContext).read(); Handler(Looper.getMainLooper()).post { result.success(value) } }
                catch (_: Exception) { Handler(Looper.getMainLooper()).post { result.error("legacy_read_blocked", "Old data could not be read safely", null) } }
            }
        }
        val channel = MethodChannel(messenger, "com.daitaina.oshaberi/voice")
        val bridge = VoiceBridge(this) { values -> channel.invokeMethod("event", values) }
        voice = bridge
        channel.setMethodCallHandler { call, result ->
            val token = call.argument<String>("token")
            if (token == null) { result.error("invalid_voice_request", null, null); return@setMethodCallHandler }
            when (call.method) {
                "start" -> bridge.start(token) { result.success(it) }
                "stop" -> { bridge.stop(token); result.success(null) }
                "cancel" -> { bridge.cancel(token); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        voice?.permissions(requestCode, grantResults)
    }
    override fun onStop() { voice?.interrupt(); super.onStop() }
    override fun onDestroy() { voice?.interrupt(); reader.shutdown(); super.onDestroy() }
}
