import AppKit
import CryptoKit
import ImageIO

private final class Transfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
  let notify: @Sendable (Int64, Int64) -> Void
  let limit: Int64
  var last = 0.0
  init(_ limit: Int, _ notify: @escaping @Sendable (Int64, Int64) -> Void) {
    self.limit = Int64(limit)
    self.notify = notify
  }
  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask,
    didFinishDownloadingTo location: URL
  ) {}
  func urlSession(
    _ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64
  ) {
    if totalBytesWritten > limit || totalBytesExpectedToWrite > limit {
      downloadTask.cancel()
      return
    }
    let time = ProcessInfo.processInfo.systemUptime
    if time - last > 0.12 || totalBytesWritten == totalBytesExpectedToWrite {
      last = time
      notify(totalBytesWritten, totalBytesExpectedToWrite)
    }
  }
}

enum OnlineLibrary {
  static let upstream = "https://raw.githubusercontent.com/isHarryh/Ark-Models/main/"
  static let mirrors = ["cdn", "fastly", "gcore"].map {
    "https://" + $0 + ".jsdelivr.net/gh/isHarryh/Ark-Models@main/"
  }
  static let example =
    "https://raw.githubusercontent.com/TirededMaxer/ArkMates/8fe50b5664f4c142af0ff5467c12db64664ac5b8/Examples/"
  static let session = URLSession(configuration: .ephemeral)
  static let catalogs = Desktop.file.deletingLastPathComponent().appendingPathComponent("Catalogs")
  static let popular = ["002_amiya", "003_kalts", "103_angel", "102_texas", "377_gdglow"]
  typealias Reporter = @Sendable (String, Double) -> Void
  static func routes(_ base: String) -> [String] {
    let known = [upstream] + mirrors
    return known.contains(base) ? [base] + known.filter { $0 != base } : [base]
  }
  static func normalize(_ input: String) throws -> String {
    let raw = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let base = URL(string: raw), base.scheme == "https", base.host != nil, base.user == nil,
      base.password == nil, base.query == nil, base.fragment == nil
    else { throw PetError("请输入素材库的 HTTPS 根目录") }
    return raw.hasSuffix("/") ? raw : raw + "/"
  }
  static func destination(_ base: String, parent: URL?, current: URL?) -> URL {
    let root = parent?.appendingPathComponent("ArkMates") ?? catalogs
    let label =
      routes(base).count > 1
      ? "Ark-Models"
      : SHA256.hash(data: Data(base.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    if let current,
      current.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
      let old = try? String(
        contentsOf: current.appendingPathComponent("source.txt"), encoding: .utf8),
      routes(base).contains(old)
    {
      return current
    }
    return root.appendingPathComponent(label)
  }
  static func download(
    _ url: URL, limit: Int, progress: @escaping @Sendable (Int64, Int64) -> Void = { _, _ in }
  ) async throws -> Data {
    guard url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else {
      throw PetError("请使用 HTTPS 地址")
    }
    let request = URLRequest(url: url, timeoutInterval: 12)
    let (local, response) = try await session.download(
      for: request, delegate: Transfer(limit, progress))
    defer { try? FileManager.default.removeItem(at: local) }
    let code = (response as? HTTPURLResponse)?.statusCode
    if code == 404 { throw URLError(.fileDoesNotExist) }
    guard code == 200, response.url?.scheme == "https",
      let size = try local.resourceValues(forKeys: [.fileSizeKey]).fileSize,
      (1...limit).contains(size)
    else { throw PetError("下载失败或文件过大 · " + url.lastPathComponent) }
    return try Data(contentsOf: local)
  }
  static func valid(_ data: Data, file: String, atlas: String, skeleton: String) -> Bool {
    if file == atlas {
      return data.count < 4_000_000 && data.range(of: Data("xy:".utf8)) != nil
        && data.range(of: Data("size:".utf8)) != nil
    }
    if file == skeleton {
      guard (33..<64 * 1024 * 1024).contains(data.count) else { return false }
      if data.first(where: { ![9, 10, 13, 32].contains($0) }) == 123 {
        return data.last(where: { ![9, 10, 13, 32].contains($0) }) == 125
      }
      return data.dropFirst(max(1, Int(data[0])) + 1).starts(with: "3.8.".utf8)
    }
    if file.lowercased().hasSuffix(".arkmotion") { return data.starts(with: "ARKM0001".utf8) }
    return data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])
      && data.suffix(12).elementsEqual([0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130])
  }
  static func safeDir(_ dir: URL) throws {
    guard (try? dir.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else {
      throw PetError("下载位置不能是符号链接")
    }
  }
  static func index(_ base: String, dir: URL, report: Reporter) async throws -> [Model] {
    try safeDir(dir.deletingLastPathComponent())
    try safeDir(dir)
    let file = dir.appendingPathComponent("models_data.json")
    let source = dir.appendingPathComponent("source.txt")
    if FileManager.default.fileExists(atPath: file.path) {
      guard let previous = try? String(contentsOf: source, encoding: .utf8),
        routes(base).contains(previous)
      else { throw PetError("该目录已有其他来源的素材，请另选下载位置") }
    }
    var failure: Error = PetError("目录不可用")
    for path in routes(base) {
      try Task.checkCancellation()
      guard let url = URL(string: path)?.appendingPathComponent("models_data.json") else {
        continue
      }
      report("同步目录 · " + (url.host ?? ""), 0)
      do {
        let bytes = try await download(url, limit: 32 * 1024 * 1024)
        let list = try Model.scan(dir, origin: base, bytes: bytes)
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try base.write(to: source, atomically: true, encoding: .utf8)
        try bytes.write(to: file, options: .atomic)
        return list
      } catch { failure = error }
    }
    throw failure
  }
  static func fetch(_ m: Model, root: URL, base: String, report: @escaping Reporter) async throws {
    let fm = FileManager.default
    let parent = m.folder.deletingLastPathComponent()
    guard let source = m.remote, let files = m.files, (3...20).contains(files.count),
      files.allSatisfy(safeName),
      parent.deletingLastPathComponent().standardizedFileURL.path == root.standardizedFileURL.path,
      source.absoluteString.hasPrefix(base)
    else { throw PetError("下载目录无效") }
    for path in [root.deletingLastPathComponent(), root, parent, m.folder] { try safeDir(path) }
    let temp = parent.appendingPathComponent(UUID().uuidString)
    try fm.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: temp) }
    var changed = [String]()
    for (i, file) in files.enumerated() {
      try Task.checkCancellation()
      func usable(_ data: Data) -> Bool {
        guard valid(data, file: file, atlas: files[0], skeleton: files[1]) else { return false }
        if file.lowercased().hasSuffix(".png") {
          guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetStatus(source) == .statusComplete,
            CGImageSourceCreateImageAtIndex(source, 0, nil) != nil
          else { return false }
        }
        return true
      }
      let names = file.lowercased() == file ? [file] : [file, file.lowercased()]
      let dest = temp.appendingPathComponent(file)
      var bytes: Data?
      for name in names {
        let path = m.folder.appendingPathComponent(name)
        try safeDir(path)
        if let data = try? Data(contentsOf: path, options: .mappedIfSafe), usable(data) {
          bytes = data
          break
        }
      }
      if bytes == nil {
        changed.append(file)
        let paths = routes(base)
        routesLoop: for route in paths.count == 1 ? paths + paths : paths {
          let folder = URL(string: route)!.appendingPathComponent(parent.lastPathComponent)
            .appendingPathComponent(m.folder.lastPathComponent)
          for name in names {
            try Task.checkCancellation()
            let url = folder.appendingPathComponent(name)
            let prefix = file + " · " + (url.host ?? "")
            report(prefix, Double(i) / Double(files.count))
            do {
              let data = try await download(url, limit: 192 * 1024 * 1024) { n, total in
                let partial = total > 0 ? min(1, Double(n) / Double(total)) : 0
                report(
                  prefix + " · " + ByteCountFormatter.string(fromByteCount: n, countStyle: .file),
                  (Double(i) + partial) / Double(files.count))
              }
              if usable(data) {
                bytes = data
                break routesLoop
              }
              break
            } catch let error as URLError where error.code == .fileDoesNotExist { continue } catch {
              break
            }
          }
        }
      }
      try Task.checkCancellation()
      guard let bytes else { throw PetError("下载或校验失败 · " + file) }
      try bytes.write(to: dest, options: .withoutOverwriting)
    }
    var check = m
    check.atlas = temp.appendingPathComponent(files[0])
    check.skeleton = temp.appendingPathComponent(files[1])
    let ready = check.atlas.deletingPathExtension().appendingPathExtension("arkmotion")
    let motion = try fm.fileExists(atPath: ready.path) ? Motion(ready) : Motion(model: check)
    guard
      motion.pages.allSatisfy({ page in
        files.contains(where: { $0.lowercased() == page.lowercased() })
      })
    else { throw PetError("图集引用了缺失的贴图") }
    try Task.checkCancellation()
    if !fm.fileExists(atPath: m.folder.path) {
      try fm.moveItem(at: temp, to: m.folder)
    } else {
      for file in changed {
        try Data(contentsOf: temp.appendingPathComponent(file)).write(
          to: m.folder.appendingPathComponent(file), options: .atomic)
      }
    }
  }
}

