import AVFoundation
import AppKit
import Carbon
import FluidAudio
import FoundationModels

let recognizer = Recognizer()
#if MODEL_SETUP
  Task {
    do {
      print(try await AsrModels.download().path)
      exit(0)
    } catch {
      print(error)
      exit(1)
    }
  }
  dispatchMain()
#else
  // App Sandbox disallows global key interception. Restrict network sockets separately.
  // Fail closed if the OS removes this legacy API.
  typealias Restrict =
    @convention(c) (
      UnsafePointer<CChar>, UInt64, UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>?
    ) -> Int32
  guard let symbol = dlsym(dlopen(nil, RTLD_NOW), "sandbox_init"),
    unsafeBitCast(symbol, to: Restrict.self)("(version 1)(allow default)(deny network*)", 0, nil)
      == 0
  else { fatalError("Could not enforce offline mode") }
  if CommandLine.arguments.contains("--transcribe") {
    Task {
      do {
        try await recognizer.prepare()
        for path in CommandLine.arguments.dropFirst(2) {
          let f = try AVAudioFile(forReading: URL(fileURLWithPath: path))
          let b = AVAudioPCMBuffer(
            pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
          try f.read(into: b)
          let begin = Date()
          let reading = try await recognizer.recognize([b])
          print(path, reading, Date().timeIntervalSince(begin))
        }
        exit(0)
      } catch {
        print(error)
        exit(1)
      }
    }
    dispatchMain()
  }
  if CommandLine.arguments.contains("--test") {
    Task {
      do {
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments.last!))
        let buffer = AVAudioPCMBuffer(
          pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        try await recognizer.prepare()
        let start = Date()
        let raw = try await recognizer.recognize([buffer])
        print(raw, Date().timeIntervalSince(start), SystemLanguageModel.default.availability)
        print(await tidy(raw, polish: false))
        precondition(
          Capture.strength(0) == 0 && Capture.strength(0.0019) == 0 && Capture.strength(0.02) > 0
            && Capture.strength(0.2) == 1)
        precondition(Capture.strength(0.003) > 0)
        for rect in [
          NSRect(x: 0, y: 0, width: 1440, height: 880),
          NSRect(x: -1920, y: -120, width: 1920, height: 1080),
        ] {
          for x in [rect.minX, rect.midX, rect.maxX] {
            for y in [rect.minY, rect.midY, rect.maxY] {
              let point = NSPoint(x: x, y: y)
              for width in [Indicator.size.width, 164, 292] {
                let size = NSSize(width: width, height: Indicator.size.height)
                let pill = NSRect(origin: Indicator.origin(near: point, in: rect, size: size), size: size)
                precondition(rect.contains(pill) && !pill.insetBy(dx: -8, dy: -8).contains(point))
                precondition(rect.contains(Indicator.openingFrame(in: pill, elapsed: 0.24)))
              }
            }
          }
        }
        for fps in [30, 60, 120] {
          var shape = LensShape()
          for i in 0..<(fps * 6) {
            shape.step(levels: i % fps < fps / 2 ? [1,0,0,0,0] : [0,0,1,1,0], dt: 1 / Double(fps))
            for x in -21...21 {
              let section = shape.section(at: Double(x))
              precondition((16...22).contains(section.radius) && abs(section.offset) < 2)
            }
          }
        }
        print("Soft lens curvature bounds passed")
        let target = NSRect(origin: NSPoint(x: 16, y: 16), size: Indicator.size)
        let expansion = (0...90).map {
          Indicator.openingFrame(in: target, elapsed: Double($0) / 120)
        }
        precondition(expansion.first?.width == 0 && expansion.last == target)
        precondition(expansion.allSatisfy {
          abs($0.midX - target.midX) < 0.001 && abs($0.midY - target.midY) < 0.001
            && $0.height == target.height
            && $0.width >= 0 && $0.width <= target.width + 6
        })
        precondition(expansion.contains { $0.width > target.width + 3 })
        for start in [target, expansion[14], expansion[0]] {
          let frames = (0...45).map {
            Indicator.closingFrame(from: start, elapsed: Double($0) / 120)
          }
          precondition(frames.first == start && frames.last?.width == 0)
          precondition(zip(frames, frames.dropFirst()).allSatisfy { $0.width >= $1.width })
          precondition(frames.allSatisfy {
            abs($0.midX - target.midX) < 0.001 && abs($0.midY - target.midY) < 0.001
              && $0.width >= 0 && $0.height == target.height
          })
        }
        print("Opening and closing spring, quiet input and multi-display placement checks passed")
        let fast = Date()
        let quick = await tidy(
          "This is the the first prompt.And this is the second.", polish: false)
        print(quick, Date().timeIntervalSince(fast))
        precondition(quick == "This is the first prompt. And this is the second.")
        for input in [
          raw, "Um, I I didn't say that.", "How fast how much music?", "Could you just", "No. No.",
        ] {
          for style in [DictationStyle.standard, .messages] {
            let output = await transcript(input, clean: false, polish: true, style: style)
            precondition(output.utf8.elementsEqual(input.utf8))
            precondition(spaced(output, after: ".") == " " + input)
            precondition(spaced(output, after: "") == input)
          }
        }
        for (input, expected) in [
          ("Um, how we lookin?", "How we lookin?"),
          ("I, um, think, uh, we should go.", "I think we should go."),
          ("Um. Uh, I I like the the music.", "I I like the the music."),
          ("Okay. Um, let's go.", "Okay. Let's go."),
          ("Can we, um?", "Can we?"), ("Um, uh.", ""),
          ("Um, iPhone, um, works.", "iPhone works."),
          ("Uh huh. Uh oh.", "Uh huh. Uh oh."),
          ("Uh-huh. Uh-oh. The ums. “um”", "Uh-huh. Uh-oh. The ums. “um”"),
          ("I like, like, this.", "I like, like, this."),
          ("🍎 um yes", "🍎 yes")
        ] {
          let output = await transcript(input, clean: false, polish: false, style: .standard, removeFillers: true)
          precondition(output == expected, "Unexpected filler result for test case: \(input)")
        }
        print("Filler-only, verbatim and spacing checks passed")
        for rate in [16000.0, 44100, 48000] {
          let pitchMeter = VoiceBands(rate: rate)
          func bass(_ frequency: Double) -> Double {
            let samples = (0..<Int(rate * 0.025)).map {
              Float(0.018 * sin(2 * .pi * frequency * Double($0) / rate))
            }
            return samples.withUnsafeBufferPointer { pitchMeter.levels($0)[0] }
          }
          _ = bass(135)
          let rise = bass(185)
          precondition(rise > bass(185) + 0.1)
          let bands = VoiceBands(rate: rate)
          for (index, hz) in VoiceBands.centers.enumerated() {
            let tone = (0..<2048).map { Float(0.04 * sin(2 * Double.pi * hz * Double($0) / rate)) }
            let levels = tone.withUnsafeBufferPointer { bands.levels($0) }
            precondition(levels[index] == levels.max())
            precondition(levels.filter { $0 > levels[index] - 0.2 }.count == 1)
          }
          let quiet = Array(repeating: Float.zero, count: 1024)
          precondition(quiet.withUnsafeBufferPointer { bands.levels($0) } == VoiceBands.silent)
        }
        print("Independent band and silence checks passed")
        let rest = VoiceBands.silent
        var shapes = [[Double]]()
        for band in rest.indices {
          var signal = rest
          signal[band] = 0.8
          let shape = (0...100).map {
            VoiceString.height(at: Double($0) / 100, levels: signal, phase: 0.5)
          }
          precondition(shape.allSatisfy { $0.isFinite && abs($0) < 0.65 })
          precondition(!shapes.contains(shape))
          shapes.append(shape)
          for u in [0.0, 1.0] {
            precondition(
              abs(
                VoiceString.height(at: u, levels: signal, phase: 0.5)
                  - VoiceString.height(at: u, levels: rest, phase: 0)) < 0.00001)
          }
        }
        precondition(
          VoiceString.height(at: 0.5, levels: rest, phase: 0)
            != VoiceString.height(at: 0.5, levels: rest, phase: 1))
        precondition(VoiceString.focus(x: 0, phase: 0, power: 0) > 0.9)
        precondition(VoiceString.focus(x: 0.8, phase: 0, power: 0) < 0.01)
        print("String harmonics, fixed endpoints, idle motion and focal light checks passed")
        for fps in [30.0, 60.0, 120.0] {
          var meter = MeterEnvelope()
          for _ in 0..<Int(fps) {
            let before = meter.height
            meter.step(to: 0.9, elapsed: 1 / fps)
            precondition(meter.height >= before && meter.height <= 0.9)
          }
          let peak = meter.height
          precondition(peak == 0.9)
          for _ in 0..<Int(fps) {
            let before = meter.height
            meter.step(to: 0, elapsed: 1 / fps)
            precondition(meter.height <= before && meter.height >= 0)
          }
          precondition(meter.height == 0)
        }
        print("Meter rise, decay and idle checks passed")
        var g = FnGesture()
        func event(_ down: Bool, _ t: Double) -> FnGesture.Action {
          g.handle(down: down, at: t, interval: 0.4)
        }
        precondition(
          event(true, 0) == .start && event(false, 0.1) == .discard && event(true, 0.2) == .lock
            && event(false, 0.3) == .ignore && g.locked && event(true, 3) == .finish
            && event(false, 3.1) == .ignore)
        precondition(event(true, 4) == .start && event(false, 5) == .finish)
        for gap in [0.035, 0.19, 0.39] {
          g = FnGesture()
          precondition(event(true, 0) == .start && event(true, 0.01) == .ignore)
          precondition(event(false, 0.29) == .discard && event(false, 0.30) == .ignore)
          precondition(event(true, 0.29 + gap) == .lock && event(false, 0.35 + gap) == .ignore)
          precondition(g.locked && event(true, 2) == .finish && event(false, 2.1) == .ignore)
        }
        precondition(event(true, 3) == .start && event(false, 3.08) == .discard)
        precondition(event(true, 4) == .start && !g.locked && event(false, 4.4) == .finish)
        print("Fn hold, double tap, duplicate events, timeout and unlock passed")
        let sample =
          "Wow, it's ready?Can we like use the the model to fix the grammar? How fast how much time does this take?"
        precondition(
          basicEdit("I I like the the music.Wow!Really?") == "I like the music. Wow! Really?")
        precondition(basicEdit("How fast how much time?") == "How much time?")
        let boundary = PasteBoundary(pid: 10, end: ".", timestamp: 10)
        precondition(boundary.recent(11, now: 11) == nil && boundary.recent(10, now: 110) == nil)
        for previous in [".", "?", "!", ",", "a", "5", ")", "”", boundary.recent(10, now: 11)!] {
          precondition(spaced("And more", after: previous) == " And more")
        }
        for previous in ["", " ", "\n", "(", "@"] {
          precondition(spaced("And more", after: previous) == "And more")
        }
        precondition(spaced("!", after: "a") == "!")
        let chat = DictationStyle(bundleID: "com.apple.MobileSMS")
        precondition(
          chat == .messages && DictationStyle(bundleID: "com.apple.TextEdit") == .standard)
        precondition(
          chat.finish("On my way.") == "On my way" && chat.finish("You coming?") == "You coming?"
            && chat.finish("Wait...") == "Wait...")
        print(await tidy("Yeah, I'm gonna be there in like 10 minutes.", polish: true, style: chat))
        let begin = Date()
        print(await tidy(sample, polish: true), Date().timeIntervalSince(begin))
        exit(raw.lowercased().contains("music") ? 0 : 1)
      } catch {
        print(error)
        exit(1)
      }
    }
    dispatchMain()
  }

  final class Controller: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let status = NSMenuItem(title: "Loading Parakeet…", action: nil, keyEquivalent: "")
    let menu = NSMenu()
    let hud = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 324, height: 136),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    var pointerMonitor: Any?
    private var indicatorSize = Indicator.size
    var followsPointer: Bool { !UserDefaults.standard.bool(forKey: "fixedIndicator") }
    private func positionIndicator() {
      let point = NSEvent.mouseLocation
      guard
        let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main
      else { return }
      let origin = Indicator.origin(near: point, in: screen.visibleFrame, size: indicatorSize)
      // The glass sits 16 points inside its transparent host.
      let desired = NSPoint(x: origin.x - 16, y: origin.y - 16)
      if hud.frame.origin != desired { hud.setFrameOrigin(desired) }
    }
    private func stopFollowing() {
      if let pointerMonitor { NSEvent.removeMonitor(pointerMonitor) }
      pointerMonitor = nil
    }
    private func placeHUD() {
      stopFollowing()
      if followsPointer && !CommandLine.arguments.contains("--preview") {
        positionIndicator()
        pointerMonitor = NSEvent.addGlobalMonitorForEvents(matching: [
          .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        ]) { [weak self] _ in
          self?.positionIndicator()
        }
      } else if let r = NSScreen.main?.visibleFrame {
        hud.setFrameOrigin(NSPoint(x: r.midX - hud.frame.width / 2, y: r.minY + 20))
      }
    }
    @objc func toggleFollow() {
      UserDefaults.standard.set(followsPointer, forKey: "fixedIndicator")
      if hud.isVisible { placeHUD() }
    }
    var gesture = FnGesture()
    private var normalGlassVariant: Int?
    let glass = NSGlassEffectView(frame: NSRect(x: 139, y: 16, width: 46, height: 46))
    let face = CapsuleContent(frame: NSRect(x: 0, y: 0, width: 46, height: 46))
    var pulse: Pulse { face.meter }
    var label: NSTextField { face.caption }
    var tap: CFMachPort?
    var hotkey: EventHotKeyRef?
    var recording: Capture?
    private var pausedTap: Capture?
    var activeKey: String?
    var target: NSRunningApplication?
    var ready = false
    var busy = false
    var boundary: PasteBoundary?
    static let pasteMarker: Int64 = 0x4C54_5950
    var last = ""
    var original = ""
    private let history = MainActor.assumeIsolated { HistoryWindow() }
    private var saveCurrent = false
    private var historyEnabled: Bool { !UserDefaults.standard.bool(forKey: "pauseHistory") }

    @MainActor @objc func showHistory() { history.present() }
    @objc func toggleHistory() {
      UserDefaults.standard.set(historyEnabled, forKey: "pauseHistory")
      if !historyEnabled { saveCurrent = false }
    }
    var token = 0
    var cancelTimer: Timer?
    var permissionTimer: Timer?
    var polish: Bool { UserDefaults.standard.bool(forKey: "polish") }
    var removeFillers: Bool { !UserDefaults.standard.bool(forKey: "keepHesitations") }
    var clean: Bool { !UserDefaults.standard.bool(forKey: "verbatim") }
    func applicationDidFinishLaunching(_ note: Notification) {
      UserDefaults.standard.register(defaults: ["polish": false, "verbatim": true])
      if let rgb = UserDefaults.standard.array(forKey: "indicatorRGB") as? [Double], rgb.count == 3
      {
        face.accent = NSColor(srgbRed: rgb[0], green: rgb[1], blue: rgb[2], alpha: 1)
      }
      item.menu = menu
      menu.delegate = self
      item.button?.image = NSImage(
        systemSymbolName: "waveform", accessibilityDescription: "LocalType")
      hud.isOpaque = false
      hud.backgroundColor = .clear
      hud.level = .floating
      hud.ignoresMouseEvents = true
      hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      hud.hasShadow = false
      glass.style = .clear
      glass.tintColor = nil
      if pulse.hasListeningGlass, glass.responds(to: NSSelectorFromString("_variant")),
        glass.responds(to: NSSelectorFromString("set_variant:")) {
        normalGlassVariant = glass.value(forKey: "_variant") as? Int
      }
      face.dynamicColor = !UserDefaults.standard.bool(forKey: "solidIndicator")
      glass.contentView = face
      face.autoresizingMask = [.width, .height]
      hud.contentView?.wantsLayer = true
      hud.contentView?.addSubview(glass)
      pulse.glass = glass
      if CommandLine.arguments.contains("--preview") {
        preview()
        return
      }
      shortcuts()
      Task { @MainActor in
        do {
          try await recognizer.prepare()
          guard await AVCaptureDevice.requestAccess(for: .audio) else {
            status.title = "Allow Microphone, then relaunch"
            show(status.title)
            return
          }
          ready = true
          setupFn()
          if tap == nil {
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
            permissionTimer = Timer.scheduledTimer(
              timeInterval: 2, target: self, selector: #selector(setupFn), userInfo: nil,
              repeats: true)
          }
          idle()
          show(status.title)
        } catch {
          status.title = "Model error: " + error.localizedDescription
          show("Could not load Parakeet")
        }
      }
    }
    func idle() {
      status.title = tap == nil ? "Hold ⌃⌥Space · Copy only" : "Hold Fn · Double-tap to lock"
    }
    func preview() {
      show("Listening", listening: true)
      let levels = [
        [0.0, 0, 0, 0, 0], [0.48, 0.12, 0.66, 0.25, 0.02], [0.76, 0.95, 0.46, 0.18, 0.32],
        [0.35, 0.78, 0.5, 0.94, 0.38], [0.12, 0.31, 0.73, 0.24, 0.87],
        [0.48, 0.12, 0.66, 0.25, 0.02], [0.23, 0.55, 0.17, 0.42, 0.19], VoiceBands.silent,
      ]
      for i in 0..<26 {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12 * Double(i)) {
          self.pulse.receive(levels[i % levels.count])
        }
      }
      print("Window", hud.windowNumber)
      fflush(stdout)
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        self.face.layoutSubtreeIfNeeded()
        precondition(self.hud.alphaValue > 0.99 && abs(self.glass.frame.minY - 16) < 0.5)
        let center = self.face.convert(self.pulse.frame, to: self.hud.contentView)
        precondition(self.label.isHidden && !self.pulse.isHidden)
        precondition(
          self.glass.contentView === self.face && self.glass.alphaValue == 1 && !self.glass.isHidden
            && self.glass.tintColor == nil)
        precondition(
          self.glass.frame.size == Indicator.size
            && self.glass.cornerRadius == self.glass.frame.height / 2)
        if self.pulse.hasListeningGlass && self.pulse.usingSystemWave {
          precondition(self.pulse.lens.active)
          print("Soft glass contour active")
        }
        print("Listening glass", self.pulse.hasListeningGlass, "System wave", self.pulse.usingSystemWave, "Meter", center, "glass", self.glass.frame)
        precondition(
          abs(center.midX - self.glass.frame.midX) < 1
            && abs(center.midY - self.glass.frame.midY) < 1)
        fflush(stdout)
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) { self.face.locked = true }
      DispatchQueue.main.asyncAfter(deadline: .now() + 4.15) { self.finishIndicator() }
      DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self.show("No speech detected") }
      DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
        self.face.layoutSubtreeIfNeeded()
        let caption = self.face.convert(self.label.frame, to: self.hud.contentView)
        precondition(!self.label.isHidden && self.label.alphaValue == 1)
        precondition(abs(caption.midX - self.glass.frame.midX) < 1 && abs(caption.midY - self.glass.frame.midY) < 1)
        precondition(self.glass.frame.height == Indicator.size.height && !self.pulse.usingSystemWave)
        precondition(!self.pulse.lens.active)
        print("Notice", self.glass.frame)
      }
      DispatchQueue.main.asyncAfter(deadline: .now() + 8) {
        precondition(!self.hud.isVisible && self.pointerMonitor == nil)
        NSApp.terminate(nil)
      }
    }
    func show(_ message: String, listening: Bool = false) {
      token += 1
      let number = token
      hud.alphaValue = 1
      label.stringValue = !listening ? message : ""
      label.isHidden = listening
      face.locked = listening && (gesture.locked || activeKey == "menu")
      pulse.setAccessibilityElement(listening)
      pulse.setAccessibilityRole(.image)
      pulse.setAccessibilityLabel(message)
      let animated = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
      let height = Indicator.size.height
      let width: CGFloat =
        !listening
        ? min(292, max(110, ceil(label.intrinsicContentSize.width) + 36)) : Indicator.size.width
      indicatorSize = NSSize(width: width, height: height)
      label.alphaValue = 1
      hud.setContentSize(NSSize(width: width + 32, height: height + 32))
      let frame = NSRect(x: 16, y: 16, width: width, height: height)
      if let normalGlassVariant {
        let lens = !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        glass.setValue(lens ? 11 : normalGlassVariant, forKey: "_variant")
      }
      glass.cornerRadius = height / 2
      face.needsDisplay = true
      // Keep the panel fixed so the glass expands equally on both sides of the pointer.
      if animated {
        setIndicatorFrame(Indicator.openingFrame(in: frame, elapsed: 0))
        let start = CACurrentMediaTime()
        pulse.openingTick = { [weak self] now in
          guard let self else { return }
          let elapsed = now - start
          self.setIndicatorFrame(Indicator.openingFrame(in: frame, elapsed: elapsed))
          if elapsed >= Indicator.openingDuration { self.pulse.openingTick = nil }
        }
      } else {
        pulse.openingTick = nil
        glass.frame = frame
      }
      pulse.start(mic: listening ? recording : nil, notice: !listening)
      face.needsLayout = true
      placeHUD()
      hud.orderFrontRegardless()
      if !listening {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.3) {
          if self.token == number { self.finishIndicator() }
        }
      }
    }
    @objc func setupFn() {
      guard tap == nil, AXIsProcessTrusted() else { return }
      let mask = [
        CGEventType.flagsChanged, .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown,
      ].reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
      tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: CGEventMask(mask),
        callback: { _, type, event, ptr in
          let c = Unmanaged<Controller>.fromOpaque(ptr!).takeUnretainedValue()
          if type != .flagsChanged
            && event.getIntegerValueField(.eventSourceUserData) != Controller.pasteMarker
          {
            c.boundary = nil
          }
          if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            c.cancel()
            if let tap = c.tap { CGEvent.tapEnable(tap: tap, enable: true) }
          } else if type == .flagsChanged && event.getIntegerValueField(.keyboardEventKeycode) == 63
          {
            let down = event.flags.contains(.maskSecondaryFn)
            let time = Double(event.timestamp) / 1e9
            DispatchQueue.main.async { c.fn(down, time) }
            return nil
          } else if type == .keyDown && c.pausedTap != nil {
            c.clearPausedTap()
          } else if type == .keyDown && c.recording != nil
            && event.getIntegerValueField(.keyboardEventKeycode) == 53
          {
            c.cancel()
            return nil
          } else if type == .keyDown && c.activeKey == "Fn" && !c.gesture.locked {
            c.cancel()
          }
          return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
      if let tap {
        CFRunLoopAddSource(
          CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        permissionTimer?.invalidate()
        if !busy && recording == nil {
          idle()
          show(status.title)
        }
      }
    }
    func shortcuts() {
      var events = [
        EventTypeSpec(
          eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
        EventTypeSpec(
          eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
      ]
      InstallEventHandler(
        GetApplicationEventTarget(),
        { _, event, ptr in
          let c = Unmanaged<Controller>.fromOpaque(ptr!).takeUnretainedValue()
          if GetEventKind(event) == kEventHotKeyPressed {
            c.start("space")
          } else {
            c.stop("space")
          }
          return noErr
        }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), nil)
      RegisterEventHotKey(
        UInt32(kVK_Space), UInt32(controlKey | optionKey),
        EventHotKeyID(signature: 0x4C54_5950, id: 1), GetApplicationEventTarget(), 0, &hotkey)
    }
    func fn(_ down: Bool, _ time: Double) {
      guard ready, !busy, activeKey == nil || activeKey == "Fn" else { return }
      switch gesture.handle(down: down, at: time, interval: NSEvent.doubleClickInterval) {
      case .start: start("Fn")
      case .lock: start("Fn", resume: true)
      case .discard: pauseForSecondTap()
      case .finish: stop("Fn")
      case .ignore: break
      }
    }
    private func pauseForSecondTap() {
      guard let recording else { return }
      cancelTimer?.invalidate()
      finishIndicator()
      recording.pauseForLock()
      pausedTap = recording
      self.recording = nil
      activeKey = nil
      idle()
      let delay = FnGesture.lockInterval(NSEvent.doubleClickInterval)
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak recording] in
        guard let self, let recording, self.pausedTap === recording else { return }
        self.clearPausedTap()
      }
    }

    private func clearPausedTap() {
      if let pausedTap { _ = pausedTap.stop() }
      pausedTap = nil
      gesture = FnGesture()
    }

    func start(_ key: String, resume: Bool = false) {
      guard ready, !busy, recording == nil else { return }
      do {
        target = NSWorkspace.shared.frontmostApplication
        let capture: Capture
        if resume, let pausedTap {
          self.pausedTap = nil
          do {
            try pausedTap.resumeLocked()
            capture = pausedTap
          } catch {
            _ = pausedTap.stop()
            capture = Capture()
            try capture.start()
          }
        } else {
          if let pausedTap {
            self.pausedTap = nil
            _ = pausedTap.stop()
          }
          if key != "Fn" { gesture = FnGesture() }
          capture = Capture()
          try capture.start()
        }
        saveCurrent = historyEnabled
        recording = capture
        activeKey = key
        status.title = gesture.locked ? "Locked · Tap Fn to finish" : "Listening…"
        show(status.title, listening: true)
        cancelTimer = Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { [weak self] _ in
          self?.stop(key)
        }
      } catch {
        gesture = FnGesture()
        show("Check microphone input")
      }
    }
    func cancel() {
      clearPausedTap()
      guard let recording else { return }
      cancelTimer?.invalidate()
      finishIndicator()
      _ = recording.stop()
      self.recording = nil
      activeKey = nil
      idle()
    }
    func stop(_ key: String) {
      guard key == activeKey, let recording else { return }
      cancelTimer?.invalidate()
      gesture = FnGesture()
      finishIndicator()
      let chunks = recording.stop()
      let seconds = chunks.reduce(0.0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
      let recorded = Date().addingTimeInterval(-seconds)
      let appName = target?.localizedName ?? "Unknown app"
      self.recording = nil
      activeKey = nil
      busy = true
      status.title = "Transcribing…"
      Task { @MainActor in
        defer {
          busy = false
          idle()
        }
        do {
          let raw = try await recognizer.recognize(chunks)
          if clean && polish && SystemLanguageModel.default.isAvailable && raw.count > 12 {
            status.title = "Editing…"
          }
          let style = DictationStyle(bundleID: target?.bundleIdentifier)
          let text = await transcript(raw, clean: clean, polish: polish, style: style, removeFillers: removeFillers)
          guard !text.isEmpty else {
            show("No speech detected")
            return
          }
          original = raw
          last = text
          // Post the paste first. A copy-only transcript belongs in history too.
          defer {
            if saveCurrent && historyEnabled {
              history.record(date: recorded, app: appName, original: raw, text: text, seconds: seconds)
            }
          }
          guard let target, target.isActive, AXIsProcessTrusted(),
            let source = CGEventSource(stateID: .combinedSessionState)
          else {
            copyLast()
            show("Copied · Press ⌘V")
            return
          }
          let now = ProcessInfo.processInfo.systemUptime
          let previous = previousCharacter() ?? boundary?.recent(target.processIdentifier, now: now)
          guard target.isActive else {
            copyLast()
            show("Copied · Press ⌘V")
            return
          }
          copyText(spaced(text, after: previous))
          boundary = PasteBoundary(pid: target.processIdentifier, end: text.last!, timestamp: now)
          for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: down)
            e?.setIntegerValueField(.eventSourceUserData, value: Controller.pasteMarker)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
          }
        } catch { show(error.localizedDescription) }
      }
    }
    private func setIndicatorFrame(_ frame: NSRect) {
      // Keep the display link alive at zero width without moving the top or bottom.
      let width = max(1, frame.width)
      glass.cornerRadius = min(width, frame.height) / 2
      glass.frame = NSRect(x: frame.midX - width / 2, y: frame.minY,
                           width: width, height: frame.height)
      if !label.isHidden {
        // Reveal the caption only once the full line fits.
        label.alphaValue = max(0, min(1, (width - indicatorSize.width + 11) / 10))
      }
      hud.alphaValue = max(0.02, min(1, frame.width / 8))
    }
    func finishIndicator() {
      let current = token
      var startFrame: NSRect?
      pulse.finish(resize: { [weak self] age in
        guard let self, self.token == current else { return }
        let start = startFrame ?? self.glass.frame
        startFrame = start
        let frame = Indicator.closingFrame(from: start, elapsed: age)
        self.setIndicatorFrame(frame)
      }) { [weak self] in
        guard let self, self.token == current else { return }
        self.stopFollowing()
        self.pulse.stop()
        self.hud.orderOut(nil)
        self.hud.alphaValue = 1
      }
    }
    @objc func copyLast() { copyText(last) }
    @objc func copyOriginal() { copyText(original) }
    func copyText(_ value: String) {
      NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
      NSPasteboard.general.setString(value, forType: .string)
    }
    @objc func toggle() {
      if recording == nil { start("menu") } else if let key = activeKey { stop(key) }
    }
    private let colors: [(String, NSColor)] = [
      ("Mint", .systemMint), ("Ice", NSColor(srgbRed: 0.49, green: 0.82, blue: 1, alpha: 1)),
      ("Lilac", NSColor(srgbRed: 0.77, green: 0.63, blue: 1, alpha: 1)), ("Rose", .systemPink),
      ("Amber", .systemYellow), ("White", .white),
    ]
    @objc func selectDynamic() {
      face.dynamicColor = true
      UserDefaults.standard.removeObject(forKey: "solidIndicator")
    }
    private func setAccent(_ color: NSColor) {
      guard let rgb = color.usingColorSpace(.sRGB) else { return }
      face.dynamicColor = false
      UserDefaults.standard.set(true, forKey: "solidIndicator")
      face.accent = rgb.withAlphaComponent(1)
      UserDefaults.standard.set(
        [Double(rgb.redComponent), Double(rgb.greenComponent), Double(rgb.blueComponent)],
        forKey: "indicatorRGB")
    }
    @objc func selectAccent(_ item: NSMenuItem) { setAccent(colors[item.tag].1) }
    @objc func customAccent(_ panel: NSColorPanel) { setAccent(panel.color) }
    @objc func chooseAccent() {
      let panel = NSColorPanel.shared
      panel.showsAlpha = false
      panel.color = face.accent
      panel.setTarget(self)
      panel.setAction(#selector(customAccent(_:)))
      panel.isContinuous = true
      NSApp.activate()
      panel.makeKeyAndOrderFront(nil)
    }
    private func swatch(_ color: NSColor) -> NSImage {
      NSImage(size: NSSize(width: 14, height: 14), flipped: false) { rect in
        color.setFill()
        NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
        return true
      }
    }
    func addColors(_ menu: NSMenu) {
      let root = menu.addItem(withTitle: "Indicator Color", action: nil, keyEquivalent: "")
      root.image = swatch(face.accent)
      let options = NSMenu()
      root.submenu = options
      let dynamic = options.addItem(withTitle: "Pearl", action: #selector(selectDynamic), keyEquivalent: "")
      dynamic.target = self
      dynamic.state = face.dynamicColor ? .on : .off
      options.addItem(.separator())
      var matched = face.dynamicColor
      for (index, pair) in colors.enumerated() {
        let entry = options.addItem(
          withTitle: pair.0, action: #selector(selectAccent(_:)), keyEquivalent: "")
        entry.tag = index
        entry.target = self
        entry.image = swatch(pair.1)
        if !face.dynamicColor, let a = face.accent.usingColorSpace(.sRGB), let b = pair.1.usingColorSpace(.sRGB),
          abs(a.redComponent - b.redComponent) + abs(a.greenComponent - b.greenComponent)
            + abs(a.blueComponent - b.blueComponent) < 0.005
        {
          entry.state = .on
          matched = true
        }
      }
      options.addItem(.separator())
      let custom = options.addItem(
        withTitle: "Custom…", action: #selector(chooseAccent), keyEquivalent: "")
      custom.target = self
      custom.state = matched ? .off : .on
    }
    @objc func toggleFillers() { UserDefaults.standard.set(removeFillers, forKey: "keepHesitations") }
    @objc func toggleClean() { UserDefaults.standard.set(clean, forKey: "verbatim") }
    @objc func togglePolish() { UserDefaults.standard.set(!polish, forKey: "polish") }
    @objc func privacy() {
      let pane = ready ? "Accessibility" : "Microphone"
      NSWorkspace.shared.open(
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane)!)
    }
  }
  extension Controller: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
      menu.removeAllItems()
      menu.autoenablesItems = false
      func add(_ name: String, _ action: Selector, _ enabled: Bool = true, _ checked: Bool = false)
      {
        let entry = menu.addItem(withTitle: name, action: action, keyEquivalent: "")
        entry.target = self
        entry.isEnabled = enabled
        entry.state = checked ? .on : .off
      }
      menu.addItem(status)
      status.isEnabled = false
      add(
        recording == nil ? "Start dictation" : "Finish dictation", #selector(toggle), ready && !busy
      )
      add("Copy last transcript", #selector(copyLast), !last.isEmpty)
      add("Copy original wording", #selector(copyOriginal), !original.isEmpty)
      menu.addItem(.separator())
      add(history.error == nil ? "History & Analytics…" : "History & Analytics…  ⚠︎",
          #selector(showHistory))
      add("Save Dictation History", #selector(toggleHistory), true, historyEnabled)
      menu.addItem(.separator())
      add("Follow Cursor", #selector(toggleFollow), true, followsPointer)
      addColors(menu)
      add("Remove ums and uhs", #selector(toggleFillers), !clean, clean || removeFillers)
      add("Clean up speech", #selector(toggleClean), true, clean)
      let available = SystemLanguageModel.default.isAvailable
      add(
        available ? "Polish with Apple Intelligence" : "Apple Intelligence unavailable",
        #selector(togglePolish), clean && available, clean && polish && available)
      if tap == nil {
        add(
          ready ? "Allow Accessibility for Fn and paste…" : "Microphone settings…",
          #selector(privacy))
      }
      menu.addItem(.separator())
      menu.addItem(
        withTitle: "Quit LocalType", action: #selector(NSApplication.terminate(_:)),
        keyEquivalent: "q"
      ).target = NSApp
    }
  }
  let app = NSApplication.shared
  let controller = Controller()
  app.delegate = controller
  app.setActivationPolicy(.accessory)
  app.run()

#endif
