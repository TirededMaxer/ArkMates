import Foundation
import simd

// Shared layout with the Metal vertex shader and earlier .arkmotion files.
struct AMVertex {
  var x: Float = 0, y: Float = 0, u: Float = 0, v: Float = 0, r: Float = 0, g: Float = 0,
    b: Float = 0, a: Float = 0
}
struct AMBatch {
  var page: Int32 = 0, blend: Int32 = 0, first: Int32 = 0, count: Int32 = 0
}

struct Pose {
  var vertices: [AMVertex] = []
  var batches: [AMBatch] = []
  var count: Int { vertices.count }

  // Size relative to the idle canvas. Anchor to the idle center even for asymmetric effects.
  func extent(center: SIMD2<Float>, span: Float) -> SIMD2<Float> {
    var radius = SIMD2<Float>.zero
    for v in vertices where v.a > 0 {
      let offset = SIMD2(v.x, v.y) - center
      radius = simd_max(radius, SIMD2(abs(offset.x), abs(offset.y)))
    }
    return radius * (2 / span)
  }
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
  private(set) var skeleton: Skeleton38?
  init(model: Model) throws {
    let rig = try Skeleton38(model)
    skeleton = rig
    pages = rig.atlas.pages
    cost = ((try? model.skeleton.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) * 8
    for (index, action) in rig.actions.enumerated() {
      let first = index == 0 ? rig.pose(0, 0) : Pose()
      clips.append(Clip(duration: action?.duration ?? 0, frames: index == 0 ? [first] : []))
    }
    guard clips[0].frames[0].count > 0 else { throw PetError("模型的待机动作没有可绘制的图层") }
  }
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
