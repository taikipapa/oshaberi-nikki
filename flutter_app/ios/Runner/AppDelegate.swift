import Security
import StoreKit
import UserNotifications
import AppTrackingTransparency
import GoogleMobileAds
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let launchStart = ProcessInfo.processInfo.systemUptime
  private var voice: VoiceBridge?
  private var voiceChannel: FlutterMethodChannel?
  private var legacyChannel: FlutterMethodChannel?
  private var trackingChannel: FlutterMethodChannel?
  private var trackingWaiters: [FlutterResult] = []
  private var trackingGeneration = 0

  private func resolveTracking(_ result: @escaping FlutterResult) {
    guard UIApplication.shared.applicationState == .active else {
      result("unavailable")
      return
    }
    if ATTrackingManager.trackingAuthorizationStatus == .notDetermined {
      trackingWaiters.append(result)
      guard trackingWaiters.count == 1 else { return }
      trackingGeneration += 1
      let generation = trackingGeneration
      ATTrackingManager.requestTrackingAuthorization { [weak self] _ in
        DispatchQueue.main.async { [weak self] in
          self?.finishTracking(generation)
        }
      }
      // A missing completion must not trap later foreground checks in this batch.
      DispatchQueue.main.asyncAfter(deadline: .now() + 115) { [weak self] in
        self?.finishTracking(generation)
      }
    } else {
      finishTracking(trackingGeneration)
      prepareAds(result)
    }
  }

  private func finishTracking(_ generation: Int) {
    guard generation == trackingGeneration, !trackingWaiters.isEmpty else { return }
    let waiters = trackingWaiters
    trackingWaiters.removeAll()
    prepareAds { answer in waiters.forEach { $0(answer) } }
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
    BackupBridge.shared.install(messenger)
    DiaryPrompts.shared.install(messenger)
    let tracking = FlutterMethodChannel(name: "com.daitaina.oshaberi/tracking", binaryMessenger: messenger)
    trackingChannel = tracking
    tracking.setMethodCallHandler { [weak self] call, result in
      if call.method == "validate" || call.method == "presentationStatus" {
        let config = MobileAds.shared.requestConfiguration
        guard UIApplication.shared.applicationState == .active,
              (UserDefaults.standard.object(forKey: "gad_has_consent_for_cookies") as? NSNumber)?.intValue == 0,
              config.maxAdContentRating == GADMaxAdContentRating.general,
              config.publisherPrivacyPersonalizationState == .disabled else {
          result("unavailable")
          return
        }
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
    let launchStart = self.launchStart
    links.setMethodCallHandler { call, result in
      if call.method == "launchArtworkMillis" {
        result(Int64((ProcessInfo.processInfo.systemUptime - launchStart) * 1000))
        return
      }
      if call.method == "adConfiguration" {
        let info = Bundle.main.infoDictionary
        result(info?["GADDelayAppMeasurementInit"] as? Bool == true ? info?["GADApplicationIdentifier"] as? String : nil)
        return
      }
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
      if call.method == "diagnosticATT" {
        switch ATTrackingManager.trackingAuthorizationStatus {
        case .authorized: result("authorized")
        case .denied: result("denied")
        case .restricted: result("restricted")
        case .notDetermined: result("notDetermined")
        @unknown default: result("unknown")
        }
        return
      }
      if call.method == "diagnosticOS" {
        result(UIDevice.current.systemVersion)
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
      case "start": bridge.start(token, remainingMs: args["remainingMs"] as? Int ?? 60000, longForm: args["longForm"] as? Bool == true, hints: args["hints"] as? [String] ?? []) { started in result(started) }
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

// The microphone tap runs off the main thread while requests are replaced on it.
private final class SpeechAudio {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    func target(_ next: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); request = next; lock.unlock()
    }
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); request?.append(buffer); lock.unlock()
    }
}

final class VoiceBridge {
    private var token: String?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var tapInstalled = false
    private var timer: Timer?
    private var stopAnalyzer: (() -> Void)?
    private var cancelAnalyzer: (() -> Void)?
    private var preparing: Task<Void, Never>?
    private var ending = false
    // A recognition request can end by itself after silence. Only the person
    // or the time limit ends the session, so another request takes its place.
    private let audio = SpeechAudio()
    private var round = 0
    private var roundAt = Date()
    private var quickEnds = 0
    private func again(_ id: String) {
        guard token == id else { return }
        guard !ending else { finish(id); return }
        quickEnds = Date().timeIntervalSince(roundAt) < 0.7 ? quickEnds + 1 : 0
        guard quickEnds <= 3 else { finish(id, error: true); return }
        recognize(id)
    }
    private func recognize(_ id: String) {
        round += 1
        let mine = round
        roundAt = Date()
        task?.cancel()
        request?.endAudio()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.contextualStrings = hints
        self.request = request
        audio.target(request)
        task = recognizer?.recognitionTask(with: request) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self, self.token == id, self.round == mine else { return }
                if let result {
                    let words = result.bestTranscription.formattedString
                    self.heard(id, words)
                    // Dart joins the rounds, and keeps words a recognizer forgets.
                    self.emit(["token": id, "piece": words, "round": mine, "final": result.isFinal])
                    if result.isFinal { self.again(id); return }
                }
                if error != nil { self.again(id) }
            }
        }
    }
    private func meter(_ id: String, _ level: Double) {
        guard token == id, !ending else { return }
        emit(["token": id, "level": level])
    }

    private func started(_ id: String, _ seconds: TimeInterval) {
        // The time counts from the first words. Dart ends a silent wait after
        // 60 seconds, and this is only the backstop.
        budget = seconds
        timer = Timer.scheduledTimer(withTimeInterval: 65, repeats: false) { [weak self] _ in self?.stop(id) }
        emit(["token": id, "ready": true])
    }
    private var budget: TimeInterval?
    private var hints: [String] = []
    private func heard(_ id: String, _ words: String) {
        guard token == id, !ending, let seconds = budget,
              !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        budget = nil
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in self?.stop(id) }
    }
    private let emit: ([String: Any]) -> Void
    init(emit: @escaping ([String: Any]) -> Void) { self.emit = emit }
    func start(_ id: String, remainingMs: Int, longForm: Bool, hints: [String], completion: @escaping (Bool) -> Void) {
        guard token == nil else { completion(false); return }
        token = id
        ending = false
        budget = nil
        self.hints = hints
        let seconds = Double(max(1, min(remainingMs, longForm ? 300000 : 60000))) / 1000
        SFSpeechRecognizer.requestAuthorization { [weak self] auth in
            DispatchQueue.main.async {
                guard let self, self.token == id else { completion(false); return }
                guard auth == .authorized else { self.finish(id, error: true); completion(false); return }
                AVAudioSession.sharedInstance().requestRecordPermission { allowed in
                    DispatchQueue.main.async {
                        guard self.token == id else { completion(false); return }
                        guard allowed else { self.finish(id, error: true); completion(false); return }
                        self.preparing = Task { @MainActor [weak self] in
                            guard let self, self.token == id else { completion(false); return }
                            if longForm, #available(iOS 26.0, *), let analyzer = await VoiceAnalyzer.available() {
                                guard self.token == id else { completion(false); return }
                                self.cancelAnalyzer = { analyzer.cancel() }
                                do {
                                    try await analyzer.prepare(self.hints)
                                    guard self.token == id else { analyzer.cancel(); completion(false); return }
                                    try self.listenLong(id, analyzer: analyzer)
                                    self.started(id, seconds)
                                    completion(true)
                                    return
                                } catch {
                                    guard self.token == id else { completion(false); return }
                                    self.releaseAudio()
                                }
                            }
                            guard self.token == id else { completion(false); return }
                            do {
                                try self.listen(id)
                                self.started(id, min(seconds, 60))
                                completion(true)
                            } catch { self.finish(id, error: true); completion(false) }
                        }
                    }
                }
            }
        }
    }
    @available(iOS 26.0, *)
    private func listenLong(_ id: String, analyzer: VoiceAnalyzer) throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        let engine = AVAudioEngine()
        self.engine = engine
        stopAnalyzer = { analyzer.stop() }
        try analyzer.install(engine.inputNode, text: { [weak self, weak analyzer] words, final in
            guard let self, self.token == id, analyzer != nil, self.stopAnalyzer != nil else { return }
            self.heard(id, words)
            self.emit(["token": id, "text": words, "final": final])
        }, speech: { [weak self] value in
            if self?.stopAnalyzer != nil { self?.meter(id, value) }
        }, ended: { [weak self] error in
            if self?.stopAnalyzer != nil { self?.finish(id, error: error) }
        })
        tapInstalled = true
        engine.prepare()
        try engine.start()
    }
    private func listen(_ id: String) throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ja-JP")), recognizer.isAvailable else { throw LegacyReadError.invalid }
        self.recognizer = recognizer
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [])
        try session.setActive(true)
        let engine = AVAudioEngine()
        self.engine = engine
        quickEnds = 0
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw LegacyReadError.invalid }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self, audio] buffer, _ in
            audio.append(buffer)
            let level = microphoneLevel(buffer)
            DispatchQueue.main.async { self?.meter(id, level) }
        }
        tapInstalled = true
        recognize(id)
        engine.prepare()
        try engine.start()
    }
    func stop(_ id: String) {
        guard token == id, !ending else { return }
        guard engine != nil else { finish(id); return }
        ending = true
        emit(["token": id, "ending": true])
        engine?.stop()
        removeTap()
        request?.endAudio()
        stopAnalyzer?()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in self?.finish(id) }
    }
    private func removeTap() {
        if tapInstalled { engine?.inputNode.removeTap(onBus: 0); tapInstalled = false }
    }
    private func releaseAudio() {
        engine?.stop()
        removeTap()
        engine = nil
        stopAnalyzer = nil
        cancelAnalyzer?()
        cancelAnalyzer = nil
    }
    func cancel(_ id: String) { guard token == id else { return }; finish(id) }
    func interrupt() { if let id = token { finish(id, error: true) } }
    private func finish(_ id: String, error: Bool = false) {
        guard token == id else { return }
        token = nil
        timer?.invalidate(); timer = nil
        preparing?.cancel()
        preparing = nil
        releaseAudio()
        audio.target(nil)
        round += 1
        request?.endAudio(); request = nil
        task?.cancel(); task = nil; recognizer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        emit(["token": id, "done": true, "error": error])
    }
}

