package com.daitaina.oshaberinikki

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.os.Handler
import android.os.Looper
import java.util.concurrent.Executors

class MainActivity: FlutterActivity() {
    private var backup: BackupBridge? = null
    private var prompts: DiaryPrompts? = null
    private var voice: VoiceBridge? = null
    private val reader = Executors.newSingleThreadExecutor()
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        backup = BackupBridge(this, messenger)
        prompts = DiaryPrompts(this, messenger)
        MethodChannel(messenger, "com.daitaina.oshaberi/links").setMethodCallHandler { call, result ->
            if (call.method == "adConfiguration") {
                val metadata = packageManager.getApplicationInfo(packageName,
                    android.content.pm.PackageManager.GET_META_DATA).metaData
                result.success(if (metadata?.getBoolean("com.google.android.gms.ads.DELAY_APP_MEASUREMENT_INIT") == true)
                    metadata.getString("com.google.android.gms.ads.APPLICATION_ID") else null)
                return@setMethodCallHandler
            }
            if (call.method == "internetStatus") {
                val manager = getSystemService(android.content.Context.CONNECTIVITY_SERVICE)
                    as android.net.ConnectivityManager
                val capabilities = manager.activeNetwork?.let { manager.getNetworkCapabilities(it) }
                result.success(capabilities != null &&
                    capabilities.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) &&
                    capabilities.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_VALIDATED))
                return@setMethodCallHandler
            }
            if (call.method == "accessUptime") {
                result.success(android.os.SystemClock.elapsedRealtime())
                return@setMethodCallHandler
            }
            if (call.method == "readAccessHistory" || call.method == "replaceAccessHistory") {
                reader.execute {
                    try {
                        val data = AccessHistory.access(applicationContext,
                            call.method == "readAccessHistory", call.arguments as String?)
                        runOnUiThread { result.success(data) }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("history", "Access history unavailable", null) }
                    }
                }
                return@setMethodCallHandler
            }
            if (call.method == "diagnosticOS") {
                result.success(android.os.Build.VERSION.RELEASE)
                return@setMethodCallHandler
            }
            if (call.method == "appVersion") {
                @Suppress("DEPRECATION")
                val info = packageManager.getPackageInfo(packageName, 0)
                @Suppress("DEPRECATION")
                val build = if (android.os.Build.VERSION.SDK_INT >= 28) info.longVersionCode else info.versionCode.toLong()
                result.success(info.versionName?.let { "$it ($build)" })
                return@setMethodCallHandler
            }
            if (call.method == "openAdSettings") {
                val actions = listOf(
                    "android.adservices.ui.SETTINGS",
                    android.provider.Settings.ACTION_PRIVACY_SETTINGS,
                    android.provider.Settings.ACTION_SETTINGS
                )
                for (action in actions) {
                    try {
                        val target = android.content.Intent(action)
                        val handler = packageManager.queryIntentActivities(
                            target, android.content.pm.PackageManager.MATCH_DEFAULT_ONLY
                        ).firstOrNull {
                            it.activityInfo.exported &&
                                (it.activityInfo.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_SYSTEM) != 0
                        } ?: continue
                        target.setClassName(handler.activityInfo.packageName, handler.activityInfo.name)
                        startActivity(target)
                        result.success(true)
                        return@setMethodCallHandler
                    } catch (_: android.content.ActivityNotFoundException) {
                        continue
                    } catch (_: SecurityException) {
                        continue
                    }
                }
                result.success(false)
                return@setMethodCallHandler
            }
            if (call.method != "openWeb") { result.notImplemented(); return@setMethodCallHandler }
            val raw = call.arguments as? String
            if (raw != "https://taikipapa.github.io/oshaberi-nikki/support.html" &&
                raw != "https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/" &&
                raw != "https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/privacy/") {
                result.success(false)
                return@setMethodCallHandler
            }
            try {
                val intent = android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(raw))
                    .addCategory(android.content.Intent.CATEGORY_BROWSABLE)
                startActivity(intent)
                result.success(true)
            } catch (_: Exception) { result.success(false) }
        }
        MethodChannel(messenger, "com.daitaina.oshaberi/legacy_storage").setMethodCallHandler { call, result ->
            if (call.method != "readLegacy") { result.notImplemented(); return@setMethodCallHandler }
            reader.execute {
                val storage = LegacyStorage(applicationContext)
                try { val value = storage.read(); Handler(Looper.getMainLooper()).post { result.success(value) } }
                catch (_: Exception) { Handler(Looper.getMainLooper()).post { result.error(storage.stage, "Old data could not be read safely", null) } }
            }
        }
        val channel = MethodChannel(messenger, "com.daitaina.oshaberi/voice")
        val bridge = VoiceBridge(this) { values -> channel.invokeMethod("event", values) }
        voice = bridge
        channel.setMethodCallHandler { call, result ->
            val token = call.argument<String>("token")
            if (token == null) { result.error("invalid_voice_request", null, null); return@setMethodCallHandler }
            when (call.method) {
                "start" -> bridge.start(token, call.argument<Int>("remainingMs") ?: 60000,
                    call.argument<Boolean>("longForm") == true, call.argument<List<String>>("hints") ?: emptyList()) { result.success(it) }
                "stop" -> { bridge.stop(token); result.success(null) }
                "cancel" -> { bridge.cancel(token); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        prompts?.permissions(requestCode)
        voice?.permissions(requestCode, grantResults)
    }
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (backup?.onResult(requestCode, resultCode, data) != true) super.onActivityResult(requestCode, resultCode, data)
    }
    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        prompts?.receive(intent)
    }
    override fun onStop() { voice?.interrupt(); super.onStop() }
    override fun onDestroy() { backup?.dispose(); prompts?.dispose(); voice?.interrupt(); reader.shutdown(); super.onDestroy() }
}
