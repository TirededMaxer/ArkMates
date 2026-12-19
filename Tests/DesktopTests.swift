import AppKit
import MetalKit

extension Desktop {
  func testDesktop(attempt: Int = 0) {
    // A cold launch can finish the first SwiftUI layout after the desktop frame.
    // Wait for both real render paths, retaining the assertions and a bounded timeout.
    if attempt < 50 && (preview?.transform.z ?? 0) == 0 {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        self.testDesktop(attempt: attempt + 1)
      }
      return
    }
    var checks = 0
    func expect(_ value: Bool, _ reason: String) {
      guard value else {
        fputs("FAIL \(reason)\n", stderr)
        exit(1)
      }
      checks += 1
      print("OK \(reason)")
    }
    guard Bundle.main.bundleIdentifier?.hasSuffix(".Tests") == true else { exit(2) }
    timer?.invalidate()
    guard let actor = actors[current.id] else { exit(3) }
    let panel = actor.panel
    let stage = actor.stage
    expect(
      panel.isVisible && !panel.isOpaque && !panel.canBecomeKey, "nonactivating transparent panel")
    expect(stage.frameData.count > 0 && stage.transform.z != 0, "Metal encoded animated geometry")
    expect(
      stage.layer?.contentsScale == panel.backingScaleFactor && panel.backingScaleFactor > 0,
      "standalone Metal layer has a valid screen scale")
    expect(stage.containsArt(CGPoint(x: 115, y: 115)), "opaque body hit")
    expect(!stage.containsArt(CGPoint(x: 1, y: 1)), "transparent corner passes through")
    expect(
      (preview?.frameData.count ?? 0) > 0 && (preview?.transform.z ?? 0) != 0,
      "SwiftUI preview encoded a frame")
    let center = CGPoint(x: panel.frame.midX, y: panel.frame.midY)
    let logical = actor.position
    _ = actor.fit(SIMD2(2.46, 1.51))
    expect(
      panel.frame.width > 2.46 * current.size && panel.frame.height > 1.51 * current.size
        && abs(panel.frame.midX - center.x) < 1 && abs(panel.frame.midY - center.y) < 1
        && actor.position == logical, "large effects preserve feet and drag origin")
    _ = actor.fit(SIMD2(repeating: 1))
    expect(panel.frame.width == current.size, "restore idle canvas")
    expect(
      stage.layer?.contentsScale == panel.backingScaleFactor,
      "desktop scale survives special-effect canvas resize")
    let rig = stage.rig
    expect(
      rig.motion.skeleton != nil
        && !FileManager.default.fileExists(
          atPath: Model.example.folder.appendingPathComponent("Mochi.arkmotion").path),
      "built-in example uses raw JSON")
    if let assets = ProcessInfo.processInfo.environment["ARK_TEST_SAMPLES"] {
      do { try testPairs(URL(fileURLWithPath: assets)) } catch {
        expect(false, error.localizedDescription)
      }
    }
    for kind in 0...3 {
      let duration = rig.play(kind)
      let first = rig.step(0.15)
      let positions = first.vertices.map { $0.y }
      let later = rig.step(duration / 5)
      let other = later.vertices.map { $0.y }
      expect(duration > 0 && !positions.isEmpty && positions != other, "animated pose \(kind)")
    }
    actor.config.audio = SoundProfile(click: false, enabled: false)
    actor.start = .zero
    actor.release()
    actor.start = .zero
    actor.release()
    expect(
      stage.interacting && NSApp.windows.filter({ $0.title.contains("对话") }).isEmpty,
      "repeated clicks interact without chat")
    stage.play(0)
    let origin = panel.frame.origin
    actor.start = .zero
    actor.initial = origin
    actor.drag(to: CGPoint(x: -55, y: 60))
    actor.release()
    expect(
      panel.frame.origin != origin && current.location == panel.frame.origin,
      "drag and persist position")
    let dragged = panel.frame.origin
    lock()
    actor.start = .zero
    actor.initial = dragged
    actor.moved = false
    actor.drag(to: CGPoint(x: -45, y: 20))
    expect(panel.frame.origin == dragged, "locked drag")
    actor.start = nil
    lock()
    adjust(0.2, 0.48, 0)
    bind(\.patrol).wrappedValue = true
    let release = actor.position
    actor.last -= 0.1
    actor.tick()
    expect(
      actor.travel.mode == .falling && actor.position.y < release.y
        && actor.position.x == release.x, "drop before returning")
    for _ in 0..<12 where actor.travel.mode == .falling {
      actor.last -= 0.1
      actor.tick()
    }
    let line = panel.screen!.visibleFrame.minY - actor.foot
    expect(
      abs(actor.position.y - line) < 0.1 && actor.travel.mode == .returning, "land on the baseline")
    expect(
      abs(actor.travel.rate - 1.35) < 0.001 && actor.position.x < release.x
        && actor.position.x > release.x - 20, "walk back without teleporting")
    for _ in 0..<400 where actor.travel.mode != .idle {
      actor.last -= 0.1
      actor.tick()
    }
    let screen = panel.screen!.visibleFrame
    let edge = screen.minX + (screen.width - current.size) * 0.48
    expect(
      actor.position.x <= edge && actor.position.x > edge - 26 && actor.travel.mode == .idle,
      "stop inside track")
    adjust(0.2, 0.48, 120)
    actor.last -= 0.1
    actor.tick()
    expect(actor.position.y > line && actor.position.y < line + 120, "rise smoothly from below")
    editTrack()
    adjust(0.15, 0.6, 48)
    expect(
      ruler?.isVisible == true && actor.editing && abs(actor.position.y - line - 48) < 0.01,
      "live desktop ruler height")
    let fixed = actor.position
    actor.tick()
    expect(actor.position == fixed, "pause during track editing")
    endTrack()
    expect(!actor.editing && ruler == nil && escapeMonitor == nil, "dismiss desktop ruler")
    var slot = Companion()
    var skin = Model.example
    skin.character = "Sample A"
    slot.switchModel(skin)
    slot.audio.click = false
    slot.audio.language = "日配"
    slot.audio.voices["日配"] = URL(fileURLWithPath: "/System/Library/Sounds/Pop.aiff")
    skin.name = "Sample A 2"
    slot.switchModel(skin)
    expect(
      slot.audio.language == "日配" && slot.audio.voices["日配"] != nil && !slot.audio.click,
      "preserve audio when changing costumes")
    skin.character = "Sample B"
    slot.switchModel(skin)
    expect(slot.audio.click && slot.audio.voices.isEmpty, "independent operator voices")
    skin.character = "Sample A"
    slot.switchModel(skin)
    expect(slot.audio.language == "日配" && !slot.audio.click, "restore previous operator voice")
    let before = actor.position

