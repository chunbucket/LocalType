import GlassBridge
import SwiftUI

// The SwiftUI Siri material and its value layout are private. Restrict the bridge to
// the tested system build and leave the Metal renderer available on every other build.
@MainActor
final class ListeningGlass {
  private struct Options {
    let anchor = UnitPoint.center
    var opacity: Float = 1
    let attending: UInt8 = 0
    var power: Float
    var meters: ([Float], [Float])?
  }

  struct Platter: View {
    let material: Glass
    var body: some View {
      Color.clear
        .glassEffect(material, in: Capsule())
    }
  }

  private let base: Glass
  private let modifier: UnsafeMutableRawPointer
  // Siri classifies each interval by its lower edge. Supply upper stops, not filter centers.
  private let frequencies: [Float] = [240, 560, 1270, 3050, 6200]
  private var lastLevels: [Float] = []
  private var lastLocked = false
  let view: NSHostingView<Platter>

  init?() {
    var build = [CChar](repeating: 0, count: 64)
    var length = build.count
    guard sysctlbyname("kern.osversion", &build, &length, nil, 0) == 0,
      String(cString: build) == "26B131", MemoryLayout<Glass>.size == 40,
      MemoryLayout<Options>.size == 48, MemoryLayout<Options>.offset(of: \.meters) == 32,
      let handle = dlopen("/System/Library/Frameworks/SwiftUICore.framework/SwiftUICore", RTLD_LAZY),
      let getter = dlsym(handle, "$s7SwiftUI6_GlassV4siriACvgZ"),
      let modifier = dlsym(handle, "$s7SwiftUI6_GlassV15siriWaveOptionsyA2C04SirieF0VSgF")
    else { return nil }
    self.modifier = modifier
    base = unsafeBitCast(getter, to: (@convention(thin) () -> Glass).self)()
    view = NSHostingView(rootView: Platter(material: base))
    view.sizingOptions = []
    view.autoresizingMask = [.width, .height]
    view.frame = NSRect(origin: .zero, size: Indicator.size)
    view.alphaValue = 0.64
    view.isHidden = true
  }

  private weak var thread: CALayer?

  private func findThread(in layer: CALayer) -> CALayer? {
    if String(describing: type(of: layer)) == "SiriWaveLayer" {
      return layer.sublayers?.first { String(describing: type(of: $0)) == "SiriMetalLayer" }
    }
    for child in layer.sublayers ?? [] {
      if let found = findThread(in: child) { return found }
    }
    return nil
  }

  private func styleThread(_ envelope: [Double], phase: Double) {
    guard let root = view.layer else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    if thread?.superlayer == nil {
      guard let layer = findThread(in: root) else { return }
      thread = layer
      // Keep the lens and its background refraction at their original exposure.
      if let light = CIFilter(name: "CIExposureAdjust"),
        let color = CIFilter(name: "CIColorControls") {
        light.setValue(0.52, forKey: "inputEV")
        color.setValue(1.45, forKey: "inputSaturation")
        layer.filters = [light, color]
      }
    }
    guard let thread, thread.bounds.width > 0 else { return }
    let width = thread.bounds.width
    let amplitude = 2.8 * min(1, width / Indicator.size.width)
    let bass = max(envelope[0], envelope[1])
    let treble = max(envelope[3], envelope[4])
    let left = amplitude * min(1, 0.75 * bass + 0.25 * envelope[2]) * sin(phase * 1.27)
    let right = amplitude * min(1, 0.65 * treble + 0.35 * envelope[2]) * sin(phase * 1.61 + 1.4)
    // Interpolate between the two offsets across the native wave's surface.
    thread.setAffineTransform(CGAffineTransform(a: 1, b: (right - left) / width, c: 0,
      d: 1, tx: 0, ty: left + thread.anchorPoint.x * (right - left)))
  }

  func update(_ levels: [Double], envelope: [Double], phase: Double, locked: Bool) {
    // The native wave uses bass for displacement, mids for fill and treble for
    // color separation. Limit the fill so consonants retain a defined light edge.
    guard levels.count == frequencies.count, envelope.count == levels.count else { return }
    styleThread(envelope, phase: phase)
    let bands = levels.enumerated().map { i, level -> Float in
      let gain = i < 2 ? 0.255 : (i < 4 ? 0.058 : 0.17)
      return Float(gain * tanh(1.1 * max(0, level)))
    }
    guard lastLevels != bands || lastLocked != locked else { return }
    lastLevels = bands
    lastLocked = locked
    let options = Options(opacity: locked ? 1 : 0.94, power: bands.max() ?? 0,
                          meters: (bands, frequencies))
    let result = UnsafeMutablePointer<Glass>.allocate(capacity: 1)
    defer { result.deallocate() }
    withUnsafePointer(to: base) { glass in
      withUnsafePointer(to: options) { LTApplyGlass(modifier, result, $0, glass) }
    }
    view.rootView = Platter(material: result.move())
  }
}
