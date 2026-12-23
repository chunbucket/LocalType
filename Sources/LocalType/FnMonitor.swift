import ApplicationServices
import Foundation

// Keep Fn modifier edges separate from the keyboard events macOS generates
// for the Globe key. Treating the latter as typing cancels a pending double-tap.
enum ShortcutEvent: Equatable {
  case fn(Bool), globe, key(escape: Bool), pointer, pass

  static func classify(type: CGEventType, key: Int64, flags: CGEventFlags,
                       repeating: Bool = false) -> Self {
    switch type {
    case .flagsChanged, .keyDown, .keyUp:
      if key == 0xB3 { return .globe }
      if let down = FnGesture.transition(type: type, key: key, flags: flags) {
        if type == .keyDown && repeating { return .globe }
        return .fn(down)
      }
      return type == .keyDown ? .key(escape: key == 53) : .pass
    case .leftMouseDown, .rightMouseDown, .otherMouseDown: return .pointer
    default: return .pass
    }
  }
}

// Both sources share one serial run loop. Consuming Fn at the HID stage
// prevents a duplicate event at the session stage. The session tap also
// handles keyboards that only deliver Fn there and remains usable on its own.
final class FnMonitor {
  static let pasteMarker: Int64 = 0x4C54_5950
  private var session: CFMachPort?
  private var modifier: CFMachPort?
  private let lock = NSLock()
  private var recording = false
  var installed: Bool { session != nil }
  var onEvent: ((ShortcutEvent, Double) -> Void)?
  var onInterruption: (() -> Void)?

  func setRecording(_ value: Bool) { lock.withLock { recording = value } }

  func install() {
    guard !installed else { return }
    let context = Unmanaged.passUnretained(self).toOpaque()
    let callback: CGEventTapCallBack = { _, type, event, context in
      let monitor = Unmanaged<FnMonitor>.fromOpaque(context!).takeUnretainedValue()
      if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        monitor.reenable()
        DispatchQueue.main.async { monitor.onInterruption?() }
        return Unmanaged.passUnretained(event)
      }
      if event.getIntegerValueField(.eventSourceUserData) == FnMonitor.pasteMarker {
        return Unmanaged.passUnretained(event)
      }
      let input = ShortcutEvent.classify(type: type,
        key: event.getIntegerValueField(.keyboardEventKeycode), flags: event.flags,
        repeating: type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
      switch input {
      case .pass: return Unmanaged.passUnretained(event)
      case .globe: return nil
      default: break
      }
      // HID and session events can carry inconsistent timestamps. Stamp both
      // edges on this serial callback thread, before queuing work on the UI.
      let time = Double(DispatchTime.now().uptimeNanoseconds) / 1e9
      let consumeEscape = input == .key(escape: true) && monitor.lock.withLock { monitor.recording }
      DispatchQueue.main.async { monitor.onEvent?(input, time) }
      if case .fn = input { return nil }
      return consumeEscape ? nil : Unmanaged.passUnretained(event)
    }
    let mask = [CGEventType.flagsChanged, .keyDown, .keyUp, .leftMouseDown, .rightMouseDown,
                .otherMouseDown].reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
    guard let session = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
      options: .defaultTap, eventsOfInterest: mask, callback: callback, userInfo: context)
    else { return }
    self.session = session
    modifier = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap,
      options: .defaultTap, eventsOfInterest: 1 << CGEventType.flagsChanged.rawValue,
      callback: callback, userInfo: context)
    let worker = Thread { [self] in
      for tap in [self.session, modifier].compactMap({ $0 }) {
        CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0),
                           .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
      }
      CFRunLoopRun()
    }
    worker.name = "LocalType Fn"
    worker.qualityOfService = .userInteractive
    worker.start()
  }

  func reenable() {
    for tap in [session, modifier].compactMap({ $0 }) where !CGEvent.tapIsEnabled(tap: tap) {
      CGEvent.tapEnable(tap: tap, enable: true)
    }
  }
}
