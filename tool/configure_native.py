#!/usr/bin/env python3
"""Configure only this branch's scaffold; retain the original Expo app."""
from pathlib import Path
import plistlib
import re
repo=Path(__file__).resolve().parent.parent
app=repo/'flutter_app'
ios=app/'ios'
android=app/'android'
assert (ios/'Runner/AppDelegate.swift').exists() and (android/'app/build.gradle.kts').exists()
if 'signingConfig = signingConfigs.getByName("upload")' not in (android/'app/build.gradle.kts').read_text():
    raise SystemExit("Restore the tracked Android upload signing configuration first.")
swift='''import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var voice: VoiceBridge?
  private var voiceChannel: FlutterMethodChannel?
  private var legacyChannel: FlutterMethodChannel?
  private var linksChannel: FlutterMethodChannel?
  override func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    NotificationCenter.default.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(interrupted), name: UIApplication.didEnterBackgroundNotification, object: nil)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
  @objc private func interrupted() { voice?.interrupt() }
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "OshaberiNative") else { return }
    let messenger = registrar.messenger()
    let links = FlutterMethodChannel(name: "com.daitaina.oshaberi/links", binaryMessenger: messenger)
    linksChannel = links
    links.setMethodCallHandler { call, result in
      if call.method == "openAdSettings" {
        guard let settings = URL(string: UIApplication.openSettingsURLString) else { result(false); return }
        UIApplication.shared.open(settings, options: [:]) { opened in result(opened) }
        return
      }
      guard call.method == "openWeb" else { result(FlutterMethodNotImplemented); return }
      guard let raw = call.arguments as? String,
            raw == "https://taikipapa.github.io/oshaberi-nikki/support.html" ||
            raw == "https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/" ||
            raw == "https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/privacy/",
            let url = URL(string: raw) else { result(false); return }
      UIApplication.shared.open(url, options: [:]) { opened in result(opened) }
    }
    let legacy = FlutterMethodChannel(name: "com.daitaina.oshaberi/legacy_storage", binaryMessenger: messenger)
    legacyChannel = legacy
    legacy.setMethodCallHandler { call, result in
      guard call.method == "readLegacy" else { result(FlutterMethodNotImplemented); return }
      DispatchQueue.global(qos: .userInitiated).async {
        do { let value = try LegacyStorage().read(); DispatchQueue.main.async { result(value) } }
        catch { DispatchQueue.main.async { result(FlutterError(code: "legacy_read_blocked", message: "Old data could not be read safely", details: nil)) } }
      }
    }
    let channel = FlutterMethodChannel(name: "com.daitaina.oshaberi/voice", binaryMessenger: messenger)
    voiceChannel = channel
    let bridge = VoiceBridge { values in channel.invokeMethod("event", arguments: values) }
    voice = bridge
    channel.setMethodCallHandler { call, result in
      guard let args = call.arguments as? [String: Any], let token = args["token"] as? String else { result(FlutterError(code: "invalid_voice_request", message: nil, details: nil)); return }
      switch call.method {
      case "start": bridge.start(token) { started in result(started) }
      case "stop": bridge.stop(token); result(nil)
      case "cancel": bridge.cancel(token); result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
  }
}
'''
# Concatenation means no new Xcode build-file references or generated project editing.
(ios/'Runner/AppDelegate.swift').write_text(swift+'\n'+(repo/'tool/native/LegacyStorage.swift').read_text()+'\n'+(repo/'tool/native/VoiceBridge.swift').read_text())
plist=ios/'Runner/Info.plist'
data=plistlib.loads(plist.read_bytes())
data.update({'CFBundleDisplayName':'おしゃべり日記','CFBundleName':'おしゃべり日記',
 'NSSpeechRecognitionUsageDescription':'日記の音声入力のために音声認識を使用します。',
 'NSMicrophoneUsageDescription':'日記の音声入力のためにマイクを使用します。',
 'GADApplicationIdentifier':'ca-app-pub-3940256099942544~1458002511',
 'GADDelayAppMeasurementInit':True,'ITSAppUsesNonExemptEncryption':False,
 'UISupportedInterfaceOrientations':['UIInterfaceOrientationPortrait']})