// Meter the original input before either recognition path processes it.
private func microphoneLevel(_ buffer: AVAudioPCMBuffer) -> Double {
    guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
    var energy: Float = 0
    for i in 0..<Int(buffer.frameLength) {
        let value = samples[i * buffer.stride]
        energy += value * value
    }
    guard energy.isFinite, energy > 0 else { return 0 }
    let db = 10 * log10(Double(energy) / Double(buffer.frameLength))
    return min(1, max(0, (db + 52) / 40))
}

// No file, model download, or replay. Only use an installed Japanese model.
@available(iOS 26.0, *)
private final class VoiceAnalyzer {
    private let analyzer: SpeechAnalyzer
    private let transcriber: SpeechTranscriber
    private let format: AVAudioFormat
    private let stream = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(120))
    private var reader: Task<Void, Never>?
    private var finishing: Task<Void, Never>?

    static func available() async -> VoiceAnalyzer? {
        guard SpeechTranscriber.isAvailable,
              let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "ja-JP")),
              await SpeechTranscriber.installedLocales.contains(locale) else { return nil }
        var preset = SpeechTranscriber.Preset.progressiveTranscription
        preset.reportingOptions.formUnion([.volatileResults, .fastResults])
        let text = SpeechTranscriber(locale: locale, preset: preset)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [text]) else { return nil }
        return VoiceAnalyzer(text, format)
    }

    private init(_ text: SpeechTranscriber, _ format: AVAudioFormat) {
        transcriber = text
        self.format = format
        analyzer = SpeechAnalyzer(modules: [text])
    }

    func prepare(_ hints: [String]) async throws {
        if !hints.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings = [.general: hints]
            // Only a hint. Listening must start without it.
            try? await analyzer.setContext(context)
        }
        try await analyzer.start(inputSequence: stream.stream)
    }

    func install(_ input: AVAudioInputNode, text: @escaping (String, Bool) -> Void,
                 speech: @escaping (Double) -> Void, ended: @escaping (Bool) -> Void) throws {
        let source = input.outputFormat(forBus: 0)
        guard source.sampleRate > 0, source.channelCount > 0,
              let converter = AVAudioConverter(from: source, to: format) else { throw LegacyReadError.invalid }
        let sink = stream.continuation
        let output = format
        // The tap owns conversion. Do not pass the engine's reusable memory
        // to the asynchronous consumer or silently drop a full queue.
        input.installTap(onBus: 0, bufferSize: 1024, format: source) { buffer, _ in
            let level = microphoneLevel(buffer)
            DispatchQueue.main.async { speech(level) }
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * output.sampleRate / source.sampleRate)) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else {
                DispatchQueue.main.async { ended(true) }
                return
            }
            var supplied = false
            let state = converter.convert(to: converted, error: nil) { _, status in
                if supplied { status.pointee = .noDataNow; return nil }
                supplied = true
                status.pointee = .haveData
                return buffer
            }
            if state == .error { DispatchQueue.main.async { ended(true) }; return }
            if converted.frameLength > 0, case .dropped = sink.yield(AnalyzerInput(buffer: converted)) {
                DispatchQueue.main.async { ended(true) }
            }
        }
        reader = Task { @MainActor [transcriber] in
            var committed = ""
            var preview = ""
            do {
                for try await result in transcriber.results {
                    if Task.isCancelled { return }
                    let words = String(result.text.characters)
                    if words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                    if result.isFinal {
                        committed += words
                        preview = ""
                    } else {
                        preview = words
                    }
                    text(committed + preview, result.isFinal)
                }
                if !Task.isCancelled { ended(false) }
            } catch {
                if !Task.isCancelled { ended(true) }
            }
        }

    }

    func stop() {
        stream.continuation.finish()
        finishing = Task { [analyzer] in
            do { try await analyzer.finalizeAndFinishThroughEndOfInput() }
            catch { await analyzer.cancelAndFinishNow() }
        }
    }

    func cancel() {
        stream.continuation.finish()
        reader?.cancel()
        finishing?.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}

