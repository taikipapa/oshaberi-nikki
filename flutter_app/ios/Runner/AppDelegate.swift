import Security
import StoreKit
import UserNotifications
import AppTrackingTransparency
import GoogleMobileAds
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var voice: VoiceBridge?
  private var voiceChannel: FlutterMethodChannel?
  private var legacyChannel: FlutterMethodChannel?
  private var trackingChannel: FlutterMethodChannel?
  private var trackingWaiters: [FlutterResult] = []

  private func resolveTracking(_ result: @escaping FlutterResult) {
    guard UIApplication.shared.applicationState == .active else {
      result("unavailable")
      return
    }
    if !trackingWaiters.isEmpty {
      trackingWaiters.append(result)
      return
    }
    if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
      trackingWaiters.append(result)
      ATTrackingManager.requestTrackingAuthorization { _ in
        DispatchQueue.main.async {
          let waiters = self.trackingWaiters
          self.trackingWaiters.removeAll()
          self.prepareAds { answer in waiters.forEach { $0(answer) } }
        }
      }
    } else {
      prepareAds(result)
    }
  }

  private func prepareAds(_ result: FlutterResult) {
    guard UIApplication.shared.applicationState == .active else {
      result("unavailable")
      return
    }
    let answer: String
    switch ATTrackingManager.trackingAuthorizationStatus {
    case .authorized: answer = "authorized"
    case .denied: answer = "denied"
    case .restricted: result("restricted"); return
    case .notDetermined: result("notDetermined"); return
    @unknown default: result("unknown"); return
    }
    // Apply the same limited, non-personalized mode for either answer.
    UserDefaults.standard.set(0, forKey: "gad_has_consent_for_cookies")
    let config = MobileAds.shared.requestConfiguration
    config.maxAdContentRating = GADMaxAdContentRating.general
    config.setPublisherFirstPartyIDEnabled(false)
    config.publisherPrivacyPersonalizationState = .disabled
    result(answer)
  }

  private var linksChannel: FlutterMethodChannel?
  override func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
    UNUserNotificationCenter.current().delegate = DiaryPrompts.shared
    NotificationCenter.default.addObserver(self, selector: #selector(interrupted), name: AVAudioSession.interruptionNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(interrupted), name: UIApplication.didEnterBackgroundNotification, object: nil)
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
  @objc private func interrupted() { voice?.interrupt() }
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "OshaberiNative") else { return }
    let messenger = registrar.messenger()
    DiaryPrompts.shared.install(messenger)
    let tracking = FlutterMethodChannel(name: "com.daitaina.oshaberi/tracking", binaryMessenger: messenger)
    trackingChannel = tracking
    tracking.setMethodCallHandler { [weak self] call, result in
      if call.method == "presentationStatus" {
        guard UIApplication.shared.applicationState == .active,
              let root = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .filter({ $0.activationState == .foregroundActive })
                .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController,
              root.viewIfLoaded?.window != nil, root.presentedViewController == nil,
              !root.isBeingDismissed, !root.isBeingPresented else {
          result("busy")
          return
        }
        switch ATTrackingManager.trackingAuthorizationStatus {
        case .authorized: result("authorized")
        case .denied: result("denied")
        case .restricted: result("restricted")
        case .notDetermined: result("notDetermined")
        @unknown default: result("unknown")
        }
        return
      }
      guard call.method == "resolve", let self = self else { result(FlutterMethodNotImplemented); return }
      self.resolveTracking(result)
    }
    let links = FlutterMethodChannel(name: "com.daitaina.oshaberi/links", binaryMessenger: messenger)
    linksChannel = links
    links.setMethodCallHandler { call, result in
      if call.method == "accessUptime" {
        var scale = mach_timebase_info_data_t()
        mach_timebase_info(&scale)
        let millis = Double(mach_continuous_time()) * Double(scale.numer) / Double(scale.denom) / 1_000_000
        result(Int64(millis))
        return
      }
      if call.method == "readAccessHistory" || call.method == "replaceAccessHistory" {
        let item: [String: Any] = [
          kSecClass as String: kSecClassGenericPassword,
          kSecAttrService as String: "com.daitaina.oshaberi-nikki.access",
          kSecAttrAccount as String: "v1",
          kSecAttrSynchronizable as String: false
        ]
        let unavailable = FlutterError(code: "history", message: "Access history unavailable", details: nil)
        if call.method == "readAccessHistory" {
          var query = item
          query[kSecReturnData as String] = true
          var value: CFTypeRef?
          let status = SecItemCopyMatching(query as CFDictionary, &value)
          if status == errSecItemNotFound { result(nil); return }
          guard status == errSecSuccess, let data = value as? Data else {
            result(unavailable); return
          }
          result(String(data: data, encoding: .utf8))
        } else if let value = call.arguments as? String {
          let fields: [String: Any] = [
            kSecValueData as String: Data(value.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
          ]
          var status = SecItemUpdate(item as CFDictionary, fields as CFDictionary)
          if status == errSecItemNotFound {
            status = SecItemAdd(item.merging(fields) { _, new in new } as CFDictionary, nil)
          }
          result(status == errSecSuccess ? nil : unavailable)
        } else {
          let status = SecItemDelete(item as CFDictionary)
          result(status == errSecSuccess || status == errSecItemNotFound ? nil : unavailable)
        }
        return
      }
      if call.method == "diaryStoreEnvironment" {
        Task { @MainActor in
          guard Bundle.main.bundleIdentifier == "com.daitaina.oshaberi-nikki" else {
            result(nil)
            return
          }
          if #available(iOS 16.0, *) {
            guard case .verified(let app) = try? await AppTransaction.shared,
                  app.bundleID == "com.daitaina.oshaberi-nikki" else {
              result(nil)
              return
            }
            switch app.environment {
            case .sandbox: result("sandbox")
            case .production: result("production")
            default: result(nil)
            }
          } else {
            // iOS 15 has no AppTransaction. A receipt selects the environment
            // only. It can never grant access without a verified transaction.
            guard let url = Bundle.main.appStoreReceiptURL,
                  FileManager.default.fileExists(atPath: url.path) else {
              result(nil)
              return
            }
            switch url.lastPathComponent {
            case "sandboxReceipt": result("sandbox")
            case "receipt": result("production")
            default: result(nil)
            }
          }
        }
        return
      }
      if call.method == "diarySandboxEntitlement" {
        Task { @MainActor in
          for await verification in Transaction.currentEntitlements {
            guard case .verified(let purchase) = verification,
                  purchase.appBundleID == "com.daitaina.oshaberi-nikki",
                  purchase.productID == "oshaberi_premium_monthly",
                  purchase.productType == .autoRenewable,
                  purchase.ownershipType == .purchased,
                  purchase.revocationDate == nil, !purchase.isUpgraded,
                  let end = purchase.expirationDate, end > Date() else { continue }
            if #available(iOS 16.0, *) {
              guard purchase.environment == .sandbox else { continue }
            } else {
              guard purchase.environmentStringRepresentation.lowercased() == "sandbox" else { continue }
            }
            result(Int64(end.timeIntervalSince1970 * 1000))
            return
          }
          result(nil)
        }
        return
      }
      if call.method == "manageStoreSubscription" {
        guard #available(iOS 15.0, *),
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive && $0.windows.contains(where: { $0.isKeyWindow }) })
        else { result(false); return }
        Task { @MainActor in
          do {
            try await AppStore.showManageSubscriptions(in: scene)
            result(true)
          } catch { result(false) }
        }
        return
      }
      if call.method == "appVersion" {
        let info = Bundle.main.infoDictionary
        guard let version = info?["CFBundleShortVersionString"] as? String,
              let build = info?["CFBundleVersion"] as? String else { result(nil); return }
        result("\(version) (\(build))")
        return
      }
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

