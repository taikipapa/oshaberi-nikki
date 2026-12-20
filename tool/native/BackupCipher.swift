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
