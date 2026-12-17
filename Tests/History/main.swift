import Foundation
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at:root) }
let now = Date()
do {
 let db=try HistoryStore(directory:root)
 try db.save(date:now,app:"Messages",original:"",text:"",seconds:0)
 try db.save(date:now,app:"Messages",original:"hey wanna grab some coffee",text:"Want to grab coffee?",seconds:2.4)
 try db.save(date:now,app:"Codex",original:"Keep the shape.\nMake it feel lighter.",text:"Keep the shape.\nMake it feel lighter.",seconds:3.2)
 try db.save(date:now,app:"Notes",original:"It’s a test 🎙",text:"It’s a test 🎙",seconds:2.1)
 let attr=try FileManager.default.attributesOfItem(atPath:db.file.path)
 precondition(attr[.posixPermissions] as? Int == 0o600)
}
let db=try HistoryStore(directory:root)
let items=try db.entries()
precondition(items.count==3 && items[2].words==4 && items[0].text=="It’s a test 🎙" && items[2].original != items[2].text)
try db.remove(items[1].id)
let rest=try db.entries()
precondition(rest.count==2 && rest.last?.id==items[2].id)
try db.clear()
let empty=try db.entries()
precondition(empty.isEmpty)
print("History reopen, original, empty skip, line breaks, Unicode, file permissions, delete and clear passed")