import Foundation
import CommonCrypto
import CryptoKit
import Security

enum BackupFailure: Error { case invalid, unavailable }
enum BackupCipher {
  static let limit = 32 * 1024 * 1024
  // OSHN, container version, KDF suite, reserved, salt[16], nonce[12].
  // The whole header is authenticated. The last 16 bytes are the GCM tag.
  static func transform(_ input: Data, password: String, seal: Bool) throws -> Data {
    var secret = Array(password.utf8)
    defer { secret.resetBytes(in: 0..<secret.count) }
    guard (12...1024).contains(secret.count), input.count <= limit,
          seal ? (1...(limit-52)).contains(input.count) : input.count > 52
    else { throw BackupFailure.invalid }
    let prefix: [UInt8] = [79,83,72,78,1]
    var header: Data
    if seal {
      var random = [UInt8](repeating: 0, count: 28)
      guard SecRandomCopyBytes(kSecRandomDefault, 28, &random) == errSecSuccess else { throw BackupFailure.unavailable }
      header = Data(prefix + [1,0,0] + random)
    } else {
      header = Data(input.prefix(36))
    }
    guard header.starts(with: prefix), header[5] == 1, header[6] == 0, header[7] == 0 else { throw BackupFailure.invalid }
    var key = [UInt8](repeating: 0, count: 32)
    defer { key.resetBytes(in: 0..<key.count) }
    let salt = Array(header[8..<24])
    let status = secret.withUnsafeBytes { bytes in
      CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), bytes.bindMemory(to: Int8.self).baseAddress,
        bytes.count, salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
        600000, &key, 32)
    }
    guard status == kCCSuccess else { throw BackupFailure.unavailable }
    let symmetric = SymmetricKey(data: key)
    let nonce = try AES.GCM.Nonce(data: header.suffix(12))
    if seal {
      let box = try AES.GCM.seal(input, using: symmetric, nonce: nonce, authenticating: header)
      return header + box.ciphertext + box.tag
    }
    let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: input.dropFirst(36).dropLast(16), tag: input.suffix(16))
    return try AES.GCM.open(box, using: symmetric, authenticating: header)
  }
}

