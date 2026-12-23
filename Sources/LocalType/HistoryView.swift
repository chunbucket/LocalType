import SwiftUI
import AppKit

@MainActor
final class HistoryWindow: NSObject, ObservableObject, NSWindowDelegate {
  @Published var query = ""
  @Published var app = ""
  @Published var period = 0
  @Published var confirmClear = false
  @Published var pendingDelete: DictationEntry?
  @Published var copied: Int64?
  @Published var entries: [DictationEntry] = []
  @Published var error: String?
  private var window: NSWindow?
  private var storage: HistoryStore?
  private let directory: URL

  init(directory: URL = HistoryStore.directory) {
    self.directory = directory
    super.init()
  }

  private func store() throws -> HistoryStore {
    if let storage { return storage }
    let db = try HistoryStore(directory: directory)
    storage = db
    return db
  }

  var savingChanged: ((Bool) -> Void)?
  var didClear: (() -> Void)?
  @Published private(set) var unsaved: [Transcript] = []

  func latest() -> Transcript? {
    do {
      guard let row = try store().latest() else { return nil }
      return Transcript(date: row.date, app: row.app, original: row.original,
                        text: row.text, seconds: row.seconds)
    } catch {
      self.error = "Couldn’t read the latest dictation."
      return nil
    }
  }

  @discardableResult
  func record(_ transcript: Transcript) -> Bool {
    unsaved.append(transcript)
    retryWrites()
    return unsaved.isEmpty
  }

  func retryWrites() {
    while let entry = unsaved.first {
      do {
        try store().save(date: entry.date, app: entry.app, original: entry.original,
                         text: entry.text, seconds: entry.seconds)
        unsaved.removeFirst()
      } catch {
        storage = nil
        break
      }
    }
    if window != nil { refresh() }
  }

  func forgetPendingWrites() { unsaved.removeAll() }

  func refresh() {
    do { entries = try store().entries() }
    catch { self.error = "Couldn’t read the history database." }
  }

  func delete(_ entry: DictationEntry) {
    do {
      try store().remove(entry.id)
      entries.removeAll { $0.id == entry.id }
    } catch { self.error = "Couldn’t delete this dictation." }
  }

  func clear() {
    do {
      try store().clear()
      forgetPendingWrites()
      entries.removeAll()
      didClear?()
    } catch { self.error = "Couldn’t clear the history database." }
  }

  func reveal() {
    do { NSWorkspace.shared.activateFileViewerSelecting([try store().file]) }
    catch { self.error = "Couldn’t open the history database." }
  }

  func present() {
    refresh()
    if window == nil {
      let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 620),
        styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
      panel.title = "LocalType History"
      panel.isReleasedWhenClosed = false
      panel.contentView = NSHostingView(rootView: HistoryView(model: self))
      panel.delegate = self
      panel.center()
      window = panel
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }

  func windowWillClose(_ notification: Notification) {
    window = nil
    entries = []
  }
}

private struct HistoryView: View {
  @ObservedObject var model: HistoryWindow
  @AppStorage("pauseHistory") private var paused = false

  private var filtered: [DictationEntry] {
    let calendar = Calendar.current
    let first = calendar.startOfDay(for: Date())
    let cutoff = model.period == 0 ? Date.distantPast : calendar.date(byAdding: .day, value: 1 - model.period, to: first)!
    let term = model.query.trimmingCharacters(in: .whitespacesAndNewlines)
    return model.entries.filter { item in
      item.date >= cutoff && (model.app.isEmpty || model.app == item.app)
        && (term.isEmpty || item.text.localizedStandardContains(term)
          || item.original.localizedStandardContains(term) || item.app.localizedStandardContains(term))
    }
  }

