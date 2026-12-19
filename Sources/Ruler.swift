import SwiftUI

private final class RulerPanel: NSPanel {
  override var canBecomeKey: Bool { true }
}

extension Desktop {
  func editTrack() {
    guard ruler == nil, let actor = actors[current.id], let screen = actor.panel.screen,
      !current.locked, current.visible
    else { return }
    let area = screen.visibleFrame
    let panel = RulerPanel(
      contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.isReleasedWhenClosed = false
    panel.level = .floating
    panel.hasShadow = false
    panel.hidesOnDeactivate = false
    panel.isMovable = false
    ruler = panel
    editingArea = area
    actor.travel.stop()
    actor.editing = true
    panel.contentView = NSHostingView(rootView: PatrolRuler(store: self, desktop: true))
    alignTrack()
    settings.orderOut(nil)
    panel.makeKeyAndOrderFront(nil)
    escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      if event.keyCode == 53 {
        self?.endTrack()
        return nil
      }
      return event
    }
  }

  func alignTrack() {
    guard let ruler, let actor = actors[current.id], actor.editing else { return }
    let area = editingArea
    let y = area.minY + min(max(0, area.height - current.size), max(0, current.height ?? 0))
    ruler.setFrame(CGRect(x: area.minX, y: y - 6, width: area.width, height: 104), display: true)
    actor.align(y: y - actor.foot)
  }

  func endTrack() {
    guard let ruler else { return }
    if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
    escapeMonitor = nil
    ruler.orderOut(nil)
    ruler.contentView = nil
    self.ruler = nil
    for actor in actors.values where actor.editing {
      actor.editing = false
      actor.needsSave = true
    }
    save()
    openSettings()
  }

  func adjust(_ lower: Double, _ upper: Double, _ height: Double) {
    let high = min(1, max(0.05, upper))
    prefs.pets[selected].upper = high
    prefs.pets[selected].lower = min(high - 0.05, max(0, lower))
    prefs.pets[selected].height = max(0, height.rounded())
    update()
    alignTrack()
  }
}

struct PatrolRuler: View {
  @ObservedObject var store: Desktop
  let desktop: Bool
  @State private var drag: (point: CGPoint, pet: Companion)?
  private let cyan = Color(red: 0, green: 0.60, blue: 0.86)
  private let dark = Color(red: 0.11, green: 0.13, blue: 0.16)
  private var pet: Companion { store.current }
  private func gesture(_ part: Int, _ span: Double) -> some Gesture {
    DragGesture(minimumDistance: 0, coordinateSpace: .global).onChanged { value in
      if drag == nil {
        if part < 3 { handle = part }
        drag = (store.ruler?.frame.origin ?? .zero, pet)
      }
      guard let saved = drag else { return }
      let p = saved.pet
      let dx = (value.translation.width / span * 100).rounded() / 100
      var height = p.height ?? 0
      var left = p.lower
      var right = p.upper
      switch part {
      case 0: left = min(p.upper - 0.05, p.lower + dx)
      case 1: right = max(p.lower + 0.05, p.upper + dx)
      case 2:
        let delta = max(-p.lower, min(1 - p.upper, dx))
        left += delta
        right += delta
      default:
        height = min(
          store.editingArea.height - p.size,
          height - value.translation.height + ((store.ruler?.frame.minY ?? 0) - saved.point.y))
      }
      store.adjust(left, right, height)
    }.onEnded { _ in drag = nil }
  }
  @FocusState private var handle: Int?
  private func nudge(_ direction: MoveCommandDirection) {
    guard let part = handle, direction == .left || direction == .right else { return }
    let d =
      (direction == .left ? -1.0 : 1.0) * (NSEvent.modifierFlags.contains(.shift) ? 0.05 : 0.01)
    let pan = min(1 - pet.upper, max(-pet.lower, d))
    let a = part == 2 ? pet.lower + pan : part == 0 ? pet.lower + d : pet.lower
    let b =
      part == 2 ? pet.upper + pan : part == 1 ? max(pet.lower + 0.05, pet.upper + d) : pet.upper
    store.adjust(a, b, pet.height ?? 0)
  }
  private func percent(_ value: Double) -> String { "\(Int((value*100).rounded()))%" }
  var body: some View {
    GeometryReader { geo in
      let pad = desktop ? pet.size / 2 : 34
      let span = max(1, geo.size.width - 2 * pad)
      let left = pad + pet.lower * span
      let right = pad + pet.upper * span
      let y = geo.size.height - 6
      ZStack(alignment: .topLeading) {
        if !desktop {
          Rectangle().fill(dark.opacity(0.2)).frame(height: 2).position(x: geo.size.width / 2, y: y)
        }
        Rectangle().fill(cyan).frame(width: right - left, height: 3).frame(height: 12)
          .contentShape(Rectangle()).focusable().focused($handle, equals: 2).position(
            x: (left + right) / 2, y: y
          ).gesture(gesture(2, span))
        ForEach(0..<2, id: \.self) { i in
          let x = i == 0 ? left : right
          let offset: Double = right - left < 66 ? (i == 0 ? -21 : 21) : 0
          ZStack {
            Rectangle().fill(cyan).frame(width: 2, height: 27).offset(y: 9)
            Rectangle().fill(cyan).frame(width: 10, height: 10).border(.white).offset(y: 22)
            Text(i == 0 ? "◂ " + percent(pet.lower) : percent(pet.upper) + " ▸")
              .foregroundStyle(.white).padding(.horizontal, 5).fixedSize().frame(height: 22)
              .background(dark)
              .cornerRadius(3).offset(x: offset, y: -12)
          }.frame(width: 60, height: 54).contentShape(Rectangle()).focusable().focused(
            $handle, equals: i
          ).position(x: x, y: y - 22)
            .gesture(gesture(i, span))
        }
        if desktop {
          HStack(spacing: 15) {
            Text(percent(pet.lower) + " – " + percent(pet.upper))
            Text("↕ 高度 +\(Int(pet.height ?? 0)) pt").foregroundStyle(cyan)
              .padding(6).contentShape(Rectangle()).gesture(gesture(3, span))
            Button("完成") { store.endTrack() }.buttonStyle(.plain).foregroundStyle(.white)
              .padding(.horizontal, 10).padding(.vertical, 5).background(dark).cornerRadius(3)
          }.padding(6).foregroundStyle(dark).background(.white).cornerRadius(4)
            .shadow(color: .black.opacity(0.2), radius: 3)
            .position(x: geo.size.width / 2, y: 23)
        }
      }.font(.system(size: 12, weight: .bold, design: .monospaced))
    }.frame(height: desktop ? 104 : 60).onMoveCommand(perform: nudge)
  }
}