import LocalAuthentication

// The local receipt retains only digests and the transaction UUID.
// No diary content, passwords or destination paths are stored in it.
// FixedBackup begins
enum BackupWriteError: String, Error {
  case conflict, unsupported, verify, interrupted, access, space
}

struct FixedBackup {
  static let name = "おしゃべり日記.oshaberi"
  let directory: URL
  let records: URL
  let limit: Int
  let files = FileManager.default

  private struct Intent: Codable {
    let id: UUID
    let old: Data?
    let new: Data
    var request: String? = nil
    var temporary: String { "Oshaberi-\(id.uuidString).pending" }
  }

  private func digest(_ url: URL) throws -> Data? {
    let names = try files.contentsOfDirectory(atPath: directory.path)
    // An evicted iCloud document may only have a placeholder on disk.
    if names.contains(".\(url.lastPathComponent).icloud") { throw BackupWriteError.unsupported }
    let matches = names.filter { $0.lowercased() == url.lastPathComponent.lowercased() }
    if matches.isEmpty { return nil }
    guard matches.count == 1, matches[0] == url.lastPathComponent else { throw BackupWriteError.conflict }
    let meta = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey,
      .ubiquitousItemHasUnresolvedConflictsKey, .ubiquitousItemDownloadingStatusKey])
    guard meta.isRegularFile == true, meta.isSymbolicLink != true,
          meta.ubiquitousItemHasUnresolvedConflicts != true else { throw BackupWriteError.conflict }
    if let status = meta.ubiquitousItemDownloadingStatus, status != .current {
      throw BackupWriteError.unsupported
    }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var sum = SHA256()
    var total = 0
    while let chunk = try handle.read(upToCount: 65536), !chunk.isEmpty {
      total += chunk.count
      guard total <= limit else { throw BackupWriteError.conflict }
      sum.update(data: chunk)
    }
    return Data(sum.finalize())
  }

  private func move(_ source: URL, _ target: URL, swap: Bool) throws {
    let flags = UInt32(swap ? RENAME_SWAP : RENAME_EXCL)
    let failure = try source.withUnsafeFileSystemRepresentation { a in
      try target.withUnsafeFileSystemRepresentation { b -> Int32 in
        guard let a, let b else { throw BackupWriteError.unsupported }
        return renamex_np(a, b, flags) == 0 ? 0 : errno
      }
    }
    guard failure == 0 else {
      switch failure {
      case EEXIST: throw BackupWriteError.conflict
      case ENOSPC: throw BackupWriteError.space
      case EACCES, EPERM, EROFS: throw BackupWriteError.access
      default: throw BackupWriteError.unsupported
      }
    }
  }

  func settle(_ request: String, committed: Bool) throws -> String {
    let key = SHA256.hash(data: Data(directory.standardizedFileURL.path.utf8))
      .map { String(format: "%02x", $0) }.joined()
    let receipt = records.appendingPathComponent("fixed-" + key)
    guard files.fileExists(atPath: receipt.path) else {
      if committed { throw BackupWriteError.verify }
      return Self.name
    }
    let intent = try JSONDecoder().decode(Intent.self, from: Data(contentsOf: receipt))
    let final = directory.appendingPathComponent(Self.name)
    let stage = directory.appendingPathComponent(intent.temporary)
    let current = try digest(final)
    if committed && intent.request == "+" + request && current == intent.new { return Self.name }
    guard intent.request == request else {
      if committed { throw BackupWriteError.verify }
      return Self.name
    }
    if committed {
      guard current == intent.new else { throw BackupWriteError.verify }
      if let previous = try digest(stage) {
        guard previous == intent.old else { throw BackupWriteError.conflict }
        try files.removeItem(at: stage)
      }
    } else {
      if current == intent.new && current != intent.old {
        guard try digest(stage) == intent.old else { throw BackupWriteError.conflict }
        if intent.old == nil { try move(final, stage, swap: false) }
        else { try move(stage, final, swap: true) }
      }
      guard try digest(final) == intent.old else { throw BackupWriteError.conflict }
      if try digest(stage) == intent.new { try files.removeItem(at: stage) }
    }
    let kept = Intent(id: UUID(), old: nil, new: committed ? intent.new : (intent.old ?? Data()),
                      request: committed ? "+" + request : nil)
    try JSONEncoder().encode(kept).write(to: receipt, options: [.atomic, .completeFileProtection])
    return Self.name
  }

  func save(_ data: Data, request: String? = nil) throws -> String {
    let key = SHA256.hash(data: Data(directory.standardizedFileURL.path.utf8))
      .map { String(format: "%02x", $0) }.joined()
    let receipt = records.appendingPathComponent("fixed-" + key)
    let final = directory.appendingPathComponent(Self.name)
    let last = files.fileExists(atPath: receipt.path)
      ? try JSONDecoder().decode(Intent.self, from: Data(contentsOf: receipt)) : nil
    let old = try digest(final)
    if let old, old != last?.new && old != last?.old { throw BackupWriteError.conflict }
    if let last {
      if let pending = last.request, !pending.hasPrefix("+") { throw BackupWriteError.interrupted }
      let temp = directory.appendingPathComponent(last.temporary)
      if let remaining = try digest(temp) {
        if (remaining == last.new && old == last.old) ||
           (remaining == last.old && old == last.new) {
          try files.removeItem(at: temp)
        } // Leave unrelated or partial data untouched and choose a fresh UUID.
      }
    }
    let intent = Intent(id: UUID(), old: old, new: Data(SHA256.hash(data: data)), request: request)
    let stage = directory.appendingPathComponent(intent.temporary)
    let encoded = try JSONEncoder().encode(intent)
    try encoded.write(to: receipt, options: [.atomic, .completeFileProtection])
    guard try Data(contentsOf: receipt) == encoded else { throw BackupWriteError.verify }
    try data.write(to: stage, options: .withoutOverwriting)
    var published = false
    do {
      let handle = try FileHandle(forWritingTo: stage)
      try handle.synchronize()
      try handle.close()
      guard try digest(stage) == intent.new, try digest(final) == old else { throw BackupWriteError.verify }
      try move(stage, final, swap: old != nil)
      published = true
      guard try digest(final) == intent.new, try digest(stage) == old else { throw BackupWriteError.verify }
      if old != nil && request == nil { try files.removeItem(at: stage) }
      return Self.name
    } catch let failure {
      do {
        if published {
          if old != nil {
            guard try digest(stage) == old else { throw BackupWriteError.interrupted }
            try move(stage, final, swap: true)
          } else {
            guard try digest(final) == intent.new else { throw BackupWriteError.interrupted }
            try move(final, stage, swap: false)
          }
        }
        guard try digest(stage) == intent.new else { throw BackupWriteError.interrupted }
        try files.removeItem(at: stage)
      } catch { throw BackupWriteError.interrupted }
      throw failure
    }
  }
}
// FixedBackup ends

