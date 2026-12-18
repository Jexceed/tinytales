import Foundation
import SQLite3

struct StoryWrite {
    var before: Story?
    var after: Story
}

final class LocalStore {
    private var database: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private(set) var revision = 0
    // A targeted deletion must not invalidate unrelated active conversations.
    // In-flight tools still cannot write a deleted story back in this process.
    private var deletedStoryIDs: Set<String> = []
    let url: URL
    init(url: URL? = nil) throws {
        self.url = url ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("com.jexceed.tinytales/tinytales.sqlite")
        try FileManager.default.createDirectory(at: self.url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard sqlite3_open(self.url.path, &database) == SQLITE_OK else { throw PartnerError.message("小屋的数据暂时打不开。") }
        try execute("PRAGMA journal_mode=WAL; PRAGMA secure_delete=ON; CREATE TABLE IF NOT EXISTS memories (id TEXT PRIMARY KEY, json TEXT NOT NULL); CREATE TABLE IF NOT EXISTS stories (id TEXT PRIMARY KEY, json TEXT NOT NULL); CREATE TABLE IF NOT EXISTS settings (id TEXT PRIMARY KEY, json TEXT NOT NULL); CREATE TABLE IF NOT EXISTS usage (id TEXT PRIMARY KEY, json TEXT NOT NULL);")
        try execute("CREATE TABLE IF NOT EXISTS conversations (id TEXT PRIMARY KEY, json TEXT NOT NULL, messages TEXT NOT NULL)")
        try execute("CREATE TABLE IF NOT EXISTS book_progress (id TEXT PRIMARY KEY, json TEXT NOT NULL)")
        try execute("CREATE TABLE IF NOT EXISTS course_progress (id TEXT PRIMARY KEY, json TEXT NOT NULL)")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: self.url.path)
    }
    deinit { sqlite3_close(database) }
    private func execute(_ sql: String) throws {
        guard sqlite3_exec(database, sql, nil, nil, nil) == SQLITE_OK else { throw PartnerError.message("本机数据没有保存成功，请再试一次。") }
    }
    private func write<T: Encodable>(_ table: String, id: String, value: T) throws {
        guard ["memories", "stories", "settings", "usage", "book_progress", "course_progress"].contains(table) else { throw PartnerError.message("无法保存这类数据。") }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "INSERT INTO \(table) VALUES (?,?) ON CONFLICT(id) DO UPDATE SET json=excluded.json", -1, &statement, nil) == SQLITE_OK else { throw PartnerError.message("本机数据暂时无法写入。") }
        defer { sqlite3_finalize(statement) }
        let json = String(data: try JSONEncoder().encode(value), encoding: .utf8)!
        sqlite3_bind_text(statement, 1, id, -1, transient); sqlite3_bind_text(statement, 2, json, -1, transient)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw PartnerError.message("本机数据没有保存成功。") }
    }
    private func read<T: Decodable>(_ table: String, as: T.Type) throws -> [T] {
        guard ["memories", "stories", "settings", "usage", "conversations", "book_progress", "course_progress"].contains(table) else { return [] }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT json FROM \(table)", -1, &statement, nil) == SQLITE_OK else { throw PartnerError.message("本机数据暂时无法读取。") }
        defer { sqlite3_finalize(statement) }
        var result: [T] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let c = sqlite3_column_text(statement, 0), let data = String(cString: c).data(using: .utf8) { result.append(try JSONDecoder().decode(T.self, from: data)) }
        }
        return result
    }
    func memories() throws -> [Memory] { try read("memories", as: Memory.self).sorted { $0.createdAt > $1.createdAt } }
    func conversations() throws -> [SavedConversation] { try read("conversations", as:SavedConversation.self) }
    func messages(in id: String) throws -> [ChatMessage] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT messages FROM conversations WHERE id=?", -1, &statement, nil) == SQLITE_OK else { throw PartnerError.message("这段对话暂时打不开。") }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, id, -1, transient)
        let step = sqlite3_step(statement)
        if step == SQLITE_DONE { return [] }
        guard step == SQLITE_ROW, let json = sqlite3_column_text(statement, 0) else { throw PartnerError.message("这段对话暂时打不开。") }
        return try JSONDecoder().decode([ChatMessage].self, from:Data(String(cString:json).utf8))
    }
    func saveConversation(_ record: SavedConversation, messages: [ChatMessage]) throws {
        var statement: OpaquePointer?
        let sql = "INSERT INTO conversations (id,json,messages) VALUES (?,?,?) ON CONFLICT(id) DO UPDATE SET json=excluded.json,messages=excluded.messages"
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { throw PartnerError.message("这段对话暂时无法保存。") }
        defer { sqlite3_finalize(statement) }
        let encoder = JSONEncoder()
        sqlite3_bind_text(statement, 1, record.id, -1, transient)
        sqlite3_bind_text(statement, 2, String(decoding:try encoder.encode(record),as:UTF8.self), -1, transient)
        sqlite3_bind_text(statement, 3, String(decoding:try encoder.encode(messages),as:UTF8.self), -1, transient)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw PartnerError.message("这段对话暂时无法保存。") }
    }
    func stories() throws -> [Story] { try read("stories", as: Story.self).sorted { $0.updatedAt == $1.updatedAt ? $0.id < $1.id : $0.updatedAt > $1.updatedAt } }
    func bookProgress() throws -> [PictureBookProgress] { try read("book_progress", as: PictureBookProgress.self) }
    func saveBookProgress(_ progress: PictureBookProgress) throws { try write("book_progress", id: progress.bookID, value: progress) }
    func courseProgress() throws -> [PowerUpProgress] { try read("course_progress", as: PowerUpProgress.self) }
    func saveCourseProgress(_ progress: PowerUpProgress) throws { try write("course_progress", id: progress.progressKey, value: progress) }
    func settings() throws -> PartnerSettings { try read("settings", as: PartnerSettings.self).first ?? PartnerSettings() }
    func setSettings(_ settings: PartnerSettings) throws {
        let old = try self.settings()
        try write("settings", id: "main", value: settings)
        if old.memoryEnabled != settings.memoryEnabled || old.english != settings.english { revision += 1 }
    }
    enum MemorySlot: String { case available, duplicate = "already_recorded", full = "memory_full" }
    func memorySlot(for memory: Memory, including staged: [Memory] = []) throws -> MemorySlot {
        let existing = try memories() + staged
        let text = memory.text.trimmingCharacters(in:.whitespacesAndNewlines)
        if existing.contains(where: { $0.id != memory.id && $0.text.trimmingCharacters(in:.whitespacesAndNewlines) == text }) { return .duplicate }
        if existing.count >= 60 && !existing.contains(where: { $0.id == memory.id }) { return .full }
        return .available
    }
    @discardableResult func remember(_ memory: Memory, skipIfFull: Bool = false) throws -> Bool {
        guard Safety.mayRemember(memory.text), Safety.mayRemember(memory.evidence), ["interest", "word", "english"].contains(memory.kind), ["pending", "approved"].contains(memory.status) else { throw PartnerError.message("请只保存非隐私的兴趣与词汇，不保存身份信息或能力判断。") }
        switch try memorySlot(for: memory) {
        case .duplicate: return false
        case .full:
            if skipIfFull { return false }
            throw PartnerError.message("记忆小花园已经满了，请先整理一下。")
        case .available:
            try write("memories", id: memory.id, value: memory)
            return true
        }
    }
    func editMemory(_ proposed: Memory) throws {
        let text = proposed.text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else { throw PartnerError.message("记忆内容不能为空。") }
        var memory = proposed
        let prior = try memories().first { $0.id == memory.id }
        // Older records can have padding. Approving or re-saving one keeps its stored wording.
        if let prior, prior.text.trimmingCharacters(in:.whitespacesAndNewlines) == text { memory.text = prior.text }
        else { memory.text = text }
        if prior == memory { return }
        guard try remember(memory) else { throw PartnerError.message("小花园里已经有这条记忆了。") }
        let isSimpleApproval = prior?.status == "pending" && memory.status == "approved" && prior?.text == memory.text && prior?.kind == memory.kind
        if !isSimpleApproval { revision += 1 }
    }
    @discardableResult func saveStory(_ story: Story) throws -> StoryWrite {
        guard !deletedStoryIDs.contains(story.id) else { throw PartnerError.message("这个故事已删除，请开始新的对话。") }
        guard !story.title.isEmpty, story.title.count <= 35, !story.summary.isEmpty, story.summary.count <= 5000, !Safety.isPrivate(story.title + story.summary), !Safety.isRisk(story.title + story.summary) else { throw PartnerError.message("故事摘要中有不适合保存的内容。") }
        let before = try stories().first { $0.id == story.id }
        try write("stories", id: story.id, value: story)
        for s in try stories().dropFirst(20) { try delete("stories", id: s.id, invalidate: false, removingArtwork:false) }
        return StoryWrite(before:before, after:story)
    }
    func undoStoryWrites(_ writes: [String:StoryWrite]) throws {
        guard !writes.isEmpty else { return }
        try transaction {
            for (id,change) in writes {
                guard try stories().first(where:{ $0.id == id }) == change.after else { continue }
                if let prior = change.before { try write("stories", id:id, value:prior) }
                else { try delete("stories", id:id, invalidate:false, removingArtwork:false) }
            }
        }
    }
    func delete(_ table: String, id: String, invalidate: Bool = true, removingArtwork: Bool = true) throws {
        guard ["memories", "stories"].contains(table) else { return }
        var statement: OpaquePointer?; sqlite3_prepare_v2(database, "DELETE FROM \(table) WHERE id=?", -1, &statement, nil)
        defer { sqlite3_finalize(statement) }; sqlite3_bind_text(statement, 1, id, -1, transient)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw PartnerError.message("删除没有完成，请再试一次。") }
        if table == "stories" && removingArtwork { ArtworkArchive.clear(storyID:id) }
        if invalidate { revision += 1 }
    }
    func deleteMemory(id: String) throws {
        guard let existing = try memories().first(where: { $0.id == id }) else { return }
        try delete("memories", id:id, invalidate:existing.status == "approved")
    }
    func removeTranscript(_ id: String) throws {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "DELETE FROM conversations WHERE id=?", -1, &statement, nil) == SQLITE_OK else { throw PartnerError.message("对话记录暂时无法删除。") }
        defer { sqlite3_finalize(statement) }
        sqlite3_bind_text(statement, 1, id, -1, transient)
        guard sqlite3_step(statement) == SQLITE_DONE else { throw PartnerError.message("对话记录暂时无法删除。") }
    }
    func deleteConversationStories(_ ids: Set<String>, conversationID: String? = nil, artworkIDs: Set<String> = [],
                                  preservingArtworkIDs: Set<String> = []) throws {
        try transaction {
            if let conversationID { try removeTranscript(conversationID) }
            for id in ids.sorted() {
                var statement: OpaquePointer?
                guard sqlite3_prepare_v2(database,"DELETE FROM stories WHERE id=?",-1,&statement,nil) == SQLITE_OK else { throw PartnerError.message("删除没有完成，请再试一次。") }
                defer { sqlite3_finalize(statement) }
                sqlite3_bind_text(statement,1,id,-1,transient)
                guard sqlite3_step(statement) == SQLITE_DONE else { throw PartnerError.message("删除没有完成，请再试一次。") }
            }
        }
        deletedStoryIDs.formUnion(ids)
        ArtworkArchive.remove(keepingIDs:preservingArtworkIDs) { art in
            if artworkIDs.contains(art.id) { return true }
            if let owner = art.conversationID { return owner == conversationID }
            return ids.contains(art.storyID)
        }
    }
    func clear() throws {
        try transaction { try execute("DELETE FROM memories; DELETE FROM stories; DELETE FROM conversations; DELETE FROM book_progress; DELETE FROM course_progress") }
        ArtworkArchive.clear()
        revision += 1
        try? execute("PRAGMA wal_checkpoint(TRUNCATE); VACUUM;")
    }
    func transaction(_ block: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do { try block(); try execute("COMMIT") } catch { try? execute("ROLLBACK"); throw error }
    }
    struct Usage: Codable { var day: String; var operations = 0; var inputTokens = 0; var outputTokens = 0 }
    func usage() throws -> Usage {
        let formatter = DateFormatter(); formatter.timeZone = .current; formatter.dateFormat = "yyyy-MM-dd"
        let day = formatter.string(from: Date())
        return try read("usage", as: Usage.self).first(where: { $0.day == day }) ?? Usage(day: day)
    }
    func recordCloudOperation() throws {
        var u = try usage()
        u.operations += 1; try write("usage", id: "current", value: u)
    }
    func account(input: Int, output: Int) throws { var u = try usage(); u.inputTokens += input; u.outputTokens += output; try write("usage", id: "current", value: u) }
    func export() throws -> Data {
        struct Export: Encodable { var memories: [Memory]; var stories: [Story]; var settings: PartnerSettings }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Export(memories: memories(), stories: stories(), settings: settings()))
    }
}