  private func metric(_ name: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(value).font(.title2.weight(.semibold)).monospacedDigit()
      Text(name).font(.callout).foregroundStyle(.secondary)
    }.frame(maxWidth: .infinity, alignment: .leading)
  }

  private func summary(_ rows: [DictationEntry]) -> some View {
    let words = rows.reduce(0) { $0 + $1.words }
    let seconds = rows.reduce(0.0) { $0 + $1.seconds }
    let speed = seconds > 0 ? Int((Double(words) * 60 / seconds).rounded()).formatted() : "—"
    return HStack {
      metric("Dictations", rows.count.formatted())
      metric("Words", words.formatted())
      metric("Recorded", Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow)))
      metric("Words / min", speed)
    }.padding(16).background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 14))
  }

  private func row(_ entry: DictationEntry) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 10) {
        Text(entry.app).fontWeight(.semibold)
        Text(entry.date.formatted(date: .abbreviated, time: .shortened))
        Text("\(entry.words) \(entry.words == 1 ? "word" : "words")")
        Spacer()
        Button {
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(entry.text, forType: .string)
          model.copied = entry.id
          DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if model.copied == entry.id { model.copied = nil }
          }
        } label: { Image(systemName: model.copied == entry.id ? "checkmark" : "doc.on.doc") }
        .help("Copy transcript").accessibilityLabel("Copy transcript")
        Button { model.pendingDelete = entry } label: { Image(systemName: "trash") }
          .help("Delete dictation").accessibilityLabel("Delete dictation")
      }.buttonStyle(.borderless).font(.callout).foregroundStyle(.secondary)
      Text(verbatim: entry.text).textSelection(.enabled).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
      if entry.original != entry.text {
        DisclosureGroup("Original wording") {
          Text(verbatim: entry.original).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
        }.foregroundStyle(.secondary)
      }
    }.padding(.vertical, 14)
  }

  var body: some View {
    let rows = filtered
    VStack(spacing: 14) {
      HStack {
        TextField("Search dictations", text: $model.query).textFieldStyle(.roundedBorder)
        Picker("App", selection: $model.app) {
          Text("All apps").tag("")
          ForEach(Set(model.entries.map(\.app)).union([model.app]).sorted().filter { !$0.isEmpty }, id: \.self) {
            Text($0).tag($0)
          }
        }.labelsHidden().frame(width: 150)
        Picker("Period", selection: $model.period) {
          Text("Today").tag(1)
          Text("Last 7 days").tag(7)
          Text("Last 30 days").tag(30)
          Text("All time").tag(0)
        }.labelsHidden().frame(width: 130)
      }
      summary(rows)
      if !model.unsaved.isEmpty {
        HStack {
          Text("History write failed. \(model.unsaved.count) unsaved in memory until quit.")
            .foregroundStyle(.orange)
          Spacer()
          Button("Retry saving") { model.retryWrites() }
        }
      }
      if let message = model.error {
        HStack { Text(message).foregroundStyle(.orange); Spacer(); Button("Dismiss") { model.error = nil } }
      }
      if rows.isEmpty {
        ContentUnavailableView(model.entries.isEmpty ? "No dictations saved" : "No matches",
          systemImage: "waveform", description: Text(model.entries.isEmpty
            ? (paused ? "Resume saving to keep new dictations." : "Your next dictation will appear here.")
            : "Try another search or change the filters."))
      } else {
        ScrollView {
          LazyVStack(spacing: 0) {
            ForEach(rows) { item in row(item); Divider() }
          }.padding(.horizontal, 3)
        }
      }
      Divider()
      HStack {
        Toggle("Save history", isOn: Binding(get: { !paused }, set: { paused = !$0; model.savingChanged?($0) }))
          .toggleStyle(.switch).controlSize(.small)
        Text(paused ? "Paused" : "Local text only").foregroundStyle(.secondary)
        Spacer()
        Button("Show in Finder") { model.reveal() }
        Button("Clear History…") { model.confirmClear = true }.disabled(model.entries.isEmpty && model.unsaved.isEmpty)
      }
    }
    .padding(20).frame(minWidth: 600, minHeight: 410)
    .alert("Clear all saved dictations?", isPresented: $model.confirmClear) {
      Button("Cancel", role: .cancel) {}
      Button("Clear All", role: .destructive) { model.clear(); model.app = ""; model.query = "" }
    } message: { Text("This deletes every entry, including entries hidden by filters. This can’t be undone.") }
    .alert("Delete this dictation?", isPresented: Binding(get: { model.pendingDelete != nil }, set: { if !$0 { model.pendingDelete = nil } }), presenting: model.pendingDelete) { item in
      Button("Cancel", role: .cancel) {}
      Button("Delete", role: .destructive) { model.delete(item) }
    }
  }
}
