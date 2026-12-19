import AppKit
import CryptoKit

func safeName(_ name: String) -> Bool {
  !name.isEmpty && name != "." && !name.contains("..")
    && !name.contains(where: { "/\\:\0".contains($0) })
}

struct Model: Identifiable, Codable, Equatable {
  var name: String
  var atlas: URL
  var skeleton: URL
  var pma = false
  var remote: URL?
  var files: [String]?
  var kind: String?
  var character: String?
  var english: String?
  var rarity: Int?
  var standard: Bool?
  var digest: String?
  var aliases: [String]?
  func includes(_ other: String) -> Bool { id == other || aliases?.contains(other) == true }
  var merged: Int { aliases?.filter { $0.hasPrefix("/") }.count ?? 0 }
  var detail: String {
    ([name] + (aliases ?? []).filter { !$0.hasPrefix("/") }).joined(separator: " · ")
  }
  var id: String { atlas.path }
  var folder: URL { atlas.deletingLastPathComponent() }
  static var example: Model {
    let dir = Bundle.main.resourceURL!.appendingPathComponent("Example")
    return Model(
      name: "糯米", atlas: dir.appendingPathComponent("Mochi.atlas"),
      skeleton: dir.appendingPathComponent("Mochi.json"))
  }
  func validate() throws -> Bool {
    let atlasText = try String(contentsOf: atlas, encoding: .utf8)
    guard atlasText.contains("size:"), atlasText.contains("xy:"), atlasText.contains("repeat:")
    else {
      throw PetError("需要 Spine 3.8 格式的图集")
    }
    let bytes = try Data(contentsOf: skeleton)
    let invalid = PetError("需要有效的 Spine 3.8 骨骼文件")
    guard bytes.count > 32, bytes.count < 64 * 1024 * 1024 else { throw invalid }
    if bytes.first(where: { ![9, 10, 13, 32].contains($0) }) == 123 {
      guard let json = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
        let header = json["skeleton"] as? [String: Any],
        (header["spine"] as? String)?.hasPrefix("3.8.") == true,
        let bones = json["bones"] as? [Any], !bones.isEmpty, json["animations"] != nil
      else { throw invalid }
      return false
    }
    let versionOffset = max(1, Int(bytes[0]))
    guard versionOffset + 9 < bytes.count, (6...12).contains(bytes[versionOffset]),
      bytes.dropFirst(versionOffset + 1).starts(with: "3.8.".utf8)
    else { throw invalid }
    return true
  }
  static func scan(_ root: URL, origin: String? = nil, bytes: Data? = nil) throws -> [Model] {
    let fm = FileManager.default
    var models = [Model]()
    let index = root.appendingPathComponent("models_data.json")
    if bytes != nil || fm.fileExists(atPath: index.path) {
      let raw =
        try JSONSerialization.jsonObject(with: bytes ?? Data(contentsOf: index)) as? [String: Any]
      let managed = Desktop.file.deletingLastPathComponent().appendingPathComponent("Catalogs")
      let source =
        origin
        ?? (root.path.hasPrefix(managed.path + "/")
          ? try? String(contentsOf: root.appendingPathComponent("source.txt"), encoding: .utf8)
          : nil)
      let storage = raw?["storageDirectory"] as? [String: String] ?? [:]
      let desc = raw?["gameDataVersionDescription"] as? String ?? ""
      let pma =
        desc.contains("ArkUnpacker")
        && (desc.split(whereSeparator: { $0.isWhitespace }).first(where: {
          $0.hasPrefix("20") && $0.contains("-")
        }) ?? "") >= "2025-03-01"
      for (id, item) in raw?["data"] as? [String: [String: Any]] ?? [:] {
        try Task.checkCancellation()
        let type = item["type"] as? String ?? "Operator"
        let dir = storage[type] ?? (type == "Enemy" ? "models_enemies" : "models")
        guard ["Operator", "Enemy"].contains(type), safeName(id), safeName(dir),
          let files = item["assetList"] as? [String: Any]
        else { continue }
        func first(_ key: String) -> String? {
          (files[key] as? [String])?.first ?? files[key] as? String
        }
        guard let a = first(".atlas"), let s = first(".skel") ?? first(".json"), safeName(a),
          safeName(s)
        else { continue }
        let base = root.appendingPathComponent(dir).appendingPathComponent(id)
        let images = files[".png"] as? [String] ?? [first(".png")].compactMap { $0 }
        var parts = [a, s] + images
        if let prepared = first(".arkmotion") { parts.append(prepared) }
        guard parts.allSatisfy(safeName), !images.isEmpty, parts.count <= 20 else { continue }
        func existing(_ file: String) -> URL {
          let named = base.appendingPathComponent(file)
          let lower = base.appendingPathComponent(file.lowercased())
          return !fm.fileExists(atPath: named.path) && fm.fileExists(atPath: lower.path)
            ? lower : named
        }
        let atlas = existing(a)
        let skeleton = existing(s)
        var hash = SHA256()
        let local = parts.allSatisfy { file in
          let url = existing(file)
          guard let data = try? Data(contentsOf: url, options: .mappedIfSafe),
            OnlineLibrary.valid(data, file: file, atlas: a, skeleton: s)
          else { return false }
          hash.update(data: Data(String(data.count).utf8))
          hash.update(data: data)
          return true
        }
        let remote =
          local
          ? nil
          : source.flatMap {
            URL(string: $0)?.appendingPathComponent(dir).appendingPathComponent(id)
          }
        guard local || remote != nil else { continue }
        let name = item["name"] as? String ?? id
        let skin = item["skinGroupName"] as? String ?? ""
        let tags = item["sortTags"] as? [String] ?? []
        let stars = tags.first(where: { $0.hasPrefix("Rarity_") }).flatMap { Int($0.dropFirst(7)) }
        models.append(
          Model(
            name: skin.isEmpty ? name : name + " · " + skin, atlas: atlas, skeleton: skeleton,
            pma: pma, remote: remote, files: remote == nil ? nil : parts, kind: type,
            character: name,
            english: item["appellation"] as? String, rarity: stars,
            standard: (item["skinGroupId"] as? String) == "DEFAULT",
            digest: local ? hash.finalize().description : nil))
      }
    } else {
      let entries = try fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)
      for atlas in entries where atlas.pathExtension.lowercased() == "atlas" {
        let stem = atlas.deletingPathExtension()
        if let skel = [
          stem.appendingPathExtension("skel"), stem.appendingPathExtension("json"), stem,
        ].first(where: { fm.fileExists(atPath: $0.path) }) {
          models.append(Model(name: stem.lastPathComponent, atlas: atlas, skeleton: skel))
        }
      }
    }
    guard !models.isEmpty else {
      throw PetError("未找到本地模型。请选择包含 models_data.json 的素材库或含同名 .atlas 和骨骼文件的目录。")
    }
    return models
  }
}

