import AVFoundation
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

final class Actor {
  let panel = NSPanel(
    contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
    defer: false)
  let stage: Stage
  var config: Companion
  var start: CGPoint?
  var initial = CGPoint.zero
  var moved = false
  var travel = Patrol()
  var position = CGPoint.zero
  private var extra = CGSize.zero
  private func movePanel() {
    panel.setFrameOrigin(CGPoint(x: position.x - extra.width, y: position.y - extra.height))
  }
  func fit(_ extent: SIMD2<Float>) -> CGFloat {
    // Grow only the transparent drawing surface, never the logical patrol or drag rectangle.
    let size = config.size
    let limit = 4096 / max(1, panel.backingScaleFactor)
    func padding(_ factor: Float) -> CGFloat {
      min(max(0, (limit - size) / 2), ceil(max(0, CGFloat(factor) - 1) * size / 32) * 16)
    }
    let margin = CGSize(width: padding(extent.x), height: padding(extent.y))
    if margin != extra || panel.frame.width != size + 2 * margin.width {
      extra = margin
      panel.setFrame(
        CGRect(
          x: position.x - extra.width, y: position.y - extra.height,
          width: size + 2 * extra.width, height: size + 2 * extra.height), display: false)
    }
    return size
  }
  func align(y: Double) {
    position.y = y
    movePanel()
  }
  var editing = false
  var foot: Double { stage.rig.footInset * config.size }
  var needsSave = false
  var last = CACurrentMediaTime()
  var idle = 0.0
  let sound = PetAudio()
  var performedSpecial = false
  var save: ((CGPoint) -> Void)?
  var menu: ((NSEvent) -> Void)?
  init(_ pet: Companion, gpu: GPU, index: Int) throws {
    config = pet
    let rig = try Rig(pet.model, gpu)
    stage = Stage(rig, gpu: gpu)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.level = .floating
    panel.isFloatingPanel = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.isMovable = false
    panel.contentView = stage
    panel.title = pet.model.name
    panel.ignoresMouseEvents = true
    let screen = NSScreen.main!.visibleFrame
    let origin =
      pet.location
      ?? CGPoint(
        x: screen.maxX - pet.size - 40 - Double(index % 5) * 145,
        y: screen.minY + 10 + Double(index / 5) * 140)
    panel.setFrame(
      CGRect(origin: origin, size: CGSize(width: pet.size, height: pet.size)), display: false)
    position = origin
    stage.fitDesktop = { [weak self] in self?.fit($0) ?? CGFloat(pet.size) }
    stage.pressed = { [weak self] event in
      guard let self else { return }
      travel.stop()
      start = panel.convertPoint(toScreen: event.locationInWindow)
      initial = position
      moved = false
    }
    stage.dragged = { [weak self] event in
      guard let self else { return }
      drag(to: panel.convertPoint(toScreen: event.locationInWindow))
    }
    stage.released = { [weak self] in self?.release() }
    stage.context = { [weak self] event in self?.menu?(event) }
  }
  deinit { panel.orderOut(nil) }
  func drag(to p: CGPoint = NSEvent.mouseLocation) {
    guard let start, !config.locked else { return }
    if hypot(p.x - start.x, p.y - start.y) > 3 { moved = true }
    guard moved else { return }
    position = CGPoint(x: initial.x + p.x - start.x, y: initial.y + p.y - start.y)
    movePanel()
    travel.stop()
  }
  func release() {
    guard start != nil else { return }
    start = nil
    idle = 0
    if moved {
      constrain()
      performedSpecial = false
      needsSave = true
      save?(position)
    } else {
      interact()
    }
  }
  func interact() {
    idle = 0
    performedSpecial = false
    stage.play(2, once: true)
    sound.play(config)
  }
  func constrain() {
    let screen = (panel.screen ?? NSScreen.main)!.visibleFrame
    let frame = CGRect(origin: position, size: CGSize(width: config.size, height: config.size))
    let x = max(screen.minX, min(screen.maxX - frame.width, frame.minX))
    position = CGPoint(
      x: x, y: max(screen.minY - foot, min(screen.maxY - frame.height, frame.minY)))
    movePanel()
    travel.stop()
  }
  func apply(_ pet: Companion, allSpaces: Bool) {
    let previousSize = config.size
    if config.lower != pet.lower || config.upper != pet.upper || config.locked != pet.locked
      || config.snap != pet.snap || config.patrol != pet.patrol || config.height != pet.height
    {
      travel.stop()
    }
    if config.rest != pet.rest || !config.visible && pet.visible {
      idle = 0
      performedSpecial = false
    }
    config = pet
    if previousSize != pet.size {
      position.x += (previousSize - pet.size) / 2
      _ = fit(SIMD2(repeating: 1))
      constrain()
    }
    panel.alphaValue = pet.opacity
    panel.collectionBehavior =
      allSpaces
      ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary] : [.ignoresCycle]
    if pet.visible {
      if !panel.isVisible {
        constrain()
        panel.orderFrontRegardless()
      }
    } else {
      panel.orderOut(nil)
      sound.stop()
    }
  }
  func tick() {
    let now = CACurrentMediaTime()
    let dt = min(now - last, 0.1)
    last = now
    guard panel.isVisible else { return }
    let active = !editing && !config.locked && start == nil && !stage.interacting
    if active, let display = panel.screen {
      let screen =
        NSApp.currentSystemPresentationOptions.contains(.fullScreen)
        ? display.frame : display.visibleFrame
      let next = travel.advance(position, dt: dt, pet: config, screen: screen, foot: foot)
      if next != position {
        position = next
        movePanel()
      }
      if needsSave && travel.mode == .idle {
        needsSave = false
        save?(position)
      }
    }
    let walk = active && travel.walking
    if walk {
      stage.mirror = travel.facing < 0
    } else if !config.patrol || config.locked {
      stage.mirror = config.flipped ?? false
    }
    if start == nil {
      let pass = config.passthrough || !stage.containsArt(panel.mouseLocationOutsideOfEventStream)
      if panel.ignoresMouseEvents != pass { panel.ignoresMouseEvents = pass }
    }
    guard panel.occlusionState.contains(.visible) else { return }
    idle = stage.interacting || start != nil || editing ? 0 : idle + dt
    if !performedSpecial && idle >= config.rest && travel.mode == .idle {
      performedSpecial = true
      stage.play(3, once: true)
      idle = 0
    }
    stage.render(walking: walk, rate: travel.rate)
  }
}

