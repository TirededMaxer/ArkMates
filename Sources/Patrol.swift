import AppKit

struct Patrol {
  enum Mode { case idle, falling, returning, walking }
  private(set) var mode = Mode.idle
  private(set) var facing = -1.0
  private(set) var rate = 1.0
  private var velocity = 0.0
  private var pause = 0.0
  private var target: Double?
  var walking: Bool { mode == .walking || mode == .returning }

  mutating func stop() {
    mode = .idle
    pause = 0
    velocity = 0
    target = nil
  }

  // Positions are kept in fractional screen points. Only the panel is pixel-aligned.
  mutating func advance(
    _ point: CGPoint, dt: Double, pet: Companion, screen: CGRect,
    foot: Double
  ) -> CGPoint {
    let line = screen.minY + min(max(0, screen.height - pet.size), max(0, pet.height ?? 0)) - foot
    if pet.snap != false && abs(point.y - line) > 0.01 {
      mode = .falling
      target = nil
      if point.y > line {
        velocity = min(1450, velocity + 1900 * dt)
        return CGPoint(x: point.x, y: max(line, point.y - velocity * dt))
      }
      let rise = max(120 * dt, (line - point.y) * (1 - exp(-14 * dt)))
      return CGPoint(x: point.x, y: min(line, point.y + rise))
    }
    velocity = 0
    guard pet.patrol else {
      stop()
      return point
    }
    let span = max(0, screen.width - pet.size)
    let left = screen.minX + span * pet.lower
    let right = screen.minX + span * pet.upper
    guard right - left >= 1 else {
      stop()
      return point
    }
    let outside = point.x < left || point.x > right
    let stride = 63 * pet.size / 230
    if outside && mode != .returning {
      let inset = min(24, (right - left) / 2)
      target = point.x < left ? left + inset : right - inset
      mode = .returning
    } else if mode == .falling {
      mode = .idle
      pause = 1.4
    }
    if mode != .returning {
      if pause > 0 {
        pause -= dt
        return point
      }
      if target == nil {
        let middle = (left + right) / 2
        let start = point.x < middle ? 0.65 : 0.05
        target = left + (right - left) * Double.random(in: start...(start + 0.30))
      }
      mode = .walking
    }
    guard let end = target else { return point }
    let speed = mode == .returning ? 1.35 * stride : stride * pet.strideRate
    rate = min(2.5, max(0.4, speed / stride))
    facing = end > point.x ? 1 : -1
    if abs(point.x - end) <= speed * dt {
      pause = mode == .returning ? 3.5 : Double.random(in: 2.5...6)
      mode = .idle
      target = nil
      return CGPoint(x: end, y: point.y)
    }
    return CGPoint(x: point.x + speed * dt * facing, y: point.y)
  }
}