import Foundation
import CryptoKit

struct LegacyStorage {
    let root: URL
    let bundleID: String
    init(root: URL = URL(fileURLWithPath: NSHomeDirectory()), bundleID: String = Bundle.main.bundleIdentifier ?? "") {
        self.root = root; self.bundleID = bundleID
    }
    private func regular(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else { throw LegacyReadError.invalid }
    }
    // Enumerate each existing parent: permission/I/O errors must not look absent.
    private func directoryIfPresent(_ path: String) throws -> URL? {
        var directory = root
        for component in path.split(separator: "/").map(String.init) {
            let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            guard names.contains(component) else { return nil }
            directory.appendPathComponent(component)
            let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else { throw LegacyReadError.invalid }
        }
        return directory
    }
    func read() throws -> [String: String] {
        guard !bundleID.isEmpty else { throw LegacyReadError.invalid }
        let paths = ["Library/Application Support/\(bundleID)/RCTAsyncLocalStorage_V1",
                     "Documents/RCTAsyncLocalStorage_V1", "Documents/RNCAsyncLocalStorage_V1", "Documents/RCTAsyncLocalStorage"]
        var snapshots = [[String: String]]()
        for path in paths {
            guard let directory = try directoryIfPresent(path) else { continue }
            let values = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            guard values.isDirectory == true, values.isSymbolicLink != true else { throw LegacyReadError.invalid }
            let manifest = directory.appendingPathComponent("manifest.json")
            let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            guard files.contains("manifest.json") else {
                guard files.isEmpty else { throw LegacyReadError.missing }
                continue
            }
            try regular(manifest)
            let data = try Data(contentsOf: manifest)
            guard let items = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw LegacyReadError.invalid }
            var snapshot = [String: String]()
            for (key, value) in items {
                if let inline = value as? String { snapshot[key] = inline }
                else if value is NSNull {
                    let name = Insecure.MD5.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
                    let file = directory.appendingPathComponent(name)
                    try regular(file)
                    let contents = try Data(contentsOf: file)
                    guard let text = String(data: contents, encoding: .utf8) else { throw LegacyReadError.invalid }
                    snapshot[key] = text
                } else { throw LegacyReadError.invalid }
            }
            // A concurrent legacy writer invalidates the whole read.
            guard try Data(contentsOf: manifest) == data else { throw LegacyReadError.changed }
            snapshots.append(snapshot)
        }
        guard let first = snapshots.first else { return [:] }
        guard snapshots.allSatisfy({ $0 == first }) else { throw LegacyReadError.conflict }
        return first
    }
}
enum LegacyReadError: Error { case invalid, missing, changed, conflict }

