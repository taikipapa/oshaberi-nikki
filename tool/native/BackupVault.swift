import LocalAuthentication

// Only an installation identifier lives in the app container. Keychain data
// is device-only and is never queried without this non-restorable identifier.
struct BackupVault: Codable {
  var protected = true
  var password: String?
  var status: [String: Bool] { ["protected": protected, "saved": password != nil] }

  private static func query() throws -> [String: Any] {
    let fm = FileManager.default
    let support = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    var directory = support.appendingPathComponent("BackupInstallation", isDirectory: true)
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    try directory.setResourceValues(values)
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
