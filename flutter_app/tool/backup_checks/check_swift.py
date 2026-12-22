"""Exercise the shared Darwin file operations in a disposable local directory."""
from pathlib import Path
import subprocess
import tempfile

app = Path(__file__).resolve().parents[2] / "ios/Runner/AppDelegate.swift"
source = app.read_text().split("// FixedBackup begins")[1].split("// FixedBackup ends")[0]
for statement, point in [
    ("try handle.synchronize()", "space"),
    ("try move(stage, final, swap: old != nil)", "unsupported"),
    ("published = true", "verify"),
    ("if old != nil && request == nil { try files.removeItem(at: stage) }", "access"),
]:
    assert source.count(statement) == 1
    fault = f'if inject == "{point}" {{ throw BackupWriteError.{point} }}'
    replacement = statement + "\n      " + fault if point == "verify" else fault + "\n      " + statement
    source = source.replace(statement, replacement)
checks = r"""
let fm = FileManager.default
let root = URL(fileURLWithPath: CommandLine.arguments[1])
let old = Data(repeating: 1, count: 1024)
let next = Data(repeating: 2, count: 3072)
let receipts = root.appendingPathComponent("receipts")
try fm.createDirectory(at: receipts, withIntermediateDirectories: true)
for point in ["partial","late","committed","first"] {
  let dir = root.appendingPathComponent(point)
  try fm.createDirectory(at:dir,withIntermediateDirectories:true)
  let tx=FixedBackup(directory:dir,records:receipts,limit:4096)
  let target=dir.appendingPathComponent(FixedBackup.name)
  if point != "first" { _ = try tx.save(old) }
  _ = try tx.save(next,request:"tx")
  let pending = try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil).first { $0.pathExtension == "pending" }
  if point == "partial" {
    try old.write(to:target)
    try next.prefix(7).write(to:pending!)
  }
  let restart=FixedBackup(directory:dir,records:receipts,limit:4096)
  for _ in 1...2 { _ = try restart.settle("tx",committed:point=="committed") }
  if point=="first" { precondition(!fm.fileExists(atPath:target.path)) }
  else { let data=try Data(contentsOf:target); precondition(data == (point=="committed" ? next : old)) }
  _ = try restart.save(next,request:"retry")
  _ = try restart.settle("retry",committed:true)
  if point=="partial" { let partial=try Data(contentsOf:pending!); precondition(partial.count==7) }
  print("journal restart and retry: " + point)
}
for point in ["space", "unsupported", "verify", "access", "restart", "conflict"] {
  let dir = root.appendingPathComponent(point)
  try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  let tx = FixedBackup(directory: dir, records: receipts, limit: 4096)
  let target = dir.appendingPathComponent(FixedBackup.name)
  let legacy = dir.appendingPathComponent("Oshaberi-" + UUID().uuidString + ".oshaberi")
  try old.write(to: legacy)
  if point == "conflict" {
    try old.write(to: target)
    do { _ = try tx.save(next); fatalError() } catch BackupWriteError.conflict {}
    let bytes = try Data(contentsOf: target)
    precondition(bytes == old)
    print("foreign file preserved")
    continue
  }
  _ = try tx.save(old)
  if point == "restart" {
    let key = SHA256.hash(data: Data(dir.standardizedFileURL.path.utf8)).map { String(format: "%02x", $0) }.joined()
    let record = receipts.appendingPathComponent("fixed-" + key)
    let id = UUID()
    let pending = dir.appendingPathComponent("Oshaberi-" + id.uuidString + ".pending")
    let journal = ["id":id.uuidString, "old":Data(SHA256.hash(data: old)).base64EncodedString(),
      "new":Data(SHA256.hash(data: next)).base64EncodedString()]
    try JSONSerialization.data(withJSONObject: journal).write(to: record)
    try next.write(to: pending)
  } else {
    inject = point
    do { _ = try tx.save(next); fatalError() } catch let error as BackupWriteError {
      precondition(error.rawValue == point)
    }
    inject = ""
  }
  let previous = try Data(contentsOf: target)
  precondition(previous == old)
  for _ in 0..<3 { _ = try tx.save(next) }
  let files = try fm.contentsOfDirectory(atPath: dir.path)
  let saved = try Data(contentsOf: target), untouched = try Data(contentsOf: legacy)
  precondition(files.count == 2 && saved == next && untouched == old)
  try old.write(to: target)
  do { _ = try tx.save(next); fatalError() } catch BackupWriteError.conflict {}
  print("previous intact, retry and external edit: " + point)
}
"""
with tempfile.TemporaryDirectory(prefix="fixed-darwin-") as tmp:
    file = Path(tmp) / "check.swift"
    file.write_text('import Foundation\nimport CryptoKit\nvar inject = ""\n' + source + checks)
    subprocess.run(["swift", str(file), tmp], check=True)