plist.write_bytes(plistlib.dumps(data,sort_keys=False))
pbx=ios/'Runner.xcodeproj/project.pbxproj'
s=pbx.read_text()
s=re.sub(r'PRODUCT_BUNDLE_IDENTIFIER = [^;]+;', lambda m:'PRODUCT_BUNDLE_IDENTIFIER = com.daitaina.oshaberi-nikki.RunnerTests;' if 'Tests' in m[0] else 'PRODUCT_BUNDLE_IDENTIFIER = com.daitaina.oshaberi-nikki;',s)
s=s.replace('TARGETED_DEVICE_FAMILY = "1,2";', 'TARGETED_DEVICE_FAMILY = 1;')
pbx.write_text(s)
manifest=android/'app/src/main/AndroidManifest.xml'
s=manifest.read_text().replace('android:label="oshaberi_nikki"','android:label="おしゃべり日記"')
s=s if 'android.permission.RECORD_AUDIO' in s else s.replace('<application','<uses-permission android:name="android.permission.RECORD_AUDIO"/>\n    <uses-permission android:name="android.permission.INTERNET"/>\n    <queries><intent><action android:name="android.speech.RecognitionService"/></intent></queries>\n    <application',1)
s=s if 'com.google.android.gms.ads.APPLICATION_ID' in s else s.replace('<activity','<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="ca-app-pub-3940256099942544~3347511713"/>\n        <activity',1)
s=s.replace('android:name=".MainActivity"','android:name="com.daitaina.oshaberinikki.MainActivity" android:screenOrientation="portrait"')
for action in ['android.adservices.ui.SETTINGS','android.settings.PRIVACY_SETTINGS','android.settings.SETTINGS']:
 if action not in s:
  s=s.replace('</queries>',f'<intent><action android:name="{action}"/></intent></queries>',1)
if 'com.android.vending.BILLING' not in s:
 s=s.replace('<application','<uses-permission android:name="com.android.vending.BILLING"/>\n    <application',1)
manifest.write_text(s)
gradle=android/'app/build.gradle.kts'
s=gradle.read_text()
s=re.sub(r'namespace = "[^"]+"','namespace = "com.daitaina.oshaberinikki"',s)
s=re.sub(r'applicationId = "[^"]+"','applicationId = "com.daitaina.oshaberinikki"',s)
s=re.sub(r'minSdk = (?:maxOf\(23, flutter.minSdkVersion\)|flutter.minSdkVersion)', 'minSdk = maxOf(24, flutter.minSdkVersion)', s)
s=s.replace('versionCode = flutter.versionCode', 'versionCode = 8')
gradle.write_text(s)
kt='''package com.daitaina.oshaberinikki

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
'''
# Put native implementation alongside MainActivity, with explicit package imports.
ktdir=android/'app/src/main/kotlin/com/daitaina/oshaberinikki'
ktdir.mkdir(parents=True,exist_ok=True)
# Generated placeholder only, never recursively remove an arbitrary source tree.
for placeholder in (android/'app/src/main/kotlin').rglob('MainActivity.kt'):
 if placeholder != ktdir/'MainActivity.kt':
  text=placeholder.read_text()
  assert 'class MainActivity' in text and len(text)<300, 'Unexpected authored Kotlin source'
  placeholder.unlink()
(ktdir/'MainActivity.kt').write_text(kt)
for name in ['LegacyStorage.kt','VoiceBridge.kt']:
 (ktdir/name).write_text((repo/'tool/native'/name).read_text())
print('Native configuration installed. Existing IDs preserved; Android upload signing configuration preserved.')
