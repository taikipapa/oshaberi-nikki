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
