import AVFoundation
import AppKit
import SQLite3

let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: folder) }
let now = Date()
let format = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
func makeTake(_ number: Int) -> Take {
  let clip = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000)!
  clip.frameLength = clip.frameCapacity
  return Take(date: now.addingTimeInterval(Double(number)), target: nil, app: "App \(number)",
    chunks: [clip], seconds: 1, clean: false, polish: false, removeFillers: true, save: true,
    delivery: .paste)
}
func makeText(_ take: Take) -> Transcript {
  Transcript(date: take.date, app: take.app, original: "Um, \(take.app)", text: take.app, seconds: take.seconds)
}
let state = DictationBuffer()
let one = makeTake(1), two = makeTake(2)
precondition(state.enqueue(one))
precondition(!state.enqueue(two))
precondition(state.pending.map(\.id) == [one.id, two.id])
precondition(state.finish().id == one.id && state.processing)
state.disableSaving()
let second = state.finish()
precondition(second.id == two.id && !second.save && !state.processing)
print("Independent take settings, ordering and pause during recognition passed")

for n in 1...4 { state.retainForRetry(makeTake(n)) }
precondition(state.retryable.map(\.app) == ["App 4", "App 3", "App 2"])
state.disableSaving()
let failed = state.retryable[1]
let recovered = state.retry(failed.id)!
precondition(!recovered.save && recovered.delivery == .copy && recovered.id == failed.id)
precondition(state.retry(failed.id) == nil)
state.discardRetries()
state.retainForRetry(one, lifetime: 0.01)
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
precondition(state.retryable.isEmpty)
print("Retry order, bound, manual recovery, expiry and discard passed")

try MainActor.assumeIsolated {
  let history = HistoryWindow(directory: folder)
  let store = try HistoryStore(directory: folder)
  let first = makeText(one), latest = makeText(two)
  state.remember(latest)
  state.remember(first)
  precondition(state.latest?.text == latest.text && history.latest() == nil)
  var other: OpaquePointer?
  precondition(sqlite3_open(store.file.path, &other) == SQLITE_OK)
  defer { sqlite3_close(other) }
  precondition(sqlite3_exec(other, "BEGIN EXCLUSIVE", nil, nil, nil) == SQLITE_OK)
  precondition(!history.record(latest) && history.unsaved.count == 1)
  precondition(sqlite3_exec(other, "ROLLBACK", nil, nil, nil) == SQLITE_OK)
  precondition(history.record(first) && history.unsaved.isEmpty)
  history.retryWrites()
  let saved = try store.entries()
  precondition(saved.map(\.text) == [latest.text, first.text])
  let reopened = HistoryWindow(directory: folder)
  precondition(reopened.latest()?.original == latest.original)
  reopened.delete(saved[0])
  precondition(reopened.latest()?.text == first.text)
  reopened.clear()
  precondition(reopened.latest() == nil)
  print("Write failure, retry without duplicates, restore by recording date, delete and clear passed")
}