struct SoundProfile: Codable {
  var click = true
  var volume = 0.45
  var enabled = true
  var language = "中配"
  var voices: [String: URL] = [:]
  var voiceVolume = 0.75
}

struct Companion: Identifiable, Codable {
  var id = UUID()
  var imported: Model?
  var model: Model { imported ?? .example }
  var location: CGPoint?
  var size = 230.0, opacity = 1.0, speed = 63.0, rest = 30.0
  var patrol = true, locked = false, passthrough = false, visible = true
  var snap: Bool?, flipped: Bool?, height: Double?
  var lower = 0.0, upper = 1.0
  var sound = true, volume = 0.45
  var voice: URL?
  var voiceVolume = 0.75
  var profiles: [String: SoundProfile]?
  var note: String?
  var multiplier: Double?
  var strideRate: Double { min(2.5, max(0.4, multiplier ?? speed / (63 * size / 230))) }
  var soundKey: String {
    if let character = model.character { return (model.kind ?? "Local") + "/" + character }
    return model.id
  }
  var audio: SoundProfile {
    get {
      profiles?[soundKey]
        ?? SoundProfile(
          click: sound, volume: volume, voices: voice.map { ["中配": $0] } ?? [:],
          voiceVolume: voiceVolume)
    }
    set {
      if profiles == nil { profiles = [:] }
      let key = soundKey
      profiles?[key] = newValue
    }
  }
  var customized: Bool { profiles?[soundKey] != nil || voice != nil }
  func effective(_ defaults: SoundProfile?) -> SoundProfile {
    customized ? audio : (defaults ?? audio)
  }
  var title: String { note?.isEmpty == false ? note! : model.name }
  mutating func switchModel(_ item: Model?) {
    // A pre-0.2 slot may still have a single recording. Keep it with its original operator.
    if voice != nil {
      let old = audio
      audio = old
      voice = nil
    }
    imported = item
  }

}
struct Preferences: Codable {
  var pets = [Companion(multiplier: 1)]
  var library: URL?
  var librarySource: String?
  var destination: URL?
  var fps = 30
  var onAllSpaces = true
  var openSettings = true
  var hideFullscreen: Bool?
  var defaultAudio: SoundProfile?
  var activeID: UUID?
}