extension Desktop {
  @MainActor func begin(_ action: @escaping @MainActor () async -> Void) {
    guard !busy else { return }
    transfer = Task { @MainActor in await action() }
  }
  @MainActor private func reporter(_ index: Int = 0, _ count: Int = 1) -> OnlineLibrary.Reporter {
    let id = transferID
    let apply: @MainActor @Sendable (String, Double) -> Void = { [weak self] text, value in
      guard let self, self.busy, self.transferID == id else { return }
      self.progress = "\(index+1)/\(count) · " + text
      self.fraction = (Double(index) + value) / Double(count)
    }
    return { text, value in Task { @MainActor in apply(text, value) } }
  }
  @MainActor private func finish() {
    busy = false
    transfer = nil
    transferID = UUID()
    progress = ""
    fraction = 0
  }
  @MainActor func sync(_ input: String, to parent: URL? = nil) async {
    guard !busy else { return }
    busy = true
    defer { finish() }
    do {
      let base = try OnlineLibrary.normalize(input)
      let dir = OnlineLibrary.destination(base, parent: parent, current: prefs.library)
      let list = try await OnlineLibrary.index(base, dir: dir, report: reporter())
      models = [.example] + list
      prefs.library = dir
      prefs.librarySource = base
      prefs.destination = parent
      save()
    } catch { if !Task.isCancelled { message = error.localizedDescription } }
  }
  @MainActor func download(_ m: Model) async { await batch([m], deployFirst: true) }
  @MainActor func batch(_ list: [Model], deployFirst: Bool = false) async {
    guard !busy, let root = prefs.library, let base = prefs.librarySource, !list.isEmpty else {
      return
    }
    busy = true
    let id = current.id
    defer { finish() }
    var completed = 0
    var failed = 0
    var reason = ""
    for (i, model) in list.enumerated() {
      if Task.isCancelled { break }
      do {
        try await OnlineLibrary.fetch(
          model, root: root, base: base, report: reporter(i, list.count))
        completed += 1
      } catch {
        if Task.isCancelled { break }
        failed += 1
        reason = error.localizedDescription
        if failed == 5 && completed == 0 { break }
      }
    }
    if completed > 0 {
      do {
        let refreshed = try await Task.detached { try Model.scan(root, origin: base) }.value
        models = [.example] + refreshed
        gpu.cache.removeAllObjects()
        gpu.motions.removeAllObjects()
        if !Task.isCancelled, deployFirst, current.id == id,
          let ready = refreshed.first(where: { $0.id == list[0].id && $0.remote == nil })
        {
          deploy(ready)
        }
      } catch {
        message = error.localizedDescription
        return
      }
    }
    if !deployFirst || failed > 0 || Task.isCancelled {
      message =
        (Task.isCancelled ? "已停止。" : "")
        + "成功 \(completed) · 失败 \(failed) · 未处理 \(list.count-completed-failed)\n" + reason
    }
  }
}
