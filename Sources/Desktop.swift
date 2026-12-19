import AVFoundation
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
  var direction = -1.0
  var x = 0.0
  var last = CACurrentMediaTime()
  var idle = 0.0
  var player: AVAudioPlayer?
  var click: NSSound?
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
    x = origin.x
    stage.pressed = { [weak self] _ in
      guard let self else { return }
      start = NSEvent.mouseLocation
      initial = panel.frame.origin
      moved = false
    }
    stage.dragged = { [weak self] in self?.drag() }
    stage.released = { [weak self] in self?.release() }
    stage.context = { [weak self] event in self?.menu?(event) }
  }
  deinit { panel.orderOut(nil) }
  func drag(to p: CGPoint = NSEvent.mouseLocation) {
    guard let start, !config.locked else { return }
    if hypot(p.x - start.x, p.y - start.y) > 3 { moved = true }
    guard moved else { return }
    panel.setFrameOrigin(CGPoint(x: initial.x + p.x - start.x, y: initial.y + p.y - start.y))
    x = panel.frame.minX
  }
  func release() {
    guard start != nil else { return }
    start = nil
    idle = 0
    if moved {
      constrain()
      save?(panel.frame.origin)
    } else {
      interact()
    }
  }
  func interact() {
    stage.play(2, once: true)
    click?.stop()
    if config.sound {
      click = NSSound(contentsOfFile: "/System/Library/Sounds/Pop.aiff", byReference: true)
      click?.volume = Float(config.volume)
      click?.play()
    }
    player?.stop()
    if let file = config.voice {
      player = try? AVAudioPlayer(contentsOf: file)
      player?.volume = Float(config.voiceVolume)
      player?.play()
    }
  }
  func constrain() {
    let screen = (panel.screen ?? NSScreen.main)!.visibleFrame
    let frame = panel.frame
    x = max(screen.minX, min(screen.maxX - frame.width, frame.minX))
    panel.setFrameOrigin(
      CGPoint(x: x, y: max(screen.minY, min(screen.maxY - frame.height, frame.minY))))
  }
  func apply(_ pet: Companion, allSpaces: Bool) {
    let resize = panel.frame.width != pet.size
    config = pet
    if resize {
      let old = panel.frame
      panel.setFrame(
        NSRect(x: old.midX - pet.size / 2, y: old.minY, width: pet.size, height: pet.size),
        display: true)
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
      player?.stop()
    }
  }
  func tick() {
    let now = CACurrentMediaTime()
    let dt = min(now - last, 0.1)
    last = now
    guard panel.isVisible else { return }
    let walk = config.patrol && !config.locked && start == nil && !stage.interacting
    if walk, let screen = panel.screen?.visibleFrame {
      let travel = max(0, screen.width - panel.frame.width)
      let lo = screen.minX + travel * config.lower
      let hi = screen.minX + travel * config.upper
      x += direction * dt * config.speed
      if x <= lo {
        x = lo
        direction = 1
      }
      if x >= hi {
        x = hi
        direction = -1
      }
      stage.mirror = direction > 0
      panel.setFrameOrigin(NSPoint(x: x, y: panel.frame.minY))
    }
    if start == nil {
      let pass = config.passthrough || !stage.containsArt(panel.mouseLocationOutsideOfEventStream)
      if panel.ignoresMouseEvents != pass { panel.ignoresMouseEvents = pass }
    }
    guard panel.occlusionState.contains(.visible) else { return }
    idle = walk || stage.interacting || start != nil ? 0 : idle + dt
    if idle >= config.rest {
      stage.play(3, once: true)
      idle = 0
    }
    stage.render(walking: walk)
  }
}

final class Desktop: NSObject, ObservableObject, NSApplicationDelegate {
  static let file = FileManager.default.urls(
    for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent(Bundle.main.bundleIdentifier!).appendingPathComponent("desktop.json")
  @Published var prefs = Preferences()
  @Published var selected = 0
  @Published var page = 0
  @Published var models = [Model.example] {
    didSet { groups = OperatorGroup.groups(models) }
  }
  @Published var groups = OperatorGroup.groups([Model.example])
  @Published var busy = false
  @Published var message = ""
  @Published var motion = 0
  var current: Companion { prefs.pets[selected] }
  var actors: [UUID: Actor] = [:]
  var settings: NSWindow!
  var item: NSStatusItem!
  var fullscreen = false
  func setFullscreen(_ value: Bool) {
    guard fullscreen != value else { return }
    fullscreen = value
    for p in prefs.pets {
      if value {
        actors[p.id]?.panel.orderOut(nil)
      } else {
        actors[p.id]?.apply(p, allSpaces: prefs.onAllSpaces)
      }
    }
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
    }
    if let root = prefs.library { loadLibrary(root) }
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
    settings.contentView = NSHostingView(rootView: SettingsView(store: self))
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
    schedule()
    if prefs.openSettings || !message.isEmpty || !item.isVisible { openSettings() }
    #if TESTING
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.testDesktop() }
    #endif
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    openSettings()
    return true
  }
  func applicationWillTerminate(_ notification: Notification) { saveNow() }
  func applicationDidChangeScreenParameters(_ notification: Notification) {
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
      selected = j
      NSMenu.popUpContextMenu(makeMenu(), with: event, for: actor.stage)
    }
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
    for i in snapshot.pets.indices {
      snapshot.pets[i].location = actors[snapshot.pets[i].id]?.panel.frame.origin
    }
    do {
      try FileManager.default.createDirectory(
        at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(snapshot).write(to: Self.file, options: .atomic)
    } catch { message = error.localizedDescription }
  }
  func update() {
    if !fullscreen { for p in prefs.pets { actors[p.id]?.apply(p, allSpaces: prefs.onAllSpaces) } }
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
    prefs.pets[selected].location = actors[current.id]?.panel.frame.origin
    prefs.pets[selected].imported = model == .example ? nil : model
    do {
      try install(selected)
      motion = 0
      save()
    } catch {
      prefs.pets[selected] = previous
      message = error.localizedDescription
    }
  }
  func add() {
    guard prefs.pets.count < 12 else { return }
    prefs.pets.append(Companion())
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
  func loadLibrary(_ url: URL) {
    do {
      models = [.example] + (try Model.scan(url))
      prefs.library = url
    } catch { message = error.localizedDescription }
  }
  func choose(_ voice: Bool) {
    let dialog = NSOpenPanel()
    dialog.canChooseDirectories = !voice
    dialog.canChooseFiles = voice
    dialog.allowedContentTypes = voice ? [.audio] : [.folder]
    dialog.prompt = voice ? "选择音频" : "载入素材"
    dialog.message = voice ? "选择本地互动语音" : "仅导入你信任且有权使用的 Spine 3.8 素材"
    dialog.beginSheetModal(for: settings) { [weak self] result in
      guard let self, result == .OK, let url = dialog.url else { return }
      if voice {
        prefs.pets[selected].voice = url
        update()
      } else {
        loadLibrary(url)
        save()
      }
    }
  }
  @objc func openSettings() {
    NSApp.activate(ignoringOtherApps: true)
    if settings.isMiniaturized { settings.deminiaturize(nil) }
    settings.makeKeyAndOrderFront(nil)
  }
  @objc func tray() {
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
    add("退出 ArkMates", #selector(quit))
    return menu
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
