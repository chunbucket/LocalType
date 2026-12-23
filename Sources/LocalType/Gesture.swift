import ApplicationServices
import Foundation

struct FnGesture {
  enum Action { case start, discard, finish, lock, ignore }
  static let tapLimit = 0.42
  static func lockInterval(_ system: Double) -> Double { max(0.65, min(0.85, system)) }
  // Dedicated Fn keys can report modifier changes, key transitions, or both.
  // Never treat an arrow key carrying the secondary-Fn flag as Fn itself.
  static func transition(type: CGEventType, key: Int64, flags: CGEventFlags) -> Bool? {
    guard key == 63 else { return nil }
    switch type {
    case .flagsChanged: return flags.contains(.maskSecondaryFn)
    case .keyDown: return true
    case .keyUp: return false
    default: return nil
    }
  }
  private var pressed: Double?
  private var firstTap: Double?
  private(set) var locked = false
  mutating func handle(down: Bool, at time: Double, interval: Double,
                       capturedSeconds: TimeInterval = 0) -> Action {
    if down {
      guard pressed == nil else { return .ignore }
      if locked {
        self = FnGesture()
        return .finish
      }
      pressed = time
      if let firstTap, time >= firstTap, time - firstTap <= Self.lockInterval(interval) {
        locked = true
        self.firstTap = nil
        return .lock
      }
      firstTap = nil
      return .start
    }
    guard let start = pressed else { return .ignore }
    pressed = nil
    if locked { return .ignore }
    // Only a genuinely short press can arm the double-tap. Never clear a
    // recording long enough to be a hold, even if both edges arrive together.
    if (0..<Self.tapLimit).contains(time - start), capturedSeconds < Self.tapLimit {
      firstTap = time
      return .discard
    }
    return .finish
  }
}

// Non-nil empty string means a known boundary (start, whitespace or selection).
// nil means the app did not expose the caret, so a recent paste may be relevant.
func previousCharacter() -> String? {
  var focused: CFTypeRef?
  guard
    AXUIElementCopyAttributeValue(
      AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused)
      == .success,
    let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
  else { return nil }
  let field = focused as! AXUIElement
  var selection: CFTypeRef?
  var range = CFRange()
  guard
    AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &selection)
      == .success,
    let selection, CFGetTypeID(selection) == AXValueGetTypeID(),
    AXValueGetValue(selection as! AXValue, .cfRange, &range)
  else { return nil }
  guard range.length == 0, range.location > 0 else { return "" }
  var previous = CFRange(location: range.location - 1, length: 1)
  var value: CFTypeRef?
  guard let parameter = AXValueCreate(.cfRange, &previous),
    AXUIElementCopyParameterizedAttributeValue(
      field, kAXStringForRangeParameterizedAttribute as CFString, parameter, &value) == .success
  else { return nil }
  return value as? String
}

struct PasteBoundary {
  var pid: pid_t
  var end: Character
  var timestamp: TimeInterval
  func recent(_ destination: pid_t, now: TimeInterval) -> String? {
    pid == destination && now - timestamp < 90 ? String(end) : nil
  }
}

func spaced(_ text: String, after previous: String?) -> String {
  guard let left = previous?.last, let right = text.first,
    !left.isWhitespace, !right.isWhitespace,
    !"([{/\\@#$‘“—-".contains(left), !".,;:!?…)]}’'".contains(right)
  else { return text }
  return " " + text
}
