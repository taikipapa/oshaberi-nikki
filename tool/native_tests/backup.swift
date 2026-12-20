import Foundation

let password = readLine()!
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let original = Data("おしゃべり日記 0点 📝".utf8)
if CommandLine.arguments[2] == "seal" {
  let sealed = try BackupCipher.transform(original, password: password, seal: true)
  precondition(sealed.count == original.count + 52)
  try sealed.write(to: folder.appendingPathComponent("swift.oshaberi"), options: .withoutOverwriting)
} else {
  for mode in ["true", "false"] {
    var sealed = try Data(contentsOf: folder.appendingPathComponent("android-\(mode).oshaberi"))
    let clear = try BackupCipher.transform(sealed, password: password, seal: false)
    precondition(clear == original)
    sealed[sealed.count-1] ^= 1
    precondition((try? BackupCipher.transform(sealed, password: password, seal: false)) == nil)
  }
  print("CryptoKit: both Android exports and tag modification passed")
}
