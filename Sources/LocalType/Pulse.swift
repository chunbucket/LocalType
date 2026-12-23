import AppKit
import QuartzCore
import struct SwiftUI.Spring

/// Smooth the measured level in continuous time, independently of tap buffer size.
struct MeterEnvelope {
  private var filtered = 0.0
  private(set) var height = 0.0
  mutating func step(to target: Double, elapsed: Double) {
    // Two low-pass stages keep abrupt syllables from popping between rows.
    let dt = min(0.05, max(0, elapsed))
    let tau = target > filtered ? 0.020 : 0.075
    let mix = 1 - exp(-dt / tau)
    filtered += (target - filtered) * mix
    height += (filtered - height) * (1 - exp(-dt / 0.023))
    if abs(height - target) < 0.001 && abs(filtered - target) < 0.001 {
      height = target
      filtered = target
    }
  }
}

// Five independently driven harmonics. The ends stay anchored to the glass.
struct VoiceString {
  static func height(at u: Double, levels: [Double], phase: Double) -> Double {
    let x = 2 * u - 1
    let rest = -0.085 + 0.055 * x * x - 0.050 * cos(4 * x + 0.85)
    let arc = u * Double.pi
    var displacement = 0.0
    for i in levels.indices {
      let n = Double(i)
      let frequency = 1.5 + n * 0.93
      displacement +=
        levels[i] * sin(frequency * arc - phase * (1 + n * 0.22) + n * 1.63) / (1 + n * 0.33)
    }
    let drift = 0.083 * sin(2.6 * arc - phase) + 0.032 * sin(4 * arc + phase * 0.63)
    return rest + sin(arc) * 0.56 * tanh(displacement * 1.10 + drift)
  }

  static func focus(x: Double, phase: Double, power: Double) -> Double {
    let center = (0.10 + 0.18 * power) * sin(phase * 0.48)
    let d = (x - center) / (0.27 + 0.11 * power)
    return exp(-d * d)
  }
}

enum Indicator {
  static let size = NSSize(width: 80, height: 38)
  private static let spring = Spring(duration: 0.37, bounce: 0.35)
  static let openingDuration = 0.72
  static let closingDuration = 0.235

  // Only the left and right edges move, including on an interrupted opening.
  private static func scaleWidth(_ frame: NSRect, by scale: Double) -> NSRect {
    frame.insetBy(dx: frame.width * (1 - scale) / 2, dy: 0)
  }

  static func openingFrame(in target: NSRect, elapsed: Double) -> NSRect {
    guard elapsed < openingDuration else { return target }
    let scale = spring.value(fromValue: 0.0, toValue: 1.0, initialVelocity: 0,
                             time: max(0, elapsed))
    return scaleWidth(target, by: scale)
  }

  static func closingFrame(from start: NSRect, elapsed: Double) -> NSRect {
    let t = min(1, max(0, elapsed / closingDuration))
    // Start moving on release and land at zero without rebounding through the center.
    return scaleWidth(start, by: (1 - t) * (1 - t) * (1 + 1.35 * t))
  }

  static func origin(near point: NSPoint, in screen: NSRect, size: NSSize = Indicator.size) -> NSPoint {
    // Allow the widest caption to overshoot a little during the spring.
    let safe = screen.insetBy(dx: max(8, ceil(size.width * 0.04)), dy: 8)
    let x = min(max(point.x - size.width / 2, safe.minX), safe.maxX - size.width)
    let below = point.y - 24 - size.height
    let y = below >= safe.minY ? below : min(point.y + 20, safe.maxY - size.height)
    return NSPoint(x: x.rounded(), y: y.rounded())
  }
}