struct BackupVault: Codable {
  var protected = true
  var password: String?
  var status: [String: Bool] { ["protected": protected, "saved": password != nil] }

  static func directory() throws -> URL {
    let fm = FileManager.default
    let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    var directory = support.appendingPathComponent("BackupInstallation", isDirectory: true)
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
    return directory
  }
  private static func query() throws -> [String: Any] {
    let fm = FileManager.default
    let directory = try Self.directory()
    let marker = directory.appendingPathComponent("installation")
    if !fm.fileExists(atPath: marker.path) {
      try Data(UUID().uuidString.utf8).write(to: marker, options: [.atomic, .completeFileProtection])
    }
    guard let id = UUID(uuidString: try String(contentsOf: marker, encoding: .utf8)) else {
      throw BackupFailure.unavailable
    }
    return [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.daitaina.oshaberi-nikki.backup-password.v1",
            kSecAttrAccount as String: id.uuidString,
            kSecAttrSynchronizable as String: false]
  }

  static func load() throws -> BackupVault {
    var q = try query()
    q[kSecReturnData as String] = true
    var item: CFTypeRef?
    let code = SecItemCopyMatching(q as CFDictionary, &item)
    if code == errSecItemNotFound { return BackupVault() }
    guard code == errSecSuccess, let data = item as? Data else { throw BackupFailure.unavailable }
    return try JSONDecoder().decode(BackupVault.self, from: data)
  }

