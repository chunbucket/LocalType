import AppKit

// Three broad, overlapping changes of curvature. Each settles toward a new
// resting shape independently. The voice adds a slower push on either shoulder.
struct LensShape {
  struct Spring {
    var value = 0.0, velocity = 0.0
    mutating func follow(_ target: Double, dt: Double) {
      for _ in 0..<4 {
        velocity += (64 * (target - value) - 13 * velocity) * dt / 4
        value += velocity * dt / 4
      }
    }
  }
  private var left = Spring(), right = Spring(), bend = Spring()
  private var goals = [0.0, 0.0, 0.0], remaining = [0.0, 0.0, 0.0]

  mutating func step(levels: [Double], dt: Double) {
    for i in goals.indices {
      remaining[i] -= dt
      if remaining[i] <= 0 {
        goals[i] = .random(in: -0.85...0.85)
        remaining[i] = .random(in: 0.55...1.45)
      }
    }
    left.follow(goals[0] + min(1, max(levels[0], levels[1])), dt: dt)
    right.follow(goals[1] + min(1, max(levels[3], levels[4])), dt: dt)
    bend.follow(goals[2] + 0.6 * (levels[2] - levels[0]), dt: dt)
  }

  func section(at x: Double) -> (radius: Double, offset: Double) {
    let u = x / 21
    let imbalance = (right.value - left.value) * 0.5
    let fullness = (left.value + right.value) * 0.5
    let radius = 19 + 1.35 * imbalance * u + fullness * (1.55 * u * u - 0.65)
    return (radius, bend.value * (u * u - 0.36) + 0.32 * imbalance * u)
  }
}

// Feed overlapping circles into the native distance field so highlights and
// refraction follow the contour. Both the outer lens and Siri use this shape.
@MainActor
final class SoftLens {
  private struct Surface {
    let original: CALayer
    let circles: [CALayer]
  }
  private var surfaces: [Surface] = []
  private var shape = LensShape()
  var active: Bool { !surfaces.isEmpty }

  private func attach(in layer: CALayer) {
    if String(describing: type(of: layer)) == "CASDFElementLayer",
       let parent = layer.superlayer, !layer.isHidden,
       layer.bounds.size == Indicator.size, layer.cornerRadius == 19,
       layer.value(forKey: "mode") as? String == "bounds" {
      let circles = (0...42).map { _ in
        let circle = type(of: layer).init()
        parent.addSublayer(circle)
        return circle
      }
      layer.isHidden = true
      surfaces.append(Surface(original: layer, circles: circles))
      return
    }
    for child in layer.sublayers ?? [] { attach(in: child) }
  }

  func update(in root: CALayer, levels: [Double], dt: Double) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    if !active { attach(in: root) }
    shape.step(levels: levels, dt: dt)
    for surface in surfaces {
      let frame = surface.original.frame
      for (i, circle) in surface.circles.enumerated() {
        let x = Double(i - 21)
        let (radius, offset) = shape.section(at: x)
        circle.position = CGPoint(x: frame.midX + x, y: frame.midY + offset)
        circle.bounds = CGRect(x: 0, y: 0, width: radius * 2, height: radius * 2)
        circle.cornerRadius = radius
      }
    }
  }

  func reset() {
    guard active else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for surface in surfaces {
      surface.original.isHidden = false
      for circle in surface.circles { circle.removeFromSuperlayer() }
    }
    surfaces.removeAll()
    shape = LensShape()
    CATransaction.commit()
  }
}
