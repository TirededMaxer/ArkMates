import AppKit

func safeName(_ name:String) -> Bool {
    !name.isEmpty && name != "." && !name.contains("..") && !name.contains(where:{ "/\\:\0".contains($0) })
}

struct Model: Identifiable, Codable, Equatable {
    var name: String
    var atlas: URL
    var skeleton: URL
    var pma = false
    var id: String { atlas.path }
    var folder: URL { atlas.deletingLastPathComponent() }
    static var example: Model {
        let dir = Bundle.main.resourceURL!.appendingPathComponent("Example")
        return Model(name:"糯米",atlas:dir.appendingPathComponent("Mochi.atlas"),skeleton:dir.appendingPathComponent("Mochi.json"))
    }
    func validate() throws -> Bool {
        let atlasText = try String(contentsOf:atlas,encoding:.utf8)
        guard atlasText.contains("size:"), atlasText.contains("xy:"), atlasText.contains("repeat:") else {
            throw PetError("需要 Spine 3.8 格式的图集")
        }
        let bytes = try Data(contentsOf:skeleton)
        let invalid = PetError("需要有效的 Spine 3.8 骨骼文件")
        guard bytes.count>32, bytes.count<64*1024*1024 else { throw invalid }
        if bytes.first(where:{ ![9,10,13,32].contains($0) }) == 123 {
            guard let json = try JSONSerialization.jsonObject(with:bytes) as? [String:Any],
                  let header = json["skeleton"] as? [String:Any],
                  (header["spine"] as? String)?.hasPrefix("3.8.") == true,
                  let bones = json["bones"] as? [Any], !bones.isEmpty, json["animations"] != nil else { throw invalid }
            return false
        }
        let versionOffset = max(1,Int(bytes[0]))
        guard versionOffset+9 < bytes.count, (6...12).contains(bytes[versionOffset]),
              bytes.dropFirst(versionOffset+1).starts(with:"3.8.".utf8) else { throw invalid }
        return true
    }
    static func scan(_ root:URL) throws -> [Model] {
        let fm = FileManager.default
        var models = [Model]()
        let index = root.appendingPathComponent("models_data.json")
        if fm.fileExists(atPath:index.path) {
            let raw = try JSONSerialization.jsonObject(with:Data(contentsOf:index)) as? [String:Any]
            let storage = raw?["storageDirectory"] as? [String:String] ?? [:]
            let desc = raw?["gameDataVersionDescription"] as? String ?? ""
            let pma = desc.contains("ArkUnpacker") && (desc.split(separator:" ").first(where:{ $0.hasPrefix("20") && $0.contains("-") }) ?? "") >= "2025-03-01"
            for (id,item) in raw?["data"] as? [String:[String:Any]] ?? [:] {
                let type = item["type"] as? String ?? "Operator"
                let dir = storage[type] ?? (type == "Enemy" ? "models_enemies" : "models")
                guard ["Operator","Enemy"].contains(type),safeName(id),safeName(dir),
                      let files = item["assetList"] as? [String:Any] else { continue }
                func first(_ key:String)->String? { (files[key] as? [String])?.first ?? files[key] as? String }
                guard let a = first(".atlas"), let s = first(".skel") ?? first(".json"),safeName(a),safeName(s) else { continue }
                let base = root.appendingPathComponent(dir).appendingPathComponent(id)
                let atlas = base.appendingPathComponent(a), skeleton = base.appendingPathComponent(s)
                guard fm.fileExists(atPath:atlas.path),fm.fileExists(atPath:skeleton.path) else { continue }
                let name = item["name"] as? String ?? id
                let skin = item["skinGroupName"] as? String ?? ""
                models.append(Model(name:skin.isEmpty ? name : name+" · "+skin,atlas:atlas,skeleton:skeleton,pma:pma))
            }
        } else {
            let entries = try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)
            for atlas in entries where atlas.pathExtension.lowercased()=="atlas" {
                let stem = atlas.deletingPathExtension()
                if let skel = [stem.appendingPathExtension("skel"),stem.appendingPathExtension("json"),stem].first(where:{fm.fileExists(atPath:$0.path)}) {
                    models.append(Model(name:stem.lastPathComponent,atlas:atlas,skeleton:skel))
                }
            }
        }
        guard !models.isEmpty else { throw PetError("未找到本地模型。请选择包含 models_data.json 的素材库或含同名 .atlas 和骨骼文件的目录。") }
        return models.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

struct Companion: Identifiable, Codable {
    var id = UUID()
    var imported: Model?
    var model: Model { imported ?? .example }
    var location: CGPoint?
    var size = 230.0, opacity = 1.0, speed = 45.0, rest = 30.0
    var patrol = false, locked = false, passthrough = false, visible = true
    var lower = 0.0, upper = 1.0
    var sound = true, volume = 0.45
    var voice: URL?
    var voiceVolume = 0.75
}
struct Preferences: Codable {
    var pets = [Companion()]
    var library:URL?
    var fps = 30
    var onAllSpaces = true
    var openSettings = true
}
