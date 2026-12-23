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
        for gap in [0.035, 0.19, 0.39, 0.56, 0.64] {
          g = FnGesture()
          precondition(event(true, 0) == .start && event(true, 0.01) == .ignore)
          precondition(event(false, 0.29) == .discard && event(false, 0.30) == .ignore)
          precondition(event(true, 0.29 + gap) == .lock && event(false, 0.35 + gap) == .ignore)
          precondition(g.locked && event(true, 2) == .finish && event(false, 2.1) == .ignore)
        }
        precondition(event(true, 3) == .start && event(false, 3.08) == .discard)
        precondition(event(true, 4) == .start && !g.locked && event(false, 4.5) == .finish)
        precondition(FnGesture.transition(type: .keyDown, key: 63, flags: []) == true)
        precondition(FnGesture.transition(type: .keyUp, key: 63, flags: []) == false)
        precondition(FnGesture.transition(type: .flagsChanged, key: 63, flags: .maskSecondaryFn) == true)
        precondition(FnGesture.transition(type: .keyDown, key: 123, flags: .maskSecondaryFn) == nil)
        g = FnGesture()
        precondition(event(true, 0) == .start && event(false, 0.38) == .discard)
        precondition(event(true, 0.94) == .lock && event(false, 1.02) == .ignore && g.locked)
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
    private let fnMonitor = FnMonitor()
    var hotkey: EventHotKeyRef?
    var recording: Capture? {
      didSet { fnMonitor.setRecording(recording != nil) }
    }
    private var pausedTap: Capture?
    private var pendingPill: DispatchWorkItem?
    var activeKey: String?
    var target: NSRunningApplication?
    var ready = false
    private let dictations = DictationBuffer()
    var boundary: PasteBoundary?
    private var lastPasteAt = -Double.infinity
    private var finishingBeforeQuit = false
    private let history = MainActor.assumeIsolated { HistoryWindow() }
    private var saveCurrent = false
    private var startedAt = Date()
    private var historyEnabled: Bool { !UserDefaults.standard.bool(forKey: "pauseHistory") }

    @MainActor @objc func showHistory() { history.present() }
    @MainActor @objc func toggleHistory() {
      UserDefaults.standard.set(historyEnabled, forKey: "pauseHistory")
      historySettingChanged(historyEnabled)
    }
    @MainActor private func historySettingChanged(_ enabled: Bool) {
      if !enabled {
        saveCurrent = false
        dictations.disableSaving()
        history.forgetPendingWrites()
      }
    }
    var token = 0
    var cancelTimer: Timer?
    var permissionTimer: Timer?
    var polish: Bool { UserDefaults.standard.bool(forKey: "polish") }
    var removeFillers: Bool { !UserDefaults.standard.bool(forKey: "keepHesitations") }
    var clean: Bool { !UserDefaults.standard.bool(forKey: "verbatim") }
    @MainActor private func restoreHistory() {
      history.savingChanged = { [weak self] enabled in self?.historySettingChanged(enabled) }
      history.didClear = { [weak self] in
        self?.dictations.disableSaving()
        self?.dictations.discardRetries()
      }
      if historyEnabled, let latest = history.latest() { dictations.remember(latest) }
    }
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
        restoreHistory()
        do {
          try await recognizer.prepare()
          guard await AVCaptureDevice.requestAccess(for: .audio) else {
            status.title = "Allow Microphone, then relaunch"
            show(status.title)
            return
          }
          ready = true
          setupFn()
          if !fnMonitor.installed {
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
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
      guard dictations.processing else { return .terminateNow }
      finishingBeforeQuit = true
      return .terminateLater
    }
    private func displayLock(_ locked: Bool) {
      item.button?.image = NSImage(systemSymbolName: locked ? "lock.fill" : "waveform",
        accessibilityDescription: locked ? "LocalType locked" : "LocalType")
    }
    func idle() {
      guard recording == nil else { return }
      displayLock(false)
      if dictations.processing { status.title = "Transcribing…" }
      else { status.title = fnMonitor.installed ? "Hold Fn · Double-tap to lock" : "Hold ⌃⌥Space · Copy only" }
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
      guard !fnMonitor.installed, AXIsProcessTrusted() else { return }
      fnMonitor.onEvent = { [weak self] input, time in
        guard let self else { return }
        switch input {
        case .fn(let down): self.fn(down, time)
        case .pointer: self.boundary = nil
        case .key(let escape):
          self.boundary = nil
          if self.pausedTap != nil { self.clearPausedTap() }
          else if escape { self.cancel() }
          else if self.activeKey == "Fn" && !self.gesture.locked {
            self.stop("Fn", delivery: .recoverOnly)
          }
        case .pass, .globe: break
        }
      }
      fnMonitor.onInterruption = { [weak self] in self?.interrupted() }
      fnMonitor.install()
      guard fnMonitor.installed else { return }
      NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(wakeFn),
        name: NSWorkspace.didWakeNotification, object: nil)
      permissionTimer?.invalidate()
      if !dictations.processing && recording == nil {
        idle()
        show(status.title)
      }
    }
    @objc private func wakeFn(_ notification: Notification) {
      interrupted()
      fnMonitor.reenable()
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
      guard ready, activeKey == nil || activeKey == "Fn" else { return }
      let seconds = down ? 0 : (recording?.recordedSeconds ?? 0)
      switch gesture.handle(down: down, at: time, interval: NSEvent.doubleClickInterval,
                            capturedSeconds: seconds) {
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
      // Bridge the gap visually, while pausing the mic immediately. A normal
      // hold still contracts on key-up without waiting for a possible tap.
      recording.pauseForLock()
      let close = DispatchWorkItem { [weak self, weak recording] in
        guard let self, let recording, self.pausedTap === recording else { return }
        self.pendingPill = nil
        self.finishIndicator()
      }
      pendingPill = close
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: close)
      pausedTap = recording
      self.recording = nil
      activeKey = nil
      idle()
      let delay = FnGesture.lockInterval(NSEvent.doubleClickInterval)
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak recording] in
        guard let self, let recording, self.pausedTap === recording else { return }
        // Expiring hardware must not erase a timely press queued behind main-thread work.
        self.pausedTap = nil
        _ = recording.stop()
      }
    }

    private func clearPausedTap() {
      if let pendingPill {
        pendingPill.cancel()
        self.pendingPill = nil
        finishIndicator()
      }
      if let pausedTap { _ = pausedTap.stop() }
      pausedTap = nil
      gesture = FnGesture()
    }

    func start(_ key: String, resume: Bool = false) {
      guard ready, !finishingBeforeQuit, recording == nil else { return }
      do {
        startedAt = Date()
        target = NSWorkspace.shared.frontmostApplication
        let continuePill = resume && pendingPill != nil && pausedTap != nil
        pendingPill?.cancel()
        pendingPill = nil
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
        displayLock(gesture.locked)
        status.title = gesture.locked ? "Locked · Tap Fn to finish" : "Listening…"
        if continuePill && capture === pulse.source {
          face.locked = true
          pulse.setAccessibilityLabel(status.title)
        } else {
          show(status.title, listening: true)
        }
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
    private func interrupted() {
      if let key = activeKey { stop(key, delivery: .saveOnly) }
      else { clearPausedTap() }
    }

    func stop(_ key: String, delivery: Take.Delivery = .paste) {
      guard key == activeKey, let recording else { return }
      cancelTimer?.invalidate()
      gesture = FnGesture()
      finishIndicator()
      let chunks = recording.stop()
      let seconds = chunks.reduce(0.0) { $0 + Double($1.frameLength) / $1.format.sampleRate }
      let take = Take(date: startedAt, target: target,
        app: target?.localizedName ?? "Unknown app", chunks: chunks, seconds: seconds,
        clean: clean, polish: polish, removeFillers: removeFillers,
        save: saveCurrent && historyEnabled, delivery: delivery)
      self.recording = nil
      activeKey = nil
      target = nil
      if delivery == .recoverOnly {
        // A real Fn shortcut should never paste or enter history. For a longer
        // recording interrupted by typing, leave explicit recovery available.
        idle()
        if seconds >= FnGesture.tapLimit {
          dictations.retainForRetry(take)
          notice("Interrupted · Recover in menu")
        }
        return
      }
      guard !chunks.isEmpty else {
        idle()
        notice("No microphone audio")
        return
      }
      submit(take)
    }

    private func notice(_ message: String) {
      if recording == nil && pausedTap == nil { show(message) }
    }

    private func submit(_ take: Take) {
      let startWorker = dictations.enqueue(take)
      idle()
      if startWorker {
        Task { @MainActor in await self.processDictations() }
      }
    }

    @MainActor private func processDictations() async {
      while let input = dictations.pending.first {
        do {
          let raw = try await recognizer.recognize(input.chunks, retry: input.delivery == .copy)
          if recording == nil && input.clean && input.polish
              && SystemLanguageModel.default.isAvailable && raw.count > 12 {
            status.title = "Editing…"
          }
          let style = DictationStyle(bundleID: input.target?.bundleIdentifier)
          let text = await transcript(raw, clean: input.clean, polish: input.polish,
                                      style: style, removeFillers: input.removeFillers)
          // Read the current saving permission after recognition and before commit.
          let take = dictations.pending[0]
          if raw.isEmpty {
            dictations.retainForRetry(take)
            notice("No speech · Retry in menu")
          } else if text.isEmpty {
            notice("Only filler words detected")
          } else {
            let item = Transcript(date: take.date, app: take.app, original: raw,
                                  text: text, seconds: take.seconds)
            dictations.remember(item)
            // Commit before any Accessibility call or clipboard operation.
            let saved = !take.save || !historyEnabled || history.record(item)
            switch take.delivery {
            case .paste: await deliver(text, to: take.target)
            case .copy:
              if copyText(text) { notice("Recovered · Copied") }
            case .saveOnly:
              notice("Interrupted · Use Copy last")
            case .recoverOnly: break
            }
            if !saved { notice("History failed · Retry in menu") }
          }
        } catch {
          let take = dictations.pending[0]
          dictations.retainForRetry(take)
          notice("Transcription failed · Retry in menu")
        }
        _ = dictations.finish()
        idle()
      }
      if finishingBeforeQuit { NSApp.reply(toApplicationShouldTerminate: true) }
    }

    @MainActor private func deliver(_ text: String, to target: NSRunningApplication?) async {
      // Give the previous target a chance to read the clipboard on rapid dictations.
      let remaining = 0.15 - (ProcessInfo.processInfo.systemUptime - lastPasteAt)
      if remaining > 0 { try? await Task.sleep(for: .seconds(remaining)) }
      guard let target, target.isActive, AXIsProcessTrusted(),
        let source = CGEventSource(stateID: .combinedSessionState)
      else {
        if copyText(text) { notice("Copied · Press ⌘V") }
        return
      }
      let now = ProcessInfo.processInfo.systemUptime
      let previous = previousCharacter() ?? boundary?.recent(target.processIdentifier, now: now)
      guard target.isActive else {
        if copyText(text) { notice("Copied · Press ⌘V") }
        return
      }
      guard copyText(spaced(text, after: previous)) else { return }
      boundary = PasteBoundary(pid: target.processIdentifier, end: text.last!, timestamp: now)
      for down in [true, false] {
        let e = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: down)
        e?.setIntegerValueField(.eventSourceUserData, value: FnMonitor.pasteMarker)
        e?.flags = .maskCommand
        e?.post(tap: .cghidEventTap)
      }
      lastPasteAt = ProcessInfo.processInfo.systemUptime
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
    @objc func copyLast() {
      if !dictations.processing, let item = dictations.latest { copyText(item.text) }
    }
    @objc func copyOriginal() {
      if !dictations.processing, let item = dictations.latest { copyText(item.original) }
    }
    @objc private func retryTake(_ sender: NSMenuItem) {
      guard let id = sender.representedObject as? UUID, let take = dictations.retry(id) else {
        notice("Recording expired")
        return
      }
      submit(take)
    }
    @objc private func discardTake() { dictations.discardRetries() }
    @MainActor @objc private func retryHistory() {
      history.retryWrites()
      notice(history.unsaved.isEmpty ? "Saved to History" : "Couldn’t save to History")
    }
    @discardableResult
    func copyText(_ value: String) -> Bool {
      NSPasteboard.general.prepareForNewContents(with: .currentHostOnly)
      guard NSPasteboard.general.setString(value, forType: .string) else {
        notice("Clipboard busy · Use Copy last")
        return false
      }
      return true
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
        recording == nil ? "Start dictation" : "Finish dictation", #selector(toggle), ready
      )
      let canCopy = dictations.latest != nil && !dictations.processing
      let previous = (dictations.retryable.first?.date ?? .distantPast) > (dictations.latest?.date ?? .distantPast)
      add(previous ? "Copy previous transcript" : "Copy last transcript", #selector(copyLast), canCopy)
      add("Copy original wording", #selector(copyOriginal), canCopy)
      for take in dictations.retryable {
        let stamp = take.date.formatted(date: .omitted, time: .standard)
        add("Retry and copy · \(stamp) · \(Int(ceil(take.seconds)))s", #selector(retryTake(_:)),
            recording == nil && !dictations.processing)
        menu.items.last?.representedObject = take.id
      }
      if !dictations.retryable.isEmpty {
        add("Discard unsaved recordings", #selector(discardTake))
      }
      menu.addItem(.separator())
      if !history.unsaved.isEmpty { add("Retry saving to History", #selector(retryHistory)) }
      add(history.error == nil && history.unsaved.isEmpty ? "History & Analytics…" : "History & Analytics…  ⚠︎",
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
      if !fnMonitor.installed {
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
