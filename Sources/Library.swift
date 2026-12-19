import CryptoKit
import Foundation
import ImageIO

enum OnlineLibrary {
  static let upstream = "https://raw.githubusercontent.com/isHarryh/Ark-Models/main/"
  static let example =
    "https://raw.githubusercontent.com/TirededMaxer/ArkMates/8fe50b5664f4c142af0ff5467c12db64664ac5b8/Examples/"
  static let session = URLSession(configuration: .ephemeral)
  static func download(_ url: URL, limit: Int) async throws -> Data {
    guard url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else {
      throw PetError("请使用 HTTPS 地址")
    }
    let request = URLRequest(url: url, timeoutInterval: 30)
    let (local, response): (URL, URLResponse)
    do {
      (local, response) = try await session.download(for: request)
    } catch let error as URLError where [.timedOut, .networkConnectionLost].contains(error.code) {
      try Task.checkCancellation()
      (local, response) = try await session.download(for: request)
    }
    defer { try? FileManager.default.removeItem(at: local) }
    guard (response as? HTTPURLResponse)?.statusCode == 200, response.url?.scheme == "https",
      let size = try local.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      (1...limit).contains(size)
    else {
      throw PetError("下载失败或文件过大 · " + url.lastPathComponent)
    }
    return try Data(contentsOf: local)
  }
  static func index(_ source: String) async throws -> URL {
    guard let base = URL(string: source.trimmingCharacters(in: .whitespacesAndNewlines)),
      base.scheme == "https", base.host != nil, base.query == nil, base.fragment == nil
    else { throw PetError("请输入素材库的 HTTPS 根目录") }
    let bytes = try await download(
      base.appendingPathComponent("models_data.json"), limit: 32 * 1024 * 1024)
    let key = SHA256.hash(data: Data(base.absoluteString.utf8) + bytes).map {
      String(format: "%02x", $0)
    }.joined()
    let dir = Desktop.file.deletingLastPathComponent().appendingPathComponent("Catalogs")
      .appendingPathComponent(key)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try bytes.write(to: dir.appendingPathComponent("models_data.json"), options: .atomic)
    try base.absoluteString.write(
      to: dir.appendingPathComponent("source.txt"), atomically: true, encoding: .utf8)
    return dir
  }
  static func fetch(_ m: Model) async throws {
    let fm = FileManager.default
    guard let source = m.remote, let files = m.files, files.count <= 20, files.allSatisfy(safeName),
      m.folder.standardizedFileURL.path.hasPrefix(
        Desktop.file.deletingLastPathComponent().appendingPathComponent("Catalogs").path + "/")
    else { throw PetError("下载目录无效") }
    let parent = m.folder.deletingLastPathComponent()
    let temp = parent.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: temp) }
    for file in files {
      let bytes = try await download(source.appendingPathComponent(file), limit: 192 * 1024 * 1024)
      try bytes.write(to: temp.appendingPathComponent(file), options: .withoutOverwriting)
    }
    var check = m
    check.atlas = temp.appendingPathComponent(m.atlas.lastPathComponent)
    check.skeleton = temp.appendingPathComponent(m.skeleton.lastPathComponent)
    let ready = check.atlas.deletingPathExtension().appendingPathExtension("arkmotion")
    let motion = try fm.fileExists(atPath: ready.path) ? Motion(ready) : Motion(model: check)
    for page in motion.pages {
      guard files.contains(page),
        let image = CGImageSourceCreateWithURL(temp.appendingPathComponent(page) as CFURL, nil),
        CGImageSourceCreateImageAtIndex(image, 0, nil) != nil
      else {
        throw PetError("模型贴图缺失或损坏 · " + page)
      }
    }
    try fm.moveItem(at: temp, to: m.folder)
  }
}

extension Desktop {
  @MainActor func sync(_ input: String) async {
    guard !busy else { return }
    busy = true
    defer { busy = false }
    do {
      let dir = try await OnlineLibrary.index(input)
      let list = try await Task.detached { try Model.scan(dir) }.value
      models = [.example] + list
      prefs.library = dir
      save()
    } catch { message = error.localizedDescription }
  }
  @MainActor func download(_ m: Model) async {
    guard !busy else { return }
    busy = true
    let id = current.id
    defer { busy = false }
    do {
      try await OnlineLibrary.fetch(m)
      if let root = prefs.library { loadLibrary(root) }
      if current.id == id, let ready = models.first(where: { $0.id == m.id && $0.remote == nil }) {
        deploy(ready)
      }
    } catch { message = error.localizedDescription }
  }
}
