import Foundation
import SQLite3

struct DictationEntry: Identifiable {
  let id: Int64
  let date: Date
  let app: String
  let original: String
  let text: String
  let seconds: Double
  let words: Int
}

// One connection owned by the menu-bar app. Use a separate folder from speech model assets.
final class HistoryStore {
  static var directory: URL {
    URL.applicationSupportDirectory.appendingPathComponent("LocalType", isDirectory: true)
  }
  let file: URL
  private var database: OpaquePointer?
  private enum Failure: Error { case database }
  private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

  init(directory: URL = HistoryStore.directory) throws {
    let fm = FileManager.default
    try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                           attributes: [.posixPermissions: 0o700])
    file = directory.appendingPathComponent("History.sqlite")
    if !fm.fileExists(atPath: file.path) {
      guard fm.createFile(atPath: file.path, contents: nil, attributes: [.posixPermissions: 0o600])
      else { throw Failure.database }
    }
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    guard sqlite3_open_v2(file.path, &database, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK
    else { throw Failure.database }
    sqlite3_busy_timeout(database, 300)
    try execute("""
      PRAGMA secure_delete=ON;
      PRAGMA temp_store=MEMORY;
      CREATE TABLE IF NOT EXISTS history (
        id INTEGER PRIMARY KEY AUTOINCREMENT, recorded REAL NOT NULL, app TEXT NOT NULL,
        original TEXT NOT NULL, transcript TEXT NOT NULL, seconds REAL NOT NULL, words INTEGER NOT NULL
      );
      """)
  }

  deinit { sqlite3_close(database) }

  private func execute(_ sql: String) throws {
    guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw Failure.database }
  }

  private func prepare(_ sql: String) throws -> OpaquePointer {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK, let statement
    else { throw Failure.database }
    return statement
  }

  func save(date: Date, app: String, original: String, text: String, seconds: Double) throws {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    let s = try prepare("""
      INSERT INTO history (recorded, app, original, transcript, seconds, words)
      VALUES (?, ?, ?, ?, ?, ?)
      """)
    defer { sqlite3_finalize(s) }
    let count = text.split(whereSeparator: { $0.isWhitespace }).count
    guard sqlite3_bind_double(s, 1, date.timeIntervalSince1970) == SQLITE_OK,
      sqlite3_bind_text(s, 2, app, -1, transient) == SQLITE_OK,
      sqlite3_bind_text(s, 3, original, -1, transient) == SQLITE_OK,
      sqlite3_bind_text(s, 4, text, -1, transient) == SQLITE_OK,
      sqlite3_bind_double(s, 5, seconds) == SQLITE_OK,
      sqlite3_bind_int64(s, 6, Int64(count)) == SQLITE_OK,
      sqlite3_step(s) == SQLITE_DONE else { throw Failure.database }
  }

  // A retry can insert an older recording after a newer one.
  func latest() throws -> DictationEntry? { try read(latestOnly: true).first }
  func entries() throws -> [DictationEntry] { try read(latestOnly: false) }

  private func read(latestOnly: Bool) throws -> [DictationEntry] {
    let s = try prepare("""
      SELECT id, recorded, app, original, transcript, seconds, words FROM history
      ORDER BY recorded DESC, id DESC
      """ + (latestOnly ? " LIMIT 1" : ""))
    defer { sqlite3_finalize(s) }
    var rows: [DictationEntry] = []
    while true {
      switch sqlite3_step(s) {
      case SQLITE_DONE: return rows
      case SQLITE_ROW:
        rows.append(DictationEntry(id: sqlite3_column_int64(s, 0),
          date: Date(timeIntervalSince1970: sqlite3_column_double(s, 1)),
          app: String(cString: sqlite3_column_text(s, 2)),
          original: String(cString: sqlite3_column_text(s, 3)),
          text: String(cString: sqlite3_column_text(s, 4)),
          seconds: sqlite3_column_double(s, 5), words: Int(sqlite3_column_int64(s, 6))))
      default: throw Failure.database
      }
    }
  }

  func remove(_ id: Int64) throws {
    let s = try prepare("DELETE FROM history WHERE id = ?")
    defer { sqlite3_finalize(s) }
    guard sqlite3_bind_int64(s, 1, id) == SQLITE_OK, sqlite3_step(s) == SQLITE_DONE
    else { throw Failure.database }
  }

  func clear() throws { try execute("DELETE FROM history") }
}
