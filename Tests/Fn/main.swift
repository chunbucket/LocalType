import ApplicationServices
import Foundation

// Run without Accessibility or microphone access. Exercise input routing before
// the gesture, so synthetic tests can't silently omit the Globe key companion.
struct Replay {
  var gesture = FnGesture()
  var actions: [FnGesture.Action] = []
  var cancellations = 0
  mutating func send(_ type: CGEventType, _ key: Int64, _ t: Double,
                     fn: Bool = false, repeating: Bool = false) {
    let input = ShortcutEvent.classify(type: type, key: key,
      flags: fn ? .maskSecondaryFn : [], repeating: repeating)
    switch input {
    case .fn(let down):
      let action = gesture.handle(down: down, at: t, interval: 0.5)
      if action != .ignore { actions.append(action) }
    case .key(let escape):
      if escape || !gesture.locked { gesture = FnGesture(); cancellations += 1 }
    case .pass, .globe, .pointer: break
    }
  }
}

for gap in [0.025, 0.09, 0.24, 0.56, 0.64] {
  for companion in [false, true] {
    for duplicate in [false, true] {
      var r = Replay()
      for t in [0.0, 0.08 + gap] {
        r.send(.flagsChanged, 63, t, fn: true)
        if duplicate { r.send(.keyDown, 63, t + 0.001, fn: true) }
        if companion { r.send(.keyDown, 179, t + 0.002, fn: true) }
        r.send(.flagsChanged, 63, t + 0.08)
        if duplicate { r.send(.keyUp, 63, t + 0.081) }
        if companion {
          r.send(.keyUp, 179, t + 0.082)
          r.send(.keyDown, 179, t + 0.083)
          r.send(.keyUp, 179, t + 0.084)
        }
      }
      precondition(r.gesture.locked && r.cancellations == 0)
      r.send(.keyDown, 63, 1, repeating: true)
      r.send(.keyDown, 123, 1.01, fn: true)
      precondition(r.gesture.locked)
      r.send(.flagsChanged, 63, 2, fn: true)
      r.send(.flagsChanged, 63, 2.06)
      precondition(!r.gesture.locked && r.actions == [.start, .discard, .lock, .finish])
    }
  }
}
for key: Int64 in [0, 53, 123] {
  var r = Replay()
  r.send(.flagsChanged, 63, 0, fn: true)
  r.send(.flagsChanged, 63, 0.08)
  r.send(.keyDown, key, 0.09)
  r.send(.flagsChanged, 63, 0.15, fn: true)
  precondition(r.actions == [.start, .discard, .start] && r.cancellations == 1)
}
var hold = Replay()
hold.send(.keyDown, 63, 0)
hold.send(.keyDown, 179, 0.16)
hold.send(.keyUp, 179, 0.17)
hold.send(.keyUp, 63, 0.8)
precondition(hold.actions == [.start, .finish] && hold.cancellations == 0)
print("Fn input and gesture tests passed")

// An unreliable key-up time used to turn multi-second recordings into
// single taps, dropping the buffers before the recognizer ever saw them.
for duration in [FnGesture.tapLimit, 0.875, 3.371, 3.606, 5.312, 7.606, 12.160, 12.822, 119.0] {
  for elapsed in [-0.2, 0.0, 0.01, 0.419, 0.8] {
    var g = FnGesture()
    precondition(g.handle(down: true, at: 1, interval: 0.5) == .start)
    precondition(g.handle(down: false, at: 1 + elapsed, interval: 0.5,
                          capturedSeconds: duration) == .finish)
    precondition(g.handle(down: false, at: 1.5, interval: 0.5) == .ignore)
    // The next press must start fresh instead of locking.
    precondition(g.handle(down: true, at: 1.1 + elapsed, interval: 0.5) == .start)
    precondition(!g.locked)
  }
}
for duration in [0.0, 0.08, 0.29, 0.419] {
  var g = FnGesture()
  precondition(g.handle(down: true, at: 0, interval: 0.5) == .start)
  precondition(g.handle(down: false, at: duration, interval: 0.5,
                        capturedSeconds: duration) == .discard)
  precondition(g.handle(down: true, at: duration + 0.2, interval: 0.5) == .lock)
  precondition(g.handle(down: false, at: duration + 1, interval: 0.5,
                        capturedSeconds: 0.8) == .ignore)
  precondition(g.locked && g.handle(down: true, at: 2, interval: 0.5) == .finish)
}
print("Audio duration protects holds with stale key timestamps and preserves short double-taps")