    actor.last -= 0.1
    actor.tick()
    expect(abs(actor.position.x - before.x) > 0 && actor.travel.walking, "patrol movement")
    bind(\.passthrough).wrappedValue = true
    actor.tick()
    expect(panel.ignoresMouseEvents, "click-through")
    toggle()
    expect(!panel.isVisible, "hidden panel")
    showAll()
    expect(panel.isVisible, "restore panel")
    setFullscreen(true)
    expect(!panel.isVisible && current.visible, "fullscreen suspension preserves visibility")
    setFullscreen(false)
    expect(panel.isVisible, "restore after fullscreen")
    bind(\.opacity).wrappedValue = 0.65
    bind(\.size).wrappedValue = 280
    expect(abs(panel.alphaValue - 0.65) < 0.01 && panel.frame.width == 280, "scale and opacity")
    bind(\.note).wrappedValue = "备注"
    add(copy: true)
    expect(
      current.id != actor.config.id && current.note == "备注" && current.size == 280
        && actors[current.id]?.position != actor.position, "duplicate with separate ID and position"
    )
    bind(\.note).wrappedValue = "副本"
    saveNow()
    let copyPrefs = try? JSONDecoder().decode(Preferences.self, from: Data(contentsOf: Self.file))
    expect(
      copyPrefs?.activeID == current.id && copyPrefs?.pets.first?.note == "备注",
      "persist active slot and independent notes")
    remove()
    for _ in 0..<12 { add() }
    expect(
      actors.count == 12 && prefs.pets.count == 12
        && actors.values.allSatisfy { $0.panel.isVisible }, "12 independent panels and limit")
    expect(
      Set(actors.values.map { ObjectIdentifier($0.stage.rig.pages.first!) }).count == 1,
      "texture sharing")
    for _ in 0..<12 { remove() }
    expect(
      actors.count == 1 && prefs.pets.count == 1 && actors[current.id] === actor,
      "remove and preserve final actor")
    let dir = Model.example.folder
    do {
      let models = try Model.scan(dir)
      expect(models.count == 1, "discover local companion")
      let fixture = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent(".build/fixture")
      let indexed = try Model.scan(fixture)
      expect(indexed.count == 1 && indexed[0].name == "Test", "indexed catalog")
      let binary = try Rig(indexed[0], gpu)
      expect(binary.step(0.25).count == 6, "raw binary skeleton played without a converter")
      let bytes = try Data(contentsOf: indexed[0].skeleton)
      for n in [0, 1, 8, bytes.count / 2, bytes.count - 1] {
        if (try? Binary38(bytes.prefix(n)).read()) != nil {
          expect(false, "partial binary accepted")
        }
      }
      expect(true, "truncated skeleton rejected without crashing")
      let temp = fixture.appendingPathComponent("broken.arkmotion")
      try Data("ARKM0001".utf8).write(to: temp)
      expect((try? Motion(temp)) == nil, "truncated motion rejected")
      let raw = fixture.appendingPathComponent("raw")
      try FileManager.default.createDirectory(at: raw, withIntermediateDirectories: true)
      for ext in ["json", "atlas", "png"] {
        let name = "Mochi." + ext
        try Data(contentsOf: dir.appendingPathComponent(name)).write(
          to: raw.appendingPathComponent(name))
      }
      let standalone = try Model.scan(raw)[0]
      let converted = try Rig(standalone, gpu)
      expect(
        converted.step(0.3).count == rig.step(0.3).count,
        "raw JSON skeleton played without a converter")
      deploy(models[0])
      expect(
        current.imported != nil && actors[current.id] !== actor, "reload from external catalog")
      var bad = models[0]
      bad.atlas = dir.appendingPathComponent("missing.atlas")
      bad.skeleton = dir.appendingPathComponent("missing.json")
      deploy(bad)
      expect(current.imported == models[0] && !message.isEmpty, "failed deployment rollback")
      message = ""
      deploy(.example)
      saveNow()
      let saved = try JSONDecoder().decode(Preferences.self, from: Data(contentsOf: Self.file))
      expect(
        saved.pets.first?.size == 280 && saved.pets.first?.patrol == true, "read saved settings")
    } catch { expect(false, error.localizedDescription) }
    print("PASS \(checks) desktop checks")
    if ProcessInfo.processInfo.environment["ARK_TEST_NETWORK"] == "1" {
      Task { @MainActor in
        do { try await checkAudio() } catch {
          fputs("Audio: " + error.localizedDescription + "\n", stderr)
          exit(12)
        }
        await sync(OnlineLibrary.upstream)
        let roster = groups.filter { $0.matches("干员", query: "") }
        let outfits = roster.flatMap { $0.skins }
        guard roster.count > 400, outfits.count > 900, outfits.allSatisfy({ $0.remote != nil }),
          roster.contains(where: { $0.rarity == 6 && $0.skins.count > 1 }),
          outfits.contains(where: { $0.remote?.absoluteString.contains("%23") == true })
        else {
          fputs("Roster: " + message + "\n", stderr)
          exit(7)
        }
        print("PASS upstream metadata: \(roster.count) operators, \(outfits.count) outfits")
        guard
          let outfit = outfits.first(where: {
            $0.folder.lastPathComponent == "4134_cetsyr_epoque#50"
          }),
          voices.tracks(outfit)["中配"] == [
            "voice_cn/char_4134_cetsyr_epoque#50/cn_034.mp3",
            "voice_cn/char_4134_cetsyr/cn_034.mp3",
          ],
          voices.available(outfit, SoundProfile()).count == 4,
          outfits.allSatisfy({ !voices.tracks($0).isEmpty }),
          OnlineLibrary.popular.allSatisfy({ id in
            outfits.contains(where: { $0.folder.lastPathComponent == id })
          })
        else {
          fputs("roster voice mapping failed\n", stderr)
          exit(13)
        }
        print("PASS voice mappings for every indexed outfit and popular IDs")
        await sync(OnlineLibrary.example)
        guard let skin = models.first(where: { $0.remote != nil }) else {
          fputs("Catalog: " + message + "\n", stderr)
          exit(4)
        }
        await download(skin)
        guard current.model.name.contains("晚霞"), actors[current.id] != nil else {
          fputs("Download: " + message + "\n", stderr)
          exit(5)
        }
        let stage = actors[current.id]!.stage
        stage.render(walking: false)
        guard stage.frameData.count > 0 && stage.transform.z != 0 else { exit(6) }
        guard current.model.skeleton.lastPathComponent == "Mochi#1.skel",
          stage.rig.motion.skeleton != nil
        else { exit(8) }
        for kind in 0...3 {
          let length = stage.rig.play(kind)
          let a = stage.rig.step(0).vertices.map { $0.y }
          let b = stage.rig.step(length / 5).vertices.map { $0.y }
          guard length > 0, !a.isEmpty, a != b else { exit(9) }
        }
        saveNow()
        do {
          let saved = try JSONDecoder().decode(Preferences.self, from: Data(contentsOf: Self.file))
          gpu.motions.removeAllObjects()
          gpu.cache.removeAllObjects()
          let reloaded = try Rig(saved.pets[selected].model, gpu)
          guard reloaded.motion.skeleton != nil, reloaded.step(0.3).count > 0 else { exit(10) }
        } catch {
          fputs(error.localizedDescription, stderr)
          exit(11)
        }
        do {
          let first = current.model
          let dir = prefs.library!
          let png = first.folder.appendingPathComponent("Mochi.png")
          let initial = try Data(contentsOf: png)
          let attributes = try first.atlas.resourceValues(forKeys: [.contentModificationDateKey])
          await sync(OnlineLibrary.example)
          guard prefs.library == dir, models.last?.remote == nil else {
            throw PetError("resync lost data")
          }
          try initial.prefix(42).write(to: png, options: .atomic)
          models = [.example] + (try Model.scan(dir, origin: prefs.librarySource))
          guard let repair = models.last, repair.remote != nil else {
            throw PetError("missing PNG not detected")
          }
          let cancelled = Task { @MainActor in await batch([repair]) }
          cancelled.cancel()
          await cancelled.value
          guard try Data(contentsOf: png).count == 42 else {
            throw PetError("cancelled transfer wrote data")
          }
          message = ""
          await batch([repair])
          guard try Data(contentsOf: png) == initial, models.last?.remote == nil,
            try first.atlas.resourceValues(forKeys: [.contentModificationDateKey])
              .contentModificationDate == attributes.contentModificationDate
          else { throw PetError("repair failed " + message) }
          var alias = models.last!
          alias.name = "DuplicateModel"
          alias.atlas = dir.appendingPathComponent("zzz.atlas")
          let cards = OperatorGroup.groups([models.last!, alias])
          guard cards.count == 1, cards[0].matches("全部", query: "DuplicateModel") else {
            throw PetError("deduplication")
          }
          print(
            "PASS resync, cancelled batch, partial PNG repair, original atlas preserved, searchable aliases"
          )
        } catch {
          fputs("Repair: " + error.localizedDescription + "\n", stderr)
          exit(14)
        }
        print("PASS HTTPS raw #1.skel download, deployment, four actions and uncached reload")
        NSApp.terminate(nil)
      }
    } else {
      NSApp.terminate(nil)
    }
  }
}
