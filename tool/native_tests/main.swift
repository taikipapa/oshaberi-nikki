import Foundation
import CryptoKit

let root = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
let bundle = "com.daitaina.oshaberi-nikki"
let current = root.appendingPathComponent("Library/Application Support/\(bundle)/RCTAsyncLocalStorage_V1")
let old = root.appendingPathComponent("Documents/RNCAsyncLocalStorage_V1")
func write(_ directory: URL, _ values: [String: Any]) throws {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: values).write(to: directory.appendingPathComponent("manifest.json"))
}
func verify(_ value: Bool) { if !value { fatalError("Verification failed") } }
func blocked(_ action: () throws -> Void) {
    do { try action(); fatalError("Expected blocked legacy read") } catch { }
}
let reader = LegacyStorage(root: root, bundleID: bundle)
try verify(reader.read().isEmpty)
try write(current, ["app_settings": "{\"selectedCharacterId\":\"serina\"}", "diary_2026-12-16": NSNull(), "unknown": "残す"])
let key = "diary_2026-12-16"
let hash = Insecure.MD5.hash(data: Data(key.utf8)).map { String(format:"%02x", $0) }.joined()
let text = String(repeating: "日本語😊", count: 600)
try Data(text.utf8).write(to: current.appendingPathComponent(hash))
let originalManifest = try Data(contentsOf: current.appendingPathComponent("manifest.json"))
let originalExternal = try Data(contentsOf: current.appendingPathComponent(hash))
let snapshot = try reader.read()
verify(snapshot[key] == text && snapshot["unknown"] == "残す")
try write(old, snapshot)
try verify(reader.read() == snapshot) // identical stores are safe; no union
try write(old, ["app_settings":"different"])
blocked { _ = try reader.read() }
try verify(Data(contentsOf: current.appendingPathComponent("manifest.json")) == originalManifest)
try verify(Data(contentsOf: current.appendingPathComponent(hash)) == originalExternal)
try FileManager.default.removeItem(at: old.appendingPathComponent("manifest.json"))
try Data("unknown".utf8).write(to:old.appendingPathComponent("orphan"))
blocked { _ = try reader.read() }
try FileManager.default.removeItem(at: old)
try FileManager.default.removeItem(at: current.appendingPathComponent(hash))
blocked { _ = try reader.read() }
try write(current, ["bad": 123])
blocked { _ = try reader.read() }
try Data("not json".utf8).write(to: current.appendingPathComponent("manifest.json"))
blocked { _ = try reader.read() }
print("Native iOS reader: absent, inline, external UTF-8, identical/conflicting stores, missing manifest/file, invalid value/JSON and original byte preservation PASS")

let permissionRoot = root.appendingPathComponent("permission-case")
let permissionDirectory = permissionRoot.appendingPathComponent("Documents/RNCAsyncLocalStorage_V1")
try write(permissionDirectory, ["diary": "permission fixture"])
let permissionReader = LegacyStorage(root: permissionRoot, bundleID: bundle)
try verify(permissionReader.read()["diary"] == "permission fixture")
let permissionParent = permissionDirectory.deletingLastPathComponent()
try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: permissionParent.path)
blocked { _ = try permissionReader.read() }
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: permissionParent.path)
try verify(permissionReader.read()["diary"] == "permission fixture")
print("Native iOS reader: inaccessible parent blocks; readable retry preserves legacy PASS")