import AVFoundation
import Speech

final class VoiceBridge {
    private var token: String?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var tapInstalled = false
    private var timer: Timer?
    private let emit: ([String: Any]) -> Void
    init(emit: @escaping ([String: Any]) -> Void) { self.emit = emit }
    func start(_ id: String, completion: @escaping (Bool) -> Void) {
        guard token == nil else { completion(false); return }
        token = id
        SFSpeechRecognizer.requestAuthorization { [weak self] auth in
            DispatchQueue.main.async {
                guard let self, self.token == id else { completion(false); return }
                guard auth == .authorized else { self.finish(id, error: true); completion(false); return }
                AVAudioSession.sharedInstance().requestRecordPermission { allowed in
                    DispatchQueue.main.async {
                        guard self.token == id else { completion(false); return }
                        guard allowed else { self.finish(id, error: true); completion(false); return }
                        do { try self.listen(id); completion(true) }
                        catch { self.finish(id, error: true); completion(false) }
                    }
                }
            }
        }
    }
    private func listen(_ id: String) throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP")), recognizer.isAvailable else { throw LegacyReadError.invalid }
        self.recognizer = recognizer
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        let engine = AVAudioEngine()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        self.engine = engine; self.request = request
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw LegacyReadError.invalid }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in request.append(buffer) }
        tapInstalled = true
        task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.token == id else { return }
                if let result {
                    self.emit(["token": id, "text": result.bestTranscription.formattedString, "final": result.isFinal])
                    if result.isFinal { self.finish(id); return }
                }
                if error != nil { self.finish(id, error: true) }
            }
        }
        engine.prepare()
        try engine.start()
        emit(["token": id, "ready": true])
        timer = Timer.scheduledTimer(withTimeInterval: 55, repeats: false) { [weak self] _ in self?.stop(id) }
    }
    func stop(_ id: String) {
        guard token == id else { return }
        guard let request else { finish(id); return } // permission still pending
        engine?.stop(); request.endAudio()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.finish(id) }
    }
    func cancel(_ id: String) { guard token == id else { return }; finish(id) }
    func interrupt() { if let id = token { finish(id, error: true) } }
    private func finish(_ id: String, error: Bool = false) {
        guard token == id else { return }
        token = nil
        timer?.invalidate(); timer = nil
        engine?.stop()
        if tapInstalled { engine?.inputNode.removeTap(onBus: 0); tapInstalled = false }
        engine = nil
        request?.endAudio(); request = nil
        task?.cancel(); task = nil; recognizer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        emit(["token": id, "done": true, "error": error])
    }
}
