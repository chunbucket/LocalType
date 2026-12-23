import AppKit
import AVFoundation

struct Transcript {
  let date: Date
  let app: String
  let original: String
  let text: String
  let seconds: Double
}

// Snapshot the destination and preferences at release. Only one decoder runs
// at once, but a new press can start recording while it works.
struct Take {
  enum Delivery { case paste, copy, saveOnly, recoverOnly }
  let id = UUID()
  let date: Date
  let target: NSRunningApplication?
  let app: String
  let chunks: [AVAudioPCMBuffer]
  let seconds: Double
  let clean: Bool
  let polish: Bool
  let removeFillers: Bool
  var save: Bool
  var delivery: Delivery
}

final class DictationBuffer {
  private(set) var pending: [Take] = []
  private(set) var latest: Transcript?
  private(set) var retryable: [Take] = []
  var processing: Bool { !pending.isEmpty }

  func remember(_ item: Transcript) {
    if let latest, latest.date > item.date { return }
    latest = item
  }

  // A single owner drains the queue. Keeping the head in place while it
  // awaits recognition lets a privacy change affect in-flight work too.
  func enqueue(_ take: Take) -> Bool {
    pending.append(take)
    return pending.count == 1
  }

  func finish() -> Take { pending.removeFirst() }

  // Keep a bounded number of failed clips in RAM. Delayed cleanup captures
  // only an identifier, so discarding the recording releases audio immediately.
  func retainForRetry(_ take: Take, lifetime: TimeInterval = 300) {
    guard !take.chunks.isEmpty else { return }
    let id = take.id
    retryable.removeAll { $0.id == id }
    retryable.append(take)
    retryable.sort { $0.date > $1.date }
    retryable = Array(retryable.prefix(3))
    DispatchQueue.main.asyncAfter(deadline: .now() + lifetime) { [weak self] in
      self?.retryable.removeAll { $0.id == id }
    }
  }

  func discardRetries() { retryable.removeAll() }

  func retry(_ id: UUID) -> Take? {
    guard let index = retryable.firstIndex(where: { $0.id == id }) else { return nil }
    var take = retryable.remove(at: index)
    take.delivery = .copy
    return take
  }

  func disableSaving() {
    for i in pending.indices { pending[i].save = false }
    for i in retryable.indices { retryable[i].save = false }
  }
}
