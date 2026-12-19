import AppKit

extension Desktop {
  // Optional independent exports. Supply paired NAME/NAME.{atlas,skel,json} and PNG pages.
  func testPairs(_ root: URL) throws {
    let files = try FileManager.default.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
    guard !files.isEmpty else { throw PetError("No test pairs") }
    for dir in files {
      let name = dir.lastPathComponent
      let stem = dir.appendingPathComponent(name)
      let model = Model(
        name: name, atlas: stem.appendingPathExtension("atlas"),
        skeleton: stem.appendingPathExtension("skel"))
      var json = model
      json.skeleton = stem.appendingPathExtension("json")
      let a = try Rig(model, gpu)
      let b = try Rig(json, gpu)
      guard let first = a.motion.skeleton, let second = b.motion.skeleton,
        first.names == second.names
      else { throw invalidRig }
      var samples = 0
      var changed = false
      for k in first.actions.indices where first.actions[k] != nil {
        let duration = a.play(k)
        let rest = first.pose(k, 0)
        for t: Float in [0, 0.1, 0.23, 0.5, 0.71, 0.9] {
          let x = first.pose(k, t * duration)
          let y = second.pose(k, t * duration)
          guard x.count > 0, x.count == y.count, x.batches.count == y.batches.count else {
            throw PetError("Different draw lists: " + name)
          }
          for (v, w) in zip(x.vertices, y.vertices) {
            guard abs(v.u - w.u) < 0.01, abs(v.v - w.v) < 0.01,
              abs(v.x - w.x) < a.span * 0.01, abs(v.y - w.y) < a.span * 0.01
            else {
              throw PetError("Different vertex/UV: " + name)
            }
          }
          changed = changed || rest.vertices.map { $0.x } != x.vertices.map { $0.x }
          samples += 1
        }
      }
      guard changed else { throw PetError("No animation: " + name) }
      let standalone = try Actor(Companion(imported: model), gpu: gpu, index: 1)
      standalone.apply(standalone.config, allSpaces: false)
      standalone.stage.render(walking: false)
      guard standalone.stage.transform.z != 0, standalone.stage.frameData.count > 0 else {
        throw invalidRig
      }
      standalone.panel.orderOut(nil)
      print("PASS Metal and binary/JSON parity:", name, samples, "samples")
    }
  }
}