  func save() throws {
    let q = try Self.query()
    let fields: [String: Any] = [
      kSecValueData as String: try JSONEncoder().encode(self),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    ]
    var status = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(q.merging(fields) { _, new in new } as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw BackupFailure.unavailable }
    let check = try Self.load()
    guard check.password == password, check.protected == protected else { throw BackupFailure.unavailable }
  }
}

import UniformTypeIdentifiers

final class BackupBridge: NSObject, UIDocumentPickerDelegate {
  static let shared = BackupBridge()
  private var secure = false
  private var cover: UIView?
  private var authentication: LAContext?
  private var verified: FlutterResult?
  private var readCoordinator: NSFileCoordinator?
  private var reading = false
  private var captured: Bool { UIScreen.main.isCaptured }
  private func invalidateReveal() {
    authentication?.invalidate()
    authentication = nil
    let reply = verified
    verified = nil
    reading = false
    reply?(nil)
  }
  @objc private func backgrounded() {
    invalidateReveal()
    coverSecrets()
  }
  @objc private func captureChanged() {
    if captured {
      backgrounded()
      channel?.invokeMethod("hideSecret", arguments: nil)
    } else {
      uncover()
    }
  }
  private func finishAuthentication() {
    guard let auth = authentication, let reply = verified, !reading,
          UIApplication.shared.applicationState == .active, !captured,
          UIApplication.shared.connectedScenes.contains(where: { $0.activationState == .foregroundActive })
    else { return }
    reading = true
    worker.async {
      let value = try? BackupVault.load().password
      DispatchQueue.main.async {
        guard self.authentication === auth else { return }
        self.reading = false
        guard !self.captured, UIApplication.shared.applicationState == .active else { return }
        self.authentication = nil
        self.verified = nil
        if let value = value { reply(value) } else { reply(self.failure()) }
      }
    }
  }