final class Pulse: NSView {
  private(set) weak var source: Capture?
  private var link: CADisplayLink?
  private var envelopes = VoiceBands.centers.map { _ in MeterEnvelope() }
  private var targets = VoiceBands.silent
  var openingTick: ((Double) -> Void)?
  private var lastFrame = 0.0
  private var lastSample = 0.0
  private var notice = false
  private var reduced = false
  private var closingAt: Double?
  private var closingTick: ((Double) -> Void)?
  private var completion: (() -> Void)?
  private var elapsed: Double { closingAt.map { max(0, CACurrentMediaTime() - $0) } ?? 0 }
  let lens = SoftLens()
  weak var glass: NSGlassEffectView?
  private var voicePhase = 0.0
  private var voicePower = 0.0
  private var capsule: CapsuleContent? { superview as? CapsuleContent }

  private let listening = ListeningGlass()
  private lazy var wave = listening == nil ? SystemWave() : nil
  var hasListeningGlass: Bool { listening != nil }
  private var useWave: Bool {
    !notice && (listening != nil || wave != nil) && capsule?.dynamicColor == true && !reduced
      && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
  }
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    if let wave { layer?.addSublayer(wave.layer) }
  }
  required init?(coder: NSCoder) { fatalError() }

  override func layout() {
    super.layout()
    listening?.view.frame = bounds
    if let wave {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      wave.layer.frame = bounds
      CATransaction.commit()
    }
  }

  private func refresh() {
    if useWave, let listening {
      if listening.view.superview == nil {
        listening.view.frame = bounds
        addSubview(listening.view)
      }
      if listening.view.isHidden { listening.view.isHidden = false; needsDisplay = true }
      let decay = exp(-elapsed * 5)
      // Siri already has attack and release springs. Send the current sample and
      // use our slower envelope only to emphasize the leading edge of each sound.
      let levels = targets.indices.map { i in
        let rise = max(0, targets[i] - envelopes[i].height)
        return (targets[i] + 0.85 * rise) * decay
      }
      listening.update(levels, envelope: envelopes.map { $0.height * decay },
        phase: voicePhase, locked: capsule?.locked == true)
    } else if useWave, let wave {
      if wave.layer.isHidden { wave.layer.isHidden = false; needsDisplay = true }
      let t = elapsed
      let decay = exp(-t * 4.5)
      wave.render(phase: voicePhase + t * 1.32 + 1.9 * (1 - exp(-t * 5)),
        levels: envelopes.map { $0.height * decay }, power: voicePower * decay,
        locked: capsule?.locked == true)
    } else {
      listening?.view.isHidden = true
      wave?.layer.isHidden = true
      needsDisplay = true
    }
  }
  var usingSystemWave: Bool { useWave && (listening?.view.isHidden == false || wave?.layer.superlayer != nil) }

  // Start the spring on key-up. Recognition and paste never drive the glass.
  func finish(resize: @escaping (Double) -> Void, done: @escaping () -> Void) {
    guard !reduced, !isHidden else {
      done()
      return
    }
    lens.reset()
    closingAt = CACurrentMediaTime()
    openingTick = nil
    source?.meter = nil
    source = nil
    closingTick = resize
    completion = done
    animate()
  }

  func stop(detach: Bool = true) {
    lens.reset()
    completion = nil
    closingAt = nil
    closingTick = nil
    link?.invalidate()
    link = nil
    source?.meter = nil
    source = nil
    listening?.view.isHidden = true
    if detach {
      openingTick = nil
      listening?.view.removeFromSuperview()
    }
    isHidden = true
  }

  func start(mic: Capture?, notice: Bool = false) {
    stop(detach: false)
    self.notice = notice
    isHidden = false
    targets = VoiceBands.silent
    needsDisplay = true
    reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    wave?.layer.isHidden = !useWave
    listening?.view.isHidden = !useWave
    if !reduced { animate() }
    if notice { return }
    voicePhase = 0
    voicePower = 0
    envelopes = VoiceBands.centers.map { _ in MeterEnvelope() }
    source = mic
    mic?.meter = { [weak self, weak mic] value in
      DispatchQueue.main.async {
        guard let self, let mic, self.source === mic else { return }
        self.receive(value)
      }
    }
  }

  func receive(_ levels: [Double]) {
    guard closingAt == nil, !isHidden, levels.count == envelopes.count else { return }
    lastSample = CACurrentMediaTime()
    targets = levels
    if reduced {
      let active = levels.contains { $0 > 0.12 }
      if (envelopes[0].height > 0) != active {
        envelopes = VoiceBands.centers.map { _ in MeterEnvelope() }
        if active {
          for i in envelopes.indices { envelopes[i].step(to: 0.9, elapsed: 0.05) }
        }
        voicePower = active ? 0.65 : 0
        needsDisplay = true
      }
      return
    }

  }

  private func animate() {
    guard link == nil else { return }
    lastFrame = CACurrentMediaTime()
    let driver = displayLink(target: self, selector: #selector(updateLevel(_:)))
    driver.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
    driver.add(to: .main, forMode: .common)
    link = driver
  }

  @objc private func updateLevel(_ sender: CADisplayLink) {
    let now = CACurrentMediaTime()
    if let closingAt {
      let age = now - closingAt
      closingTick?(age)
      if !notice { refresh() }
      if age >= Indicator.closingDuration {
        let done = completion
        stop()
        done?()
      }
      return
    }
    openingTick?(now)
    if notice {
      // A stationary caption needs no further display ticks until its exit.
      if openingTick == nil {
        sender.invalidate()
        link = nil
      }
      return
    }
    if now - lastSample > 0.18 { targets = VoiceBands.silent }
    let dt = min(0.05, now - lastFrame)
    for i in envelopes.indices {
      envelopes[i].step(to: targets[i], elapsed: dt)
    }
    voicePower = envelopes.map(\.height).max() ?? 0
    if openingTick == nil, useWave, hasListeningGlass, let root = glass?.layer {
      lens.update(in: root, levels: envelopes.map(\.height), dt: dt)
    } else if lens.active { lens.reset() }
    voicePhase += dt * (1.32 + (3 + 10 * voicePower) * min(1, voicePower * 6))
    lastFrame = now
    refresh()
  }

  // Fixed colors and compatibility fallback draw light only, over clear system glass.
  private static let resolution = 224
  private static let profile: [SIMD3<Double>] = {
    func bell(_ x: Double) -> Double { exp(-x * x) }
    return (0...2048).map { i in
      let d = Double(i - 1024) / 1024
      let warm = SIMD3(1.0, 0.78, 0.54) * (0.58 * bell((d - 0.067) / 0.096))
      let cool = SIMD3(0.24, 0.53, 1.0) * (0.67 * bell((d + 0.063) / 0.097))
      let haze = SIMD3(1.0, 0.86, 0.72) * (0.39 * bell((d - 0.12) / 0.34))
      let white = SIMD3<Double>(repeating: 0.65 * bell((d - 0.025) / 0.053))
      return warm + cool + haze + white
    }
  }()
  private let surface = CGContext(
    data: nil, width: Pulse.resolution, height: Pulse.resolution, bitsPerComponent: 8,
    bytesPerRow: Pulse.resolution * 4, space: CGColorSpaceCreateDeviceRGB(),
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
  override func draw(_ dirtyRect: NSRect) {
    if notice {
      // Keep text readable over the refracted background without a border.
      let radius = min(bounds.width, bounds.height) / 2
      let opacity: CGFloat = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 1 : 0.63
      NSColor(srgbRed: 0.06, green: 0.065, blue: 0.09, alpha: opacity).setFill()
      NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
      return
    }
    guard !useWave, let context = NSGraphicsContext.current?.cgContext, let surface, let data = surface.data
    else { return }
    let size = Self.resolution
    let pixels = data.assumingMemoryBound(to: UInt8.self)
    let accent = (capsule?.accent ?? .systemMint).usingColorSpace(.sRGB) ?? .white
    let fixed = SIMD3<Double>(accent.redComponent, accent.greenComponent, accent.blueComponent)
    let dynamic = capsule?.dynamicColor == true
    let locked = capsule?.locked == true
    let t = reduced ? 0 : elapsed
    let decay = exp(-t * 4.5)
    let phase = voicePhase + t * 1.32 + 1.9 * (1 - exp(-t * 5))
    let levels = envelopes.map { reduced ? 0 : $0.height * decay }
    let intensity = voicePower * decay
    let color = min(1, (locked ? 0.95 : 0.84) + 0.24 * intensity)
    let reducedTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    let profile = Self.profile
    let step = 2.0 / Double(size)
    memset(data, 0, size * size * 4)
    var previous = VoiceString.height(at: 0, levels: levels, phase: phase)
    for col in 0..<size {
      let u = (Double(col) + 0.5) / Double(size)
      let x = u * 2 - 1
      let next = VoiceString.height(at: u + step * 0.25, levels: levels, phase: phase)
      let y = (previous + next) / 2
      let slope = (next - previous) / step * bounds.height / bounds.width
      previous = next
      let scale = max(0.52, 1 / sqrt(1 + slope * slope))
      let spread = exp(-x * x * 2.2)
      let focus = VoiceString.focus(x: x, phase: phase, power: intensity)
      let glint = focus * (locked ? 1.18 : 1)
      let cap = max(0, 1 - (1 - abs(x)) * bounds.width / bounds.height)
      let limit = sqrt(max(0, 1 - cap * cap))
      let lower = max(0, Int(((1 - limit) / step).rounded()))
      let upper = size - lower
      for row in lower..<upper {
        let dy = (Double(row) + 0.5) * step - 1 - y
        // Broaden the fine core on steep bends, but keep the diffuse halo local.
        let distance = dy * (1 - (1 - scale) / (1 + 70 * dy * dy))
        let light = profile[min(2048, max(0, Int(1024 + distance * 1024)))]
        let p = pixels.advanced(by: ((size - 1 - row) * size + col) * 4)
        if reducedTransparency {
          if abs(distance) < 0.055 {
            p[0] = 255
            p[1] = 255
            p[2] = 255
            p[3] = 255
          }
          continue
        }
        let beam = light * (0.09 + 0.13 * spread + glint * (0.78 + 0.30 * intensity))
        let tint = dynamic ? beam : beam * (SIMD3(repeating: 1 - color) + fixed * color)
        let radiance = tint
        let opacity = min(1, tint.max())
        p[0] = UInt8(255 * min(opacity, radiance.x))
        p[1] = UInt8(255 * min(opacity, radiance.y))
        p[2] = UInt8(255 * min(opacity, radiance.z))
        p[3] = UInt8(255 * opacity)
      }
    }
    if let image = surface.makeImage() { context.draw(image, in: bounds) }
  }

}

final class CapsuleContent: NSView {
  let meter = Pulse()
  var accent = NSColor.systemMint {
    didSet {
      needsDisplay = true
      meter.needsDisplay = true
    }
  }
  var dynamicColor = true { didSet { meter.needsDisplay = true } }
  var locked = false { didSet { meter.needsDisplay = true } }
  let caption = NSTextField(labelWithString: "")
  override init(frame: NSRect) {
    super.init(frame: frame)
    caption.font = .systemFont(ofSize: 13, weight: .medium)
    caption.textColor = .white
    caption.alignment = .center
    caption.lineBreakMode = .byTruncatingTail
    caption.maximumNumberOfLines = 1
    for v in [meter, caption] { addSubview(v) }
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layout() {
    super.layout()
    let mid = bounds.midY
    meter.frame = bounds
    let inset: CGFloat = 12
    let h = ceil(caption.intrinsicContentSize.height)
    let width = max(0, bounds.width - 2 * inset)
    caption.frame = NSRect(x: bounds.midX - width / 2, y: mid - h / 2, width: width, height: h)
  }
}