final class Desktop: NSObject, ObservableObject, NSApplicationDelegate {
  static let file = FileManager.default.urls(
    for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent(Bundle.main.bundleIdentifier!).appendingPathComponent("desktop.json")
  @Published var prefs = Preferences()
  @Published var selected = 0 {
    didSet {
      if selected != oldValue {
        voiceStatus = ""
        motion = 0
        save()
      }
    }
  }
  @Published var voices = VoiceCatalog()
  @Published var voiceStatus = ""
  @Published var voiceSync = false
  @Published var page = 0
  @Published var models = [Model.example] {
    didSet { groups = OperatorGroup.groups(models) }
  }
  @Published var groups = OperatorGroup.groups([Model.example])
  var transfer: Task<Void, Never>?
  var transferID = UUID()
  @Published var progress = ""
  @Published var fraction = 0.0
  @Published var busy = false
  @Published var message = ""
  @Published var motion = 0
  var current: Companion { prefs.pets[selected] }
  var actors: [UUID: Actor] = [:]
  var ruler: NSPanel?
  var editingArea = CGRect.zero
  var escapeMonitor: Any?
  var settings: NSWindow!
  var item: NSStatusItem!
  var fullscreen = false
  func setFullscreen(_ value: Bool) {
    guard fullscreen != value else { return }
    fullscreen = value
    for p in prefs.pets {
      if value {
        actors[p.id]?.sound.stop()
        actors[p.id]?.panel.orderOut(nil)
      } else {
        actors[p.id]?.apply(p, allSpaces: prefs.onAllSpaces)
      }
    }
  }
  @Published var loginEnabled = SMAppService.mainApp.status == .enabled
  func login(_ on: Bool) {
    let service = SMAppService.mainApp
    do {
      if on { try service.register() } else { try service.unregister() }
      if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    } catch { message = error.localizedDescription }
    loginEnabled = service.status == .enabled
  }
  func applicationDidBecomeActive(_ notification: Notification) {
    loginEnabled = SMAppService.mainApp.status == .enabled
  }
  var timer: Timer?
  var delayedSave: DispatchWorkItem?
  var gpu: GPU!
  weak var preview: Stage?

  func applicationDidFinishLaunching(_ notification: Notification) {
    guard let renderer = GPU.shared else {
      NSAlert(error: PetError("无法初始化 Metal")).runModal()
      NSApp.terminate(nil)
      return
    }
    gpu = renderer
    if let data = try? Data(contentsOf: Self.file),
      let saved = try? JSONDecoder().decode(Preferences.self, from: data),
      (1...12).contains(saved.pets.count)
    {
      prefs = saved
      selected = saved.pets.firstIndex(where: { $0.id == saved.activeID }) ?? 0
    }
    if prefs.defaultAudio == nil {
      if FileManager.default.fileExists(atPath: Self.file.path) {
        for i in prefs.pets.indices where !prefs.pets[i].customized {
          let legacy = prefs.pets[i].audio
          prefs.pets[i].audio = legacy
        }
      }
      prefs.defaultAudio = SoundProfile(volume: 0.65, voiceVolume: 0.65)
    }
    if let root = prefs.library { scanLibrary(root) }
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(
      systemSymbolName: "diamond.inset.filled", accessibilityDescription: "ArkMates")
    item.button?.target = self
    item.button?.action = #selector(tray)
    item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
    let appMenu = NSMenu()
    let main = NSMenu()
    let entry = main.addItem(withTitle: "ArkMates", action: nil, keyEquivalent: "")
    entry.submenu = appMenu
    appMenu.addItem(
      withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    appMenu.addItem(
      withTitle: "退出 ArkMates", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let edit = NSMenu(title: "编辑")
    main.addItem(withTitle: "编辑", action: nil, keyEquivalent: "").submenu = edit
    for (label, action, key) in [
      ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: label, action: Selector(action), keyEquivalent: key)
    }
    NSApp.mainMenu = main
    settings = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1040, height: 748),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    settings.title = "ArkMates — PRTS 终端"
    settings.isReleasedWhenClosed = false
    settings.minSize = NSSize(width: 900, height: 660)
    settings.center()
    for i in prefs.pets.indices {
      do { try install(i) } catch {
        message = error.localizedDescription
        prefs.pets[i].imported = nil
        do { try install(i) } catch {
          NSAlert(error: error).runModal()
          NSApp.terminate(nil)
          return
        }
      }
    }
    settings.contentView = NSHostingView(rootView: SettingsView(store: self))
    schedule()
    if !item.isVisible { NSApp.setActivationPolicy(.regular) }
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(resetAudio), name: NSWorkspace.didWakeNotification, object: nil)
    Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
      guard let self else { return }
      if prefs.pets.contains(where: { self.actors[$0.id]?.position != $0.location }) { saveNow() }
    }
    if prefs.openSettings || !message.isEmpty || !item.isVisible { openSettings() }
    #if TESTING
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.testDesktop() }
    #endif
  }
  @objc func resetAudio() { actors.values.forEach { $0.sound.reset() } }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    openSettings()
    return true
  }
  func applicationWillTerminate(_ notification: Notification) { saveNow() }
  func applicationDidChangeScreenParameters(_ notification: Notification) {
    endTrack()
    actors.values.forEach { $0.constrain() }
  }
  func install(_ i: Int) throws {
    let p = prefs.pets[i]
    let actor = try Actor(p, gpu: gpu, index: i)
    actor.save = { [weak self] pt in
      guard let self, let j = prefs.pets.firstIndex(where: { $0.id == p.id }) else { return }
      prefs.pets[j].location = pt
      save()
    }
    actor.menu = { [weak self, weak actor] event in
      guard let self, let actor, let j = prefs.pets.firstIndex(where: { $0.id == p.id }) else {
        return
      }
      endTrack()
      selected = j
      NSMenu.popUpContextMenu(makeMenu(), with: event, for: actor.stage)
    }
    actor.sound.defaults = prefs.defaultAudio
    actor.sound.catalog = voices
    actor.sound.report = { [weak self] text in
      if let self, self.current.id == p.id { self.voiceStatus = text }
    }
    voiceStatus = ""
    actors[p.id] = actor
    if !fullscreen { actor.apply(p, allSpaces: prefs.onAllSpaces) }
  }
  func schedule() {
    timer?.invalidate()
    timer = Timer(timeInterval: 1 / Double(max(1, min(60, prefs.fps))), repeats: true) {
      [weak self] _ in
      guard let self else { return }
      setFullscreen(
        prefs.hideFullscreen == true && NSApp.currentSystemPresentationOptions.contains(.fullScreen)
      )
      if !fullscreen { for actor in actors.values { actor.tick() } }
      if settings.isVisible && settings.occlusionState.contains(.visible) {
        preview?.render(walking: motion == 1)
      }
    }
    RunLoop.main.add(timer!, forMode: .common)
  }
  func save() {
    delayedSave?.cancel()
    let job = DispatchWorkItem { [weak self] in self?.saveNow() }
    delayedSave = job
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: job)
  }
  func saveNow() {
    var snapshot = prefs
    snapshot.activeID = current.id
    for i in snapshot.pets.indices {
      snapshot.pets[i].location = actors[snapshot.pets[i].id]?.position
      if prefs.pets[i].location != snapshot.pets[i].location {
        prefs.pets[i].location = snapshot.pets[i].location
      }
    }
    do {
      try FileManager.default.createDirectory(
        at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(snapshot).write(to: Self.file, options: .atomic)
    } catch { message = error.localizedDescription }
  }
  func update() {
    for p in prefs.pets {
      actors[p.id]?.sound.defaults = prefs.defaultAudio
      actors[p.id]?.sound.catalog = voices
      if !fullscreen { actors[p.id]?.apply(p, allSpaces: prefs.onAllSpaces) }
    }
    save()
  }
  func bind<T>(_ path: WritableKeyPath<Companion, T>) -> Binding<T> {
    Binding(
      get: { self.current[keyPath: path] },
      set: {
        self.prefs.pets[self.selected][keyPath: path] = $0
        self.update()
      })
  }
  func deploy(_ model: Model) {
    let previous = current
    prefs.pets[selected].location = actors[current.id]?.position
    prefs.pets[selected].switchModel(model == .example ? nil : model)
    do {
      try install(selected)
      motion = 0
      save()
    } catch {
      prefs.pets[selected] = previous
      message = error.localizedDescription
    }
  }
  func add(copy: Bool = false) {
    guard prefs.pets.count < 12 else { return }
    var pet = copy ? current : Companion(multiplier: 1)
    pet.id = UUID()
    pet.location = nil
    if copy {
      pet.visible = true
      if let pos = actors[current.id]?.position {
        pet.location = CGPoint(
          x: pos.x
            + ((pos.x > (actors[current.id]?.panel.screen?.visibleFrame.midX ?? 0))
              ? -pet.size : pet.size) * 0.7,
          y: pos.y)
      }
    }
    prefs.pets.append(pet)
    do {
      try install(prefs.pets.count - 1)
      selected = prefs.pets.count - 1
      save()
    } catch {
      prefs.pets.removeLast()
      message = error.localizedDescription
    }
  }
  func remove() {
    guard prefs.pets.count > 1 else { return }
    let i = selected
    actors.removeValue(forKey: current.id)
    selected = max(0, i - 1)
    prefs.pets.remove(at: i)
    save()
  }
  func scanLibrary(_ url: URL) {
    guard !busy else { return }
    busy = true
    progress = "正在校验本地素材…"
    let source = url == prefs.library ? prefs.librarySource : nil
    Task { @MainActor in
      defer {
        busy = false
        progress = ""
      }
      do {
        let list = try await Task.detached { try Model.scan(url, origin: source) }.value
        models = [.example] + list
        prefs.librarySource =
          source
          ?? (url.path.hasPrefix(OnlineLibrary.catalogs.path + "/")
            ? try? String(contentsOf: url.appendingPathComponent("source.txt"), encoding: .utf8)
            : nil)
        prefs.library = url
        save()
      } catch {
        message = error.localizedDescription
        if !settings.isVisible { openSettings() }
      }
    }
  }
  func choose(_ voice: Bool, language: String? = nil) {
    let dialog = NSOpenPanel()
    dialog.canChooseDirectories = !voice
    dialog.canChooseFiles = voice
    dialog.allowedContentTypes = voice ? [.audio] : [.folder]
    dialog.prompt = voice ? "选择音频" : "载入素材"
    dialog.message = voice ? "选择本地互动语音" : "仅导入你信任且有权使用的 Spine 3.8 素材"
    dialog.beginSheetModal(for: settings) { [weak self] result in
      guard let self, result == .OK, let url = dialog.url else { return }
      if voice {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), VoiceCache.valid(data)
        else {
          message = "无法播放这段音频，请选择兼容的音频文件。"
          return
        }
        var profile = current.effective(prefs.defaultAudio)
        profile.language = language ?? profile.language
        profile.voices[profile.language] = url
        profile.enabled = true
        prefs.pets[selected].audio = profile
        update()
      } else {
        scanLibrary(url)
      }
    }
  }
  @objc func openSettings() {
    if ruler != nil {
      endTrack()
      return
    }
    NSApp.activate(ignoringOtherApps: true)
    if settings.isMiniaturized { settings.deminiaturize(nil) }
    settings.makeKeyAndOrderFront(nil)
  }
  @objc func tray() {
    if ruler != nil {
      endTrack()
      return
    }
    if NSApp.currentEvent?.type == .rightMouseUp {
      item.menu = makeMenu()
      item.button?.performClick(nil)
      item.menu = nil
    } else {
      openSettings()
    }
  }
  func makeMenu() -> NSMenu {
    let menu = NSMenu()
    func add(_ title: String, _ action: Selector) {
      menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }
    add("打开设置…", #selector(openSettings))
    add(current.locked ? "解锁位置" : "锁定位置", #selector(lock))
    add(current.visible ? "隐藏当前桌宠" : "显示当前桌宠", #selector(toggle))
    add("显示全部桌宠", #selector(showAll))
    menu.addItem(.separator())
    if prefs.pets.count < 12 {
      add("新增桌宠", #selector(createPet))
      add("复制当前桌宠", #selector(duplicatePet))
    }
    if prefs.pets.count > 1 { add("移除当前桌宠…", #selector(confirmRemoval)) }
    for (index, pet) in prefs.pets.enumerated() {
      let entry = menu.addItem(
        withTitle: "\(index+1) · " + pet.title + (pet.visible ? "" : "（隐藏）"),
        action: #selector(editPet(_:)), keyEquivalent: "")
      entry.target = self
      entry.tag = index
      entry.state = index == selected ? .on : .off
    }
    menu.addItem(.separator())
    add("重新启动", #selector(restart))
    menu.addItem(.separator())
    add("退出 ArkMates", #selector(quit))
    return menu
  }
  @objc func createPet() {
    add()
    openSettings()
  }
  @objc func duplicatePet() {
    add(copy: true)
    openSettings()
  }
  @objc func editPet(_ item: NSMenuItem) {
    guard prefs.pets.indices.contains(item.tag) else { return }
    selected = item.tag
    openSettings()
  }
  @objc func confirmRemoval() {
    let alert = NSAlert()
    alert.messageText = "移除「" + current.title + "」及其槽位设置？"
    alert.informativeText = "素材文件将保留。"
    alert.addButton(withTitle: "移除")
    alert.addButton(withTitle: "取消")
    if alert.runModal() == .alertFirstButtonReturn { remove() }
  }
  @objc func restart() {
    saveNow()
    let config = NSWorkspace.OpenConfiguration()
    config.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) {
      [weak self] app, error in
      DispatchQueue.main.async {
        if let app, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
          NSApp.terminate(nil)
        } else {
          self?.message = error?.localizedDescription ?? "重启失败"
        }
      }
    }
  }
  @objc func lock() {
    prefs.pets[selected].locked.toggle()
    update()
  }
  @objc func toggle() {
    prefs.pets[selected].visible.toggle()
    update()
  }
  @objc func showAll() {
    for i in prefs.pets.indices { prefs.pets[i].visible = true }
    update()
  }
  @objc func quit() { NSApp.terminate(nil) }
}