  private override init() {
    super.init()
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(backgrounded), name: UIApplication.didEnterBackgroundNotification, object: nil)
    center.addObserver(self, selector: #selector(backgrounded), name: UIScene.didEnterBackgroundNotification, object: nil)
    center.addObserver(self, selector: #selector(captureChanged), name: UIScreen.capturedDidChangeNotification, object: nil)
    center.addObserver(self, selector: #selector(coverSecrets), name: UIApplication.willResignActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(coverSecrets), name: UIScene.willDeactivateNotification, object: nil)
    center.addObserver(self, selector: #selector(uncover), name: UIApplication.didBecomeActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(uncover), name: UIScene.didActivateNotification, object: nil)
  }
  @objc private func coverSecrets() {
    guard secure, authentication == nil, cover == nil, let window = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) else { return }
    let shield = UIView(frame: window.bounds)
    shield.backgroundColor = .systemBackground
    shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shield.isUserInteractionEnabled = false
    window.addSubview(shield)
    cover = shield
  }
  @objc private func uncover() {
    guard !secure || (!captured && UIApplication.shared.applicationState == .active) else { return }
    cover?.removeFromSuperview()
    cover = nil
    finishAuthentication()
  }
  private var pending: FlutterResult?
  private var folder = false
  private var channel: FlutterMethodChannel?
  private let worker = DispatchQueue(label: "com.daitaina.oshaberi.backup", qos: .userInitiated)

  func install(_ messenger: FlutterBinaryMessenger) {
    let bridge = FlutterMethodChannel(name: "com.daitaina.oshaberi/backup", binaryMessenger: messenger)
    channel = bridge
    bridge.setMethodCallHandler { [self] call, result in
      if call.method == "secureWindow" {
        secure = call.arguments as? Bool == true
        if !secure { invalidateReveal(); uncover() } else if captured { coverSecrets() }
        result(nil)
        return
      }
      if call.method == "reveal" || call.method == "authenticateRecovery" {
        let recovery = call.method == "authenticateRecovery"
        guard secure, !captured, authentication == nil, UIApplication.shared.applicationState == .active else { result(failure()); return }
        let auth = LAContext()
        guard auth.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
          result(FlutterError(code: "lock", message: "Device authentication unavailable", details: nil))
          return
        }
        authentication = auth
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self, weak auth] in
          guard let self = self, let auth = auth, self.authentication === auth else { return }
          self.invalidateReveal()
        }
        auth.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: recovery ? "日記を復元します" : "バックアップのパスワードを表示します") { ok, _ in
          DispatchQueue.main.async {
            guard self.authentication === auth else { result(nil); return }
            guard ok, !self.captured else { self.invalidateReveal(); result(nil); return }
            if recovery {
              self.authentication = nil
              result(true)
              return
            }
            self.verified = result
            self.finishAuthentication()
          }
        }
        return
      }
      if call.method == "cancelRead" {
        let coordinator = readCoordinator
        readCoordinator = nil
        readers.async { coordinator?.cancel() }
        result(nil)
        return
      }
      if call.method == "cancelReveal" {
        invalidateReveal()
        result(nil)
        return
      }
      if ["policy", "setProtection", "setPassword"].contains(call.method) {
        run(result) {
          var state = try BackupVault.load()
          if call.method == "setPassword" {
            guard let secret = call.arguments as? String, (12...1024).contains(secret.utf8.count) else { throw BackupFailure.invalid }
            state.password = secret
            state.protected = true
            try state.save()
          } else if call.method == "setProtection" {
            guard let value = call.arguments as? Bool else { throw BackupFailure.invalid }
            state.protected = value
            try state.save()
          }
          return state.status
        }
        return
      }
      if call.method == "folder" || call.method == "read" {
        guard pending == nil, let root = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
          .filter({ $0.activationState == .foregroundActive })
          .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController,
          root.presentedViewController == nil else { result(failure()); return }
        folder = call.method == "folder"
        pending = result
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: folder ? [.folder] : [.item], asCopy: false)
        picker.delegate = self
        picker.allowsMultipleSelection = false
        root.present(picker, animated: true)
        return
      }
      guard let args = call.arguments as? [String: Any] else { result(failure()); return }
      run(result) {
        if call.method == "settle", let token = args["folder"] as? String,
           let bookmark = Data(base64Encoded: token), let request = args["request"] as? String,
           let committed = args["committed"] as? Bool {
          var stale = false
          guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI],
            relativeTo: nil, bookmarkDataIsStale: &stale), !stale else { throw BackupWriteError.access }
          return try self.coordinate(url, writing: true) { directory in
            try FixedBackup(directory: directory, records: BackupVault.directory(), limit: BackupCipher.limit)
              .settle(request, committed: committed)
          }
        }
        guard let data = (args["data"] as? FlutterStandardTypedData)?.data else { throw BackupFailure.invalid }
        if call.method == "write", let token = args["folder"] as? String,
           let bookmark = Data(base64Encoded: token), data.count <= BackupCipher.limit {
          let policy = try BackupVault.load()
          guard policy.protected ? (data.starts(with: [79,83,72,78]) && policy.password != nil) : data.first == 123 else {
            throw BackupFailure.invalid
          }
          var stale = false
          guard let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI],
            relativeTo: nil, bookmarkDataIsStale: &stale), !stale else { throw BackupWriteError.access }
          return try self.coordinate(url, writing: true) { directory in
            try FixedBackup(directory: directory, records: BackupVault.directory(), limit: BackupCipher.limit).save(data, request: args["request"] as? String)
          }
        }
        let supplied = args["password"] as? String
        let stored = supplied == nil ? try BackupVault.load().password : nil
        guard ["seal", "open"].contains(call.method), let password = supplied ?? stored else {
          throw BackupFailure.invalid
        }
        return FlutterStandardTypedData(bytes: try BackupCipher.transform(data, password: password, seal: call.method == "seal"))
      }
    }
  }

  private func failure() -> FlutterError {
    FlutterError(code: "backup", message: "Operation unavailable", details: nil)
  }
  private let readers = DispatchQueue(label: "oshaberi.restore", attributes: .concurrent)
  private func run(_ result: @escaping FlutterResult, reading: Bool = false, _ action: @escaping () throws -> Any) {
    (reading ? readers : worker).async {
      do {
        let value = try action()
        DispatchQueue.main.async { result(value) }
      } catch {
        let ns = error as NSError
        var code = (error as? BackupWriteError)?.rawValue ?? "backup"
        if ns.domain == NSCocoaErrorDomain {
          switch ns.code {
          case NSFileWriteOutOfSpaceError: code = "space"
          case NSFileWriteNoPermissionError, NSFileReadNoPermissionError: code = "access"
          case NSFileWriteFileExistsError: code = "conflict"
          default: break
          }
        }
        let failure = FlutterError(code: code, message: "Operation unavailable", details: nil)
        DispatchQueue.main.async { result(failure) }
      }
    }
  }
  private func read(_ url: URL) throws -> Data {
    guard url.pathExtension.lowercased() == "oshaberi" else { throw BackupFailure.invalid }
    let handle = try FileHandle(forReadingFrom: url)
    defer { try? handle.close() }
    var bytes = Data()
    while let chunk = try handle.read(upToCount: 65536), !chunk.isEmpty {
      guard bytes.count + chunk.count <= BackupCipher.limit else { throw BackupFailure.invalid }
      bytes.append(chunk)
    }
    return bytes
  }
  private func coordinate(_ url: URL, writing: Bool, using coordinator: NSFileCoordinator = NSFileCoordinator(), _ body: (URL) throws -> Any) throws -> Any {
    guard url.startAccessingSecurityScopedResource() else { throw BackupWriteError.access }
    defer { url.stopAccessingSecurityScopedResource() }
    var error: NSError?
    var answer: Result<Any, Error>?
    if writing {
      coordinator.coordinate(writingItemAt: url, options: .forMerging, error: &error) { target in
        answer = Result { try body(target) }
      }
    } else {
      coordinator.coordinate(readingItemAt: url, options: [], error: &error) { target in
        answer = Result { try body(target) }
      }
    }
    if let error { throw error }
    guard let answer else { throw BackupWriteError.unsupported }
    return try answer.get()
  }
  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    let reply = pending
    pending = nil
    reply?(nil)
  }
  func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
    guard let reply = pending else { return }
    pending = nil
    let pickingFolder = folder
    let coordinator = NSFileCoordinator()
    if !pickingFolder { readCoordinator = coordinator }
    run(reply, reading: !pickingFolder) {
      guard urls.count == 1, let url = urls.first else { throw BackupFailure.invalid }
      if pickingFolder {
        guard url.startAccessingSecurityScopedResource() else { throw BackupWriteError.access }
        defer { url.stopAccessingSecurityScopedResource() }
        return try url.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil,
          relativeTo: nil).base64EncodedString()
      }
      return try self.coordinate(url, writing: false, using: coordinator) { FlutterStandardTypedData(bytes: try self.read($0)) }
    }
  }
}
