import CryptoKit
import Foundation

struct Pose {
  var vertices: [AMVertex] = []
  var batches: [AMBatch] = []
  var count: Int { vertices.count }
}

struct Clip {
  var duration: Float
  var frames: [Pose]
}

// All offsets and draw ranges are checked before handing data to Metal.
final class Motion {
  var pages: [String] = []
  var clips: [Clip] = []
  private(set) var cost = 0
  init(_ url: URL) throws {
    let data = try Data(contentsOf: url, options: .mappedIfSafe)
    let invalid = PetError("动作文件已损坏或版本不匹配")
    guard data.count <= 192 * 1024 * 1024, data.starts(with: "ARKM0001".utf8) else { throw invalid }
    cost = data.count
    var offset = 8
    func copy<T>(_ count: Int, _ empty: T) throws -> [T] {
      let bytes = count * MemoryLayout<T>.stride
      guard count >= 0, offset + bytes <= data.count else { throw invalid }
      var values = Array(repeating: empty, count: count)
      _ = values.withUnsafeMutableBytes { data.copyBytes(to: $0, from: offset..<offset + bytes) }
      offset += bytes
      return values
    }
    func integer() throws -> Int { Int(try copy(1, Int32.zero)[0]) }
    while true {
      let length = try integer()
      if length == 0 { break }
      guard (1...1024).contains(length), pages.count < 64,
        let name = String(bytes: try copy(length, UInt8.zero), encoding: .utf8), safeName(name)
      else { throw invalid }
      pages.append(name)
    }
    for _ in 0..<4 {
      let duration = try copy(1, Float.zero)[0]
      let n = try integer()
      guard (0...120).contains(duration), (0...3600).contains(n), (duration > 0) == (n > 0) else {
        throw invalid
      }
      var frames: [Pose] = []
      for _ in 0..<n {
        let nv = try integer()
        let nb = try integer()
        let vertices = try copy(nv, AMVertex())
        let batches = try copy(nb, AMBatch())
        guard
          vertices.allSatisfy({
            abs($0.x) < 1e7 && abs($0.y) < 1e7 && abs($0.u) < 100 && abs($0.v) < 100
          }),
          batches.allSatisfy({
            pages.indices.contains(Int($0.page)) && (0...3).contains($0.blend) && $0.first >= 0
              && $0.count > 0 && $0.count % 3 == 0 && Int($0.first) + Int($0.count) <= nv
          })
        else { throw invalid }
        frames.append(Pose(vertices: vertices, batches: batches))
      }
      clips.append(Clip(duration: duration, frames: frames))
    }
    guard offset == data.count, !pages.isEmpty, clips[0].frames.first?.count ?? 0 > 0 else {
      throw invalid
    }
  }
}

extension Model {
  func playbackFile() throws -> URL {
    let file = atlas.deletingPathExtension().appendingPathExtension("arkmotion")
    if FileManager.default.fileExists(atPath: file.path) { return file }
    let binary = try validate()
    let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
      .appendingPathComponent(Bundle.main.bundleIdentifier!)
    var hash = SHA256()
    hash.update(data: try Data(contentsOf: atlas))
    hash.update(data: try Data(contentsOf: skeleton))
    let cache = dir.appendingPathComponent(
      hash.finalize().map { String(format: "%02x", $0) }.joined() + ".arkmotion")
    if FileManager.default.fileExists(atPath: cache.path) { return cache }
    #if TESTING
      let tool = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/arkmates-export")
    #else
      let tool = Desktop.file.deletingLastPathComponent().appendingPathComponent(
        "Tools/arkmates-export")
    #endif
    guard FileManager.default.isExecutableFile(atPath: tool.path) else {
      throw PetError("原始 Spine 文件需要本地转换工具。请按项目 README 安装，或导入带 .arkmotion 文件的目录。")
    }
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let temp = dir.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: temp) }
    let lines = try String(contentsOf: atlas, encoding: .utf8).components(separatedBy: .newlines)
    let normalized = dir.appendingPathComponent(UUID().uuidString + ".atlas")
    defer { try? FileManager.default.removeItem(at: normalized) }
    try lines.filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("pma:") }
      .joined(separator: "\n").write(to: normalized, atomically: true, encoding: .utf8)
    let process = Process()
    process.executableURL = tool
    process.arguments = [normalized.path, skeleton.path, binary ? "binary" : "json", temp.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else { throw PetError("转换失败，请检查图集、骨骼版本和文件完整性。") }
    try FileManager.default.moveItem(at: temp, to: cache)
    return cache
  }
}
