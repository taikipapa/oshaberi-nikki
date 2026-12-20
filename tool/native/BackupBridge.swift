import UniformTypeIdentifiers

final class BackupBridge: NSObject, UIDocumentPickerDelegate {
  static let shared = BackupBridge()
  private var secure = false
  private var cover: UIView?
  private var authentication: LAContext?

  private override init() {
    super.init()
    let center = NotificationCenter.default
    center.addObserver(self, selector: #selector(coverSecrets), name: UIApplication.willResignActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(coverSecrets), name: UIScene.willDeactivateNotification, object: nil)
    center.addObserver(self, selector: #selector(uncover), name: UIApplication.didBecomeActiveNotification, object: nil)
    center.addObserver(self, selector: #selector(uncover), name: UIScene.didActivateNotification, object: nil)
  }
  @objc private func coverSecrets() {
    guard secure, cover == nil, let window = UIApplication.shared.connectedScenes
      .compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows }).first(where: { $0.isKeyWindow }) else { return }
    let shield = UIView(frame: window.bounds)
    shield.backgroundColor = .systemBackground
    shield.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    shield.isUserInteractionEnabled = false
    window.addSubview(shield)
    cover = shield
  }
  @objc private func uncover() {
    cover?.removeFromSuperview()
    cover = nil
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
        if !secure { uncover() }
        result(nil)
        return
      }
      if call.method == "reveal" {
        guard authentication == nil, UIApplication.shared.applicationState == .active else { result(failure()); return }
        let auth = LAContext()
        guard auth.canEvaluatePolicy(.deviceOwnerAuthentication, error: nil) else {
          result(FlutterError(code: "lock", message: "Device authentication unavailable", details: nil))
          return
        }
        authentication = auth
        auth.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "バックアップのパスワードを表示します") { ok, _ in
          DispatchQueue.main.async {
            guard self.authentication === auth else { result(nil); return }
            self.authentication = nil
            guard ok else { result(nil); return }
            self.run(result) {
              guard let password = try BackupVault.load().password else { throw BackupFailure.unavailable }
              return password
            }
          }
        }
        return
      }
      if call.method == "cancelReveal" {
        authentication?.invalidate()
        authentication = nil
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
      guard let args = call.arguments as? [String: Any],
            let data = (args["data"] as? FlutterStandardTypedData)?.data else { result(failure()); return }
      run(result) {
        if call.method == "write", let token = args["folder"] as? String,
           let bookmark = Data(base64Encoded: token), data.count <= BackupCipher.limit {
          let policy = try BackupVault.load()
          guard policy.protected ? (data.starts(with: [79,83,72,78]) && policy.password != nil) : data.first == 123 else {
            throw BackupFailure.invalid
          }
          var stale = false
          let url = try URL(resolvingBookmarkData: bookmark, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)
          guard !stale else { throw BackupFailure.unavailable }
          return try self.coordinate(url, writing: true) { directory in
            let name = "Oshaberi-\(UUID().uuidString).oshaberi"
            let file = directory.appendingPathComponent(name)
            try data.write(to: file, options: [.withoutOverwriting])
            guard try self.read(file) == data else { throw BackupFailure.invalid }
            return name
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
  private func run(_ result: @escaping FlutterResult, _ action: @escaping () throws -> Any) {
    worker.async {
      do {
        let value = try action()
        DispatchQueue.main.async { result(value) }
      } catch {
        DispatchQueue.main.async { result(self.failure()) }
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
  private func coordinate(_ url: URL, writing: Bool, _ body: (URL) throws -> Any) throws -> Any {
    guard url.startAccessingSecurityScopedResource() else { throw BackupFailure.unavailable }
    defer { url.stopAccessingSecurityScopedResource() }
    let coordinator = NSFileCoordinator()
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
    guard error == nil, let answer = answer else { throw BackupFailure.unavailable }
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
    run(reply) {
      guard urls.count == 1, let url = urls.first else { throw BackupFailure.invalid }
      if pickingFolder {
        guard url.startAccessingSecurityScopedResource() else { throw BackupFailure.unavailable }
        defer { url.stopAccessingSecurityScopedResource() }
        return try url.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil,
          relativeTo: nil).base64EncodedString()
      }
      return try self.coordinate(url, writing: false) { FlutterStandardTypedData(bytes: try self.read($0)) }
    }
  }
}
