import Foundation
import SQLite3

enum ConcertPosterError: LocalizedError {
    case image, missing, store, selection, catalog

    var errorDescription: String? {
        switch self {
        case .image: return "Choose a still JPEG or PNG up to 20 MiB and 100 megapixels."
        case .missing: return "This show no longer has a saved poster."
        case .store: return "The concert poster library could not be read or changed."
        case .selection: return "Choose the poster files again to continue."
        case .catalog: return "This show or recording is no longer in the catalog."
        }
    }
}

struct ConcertPosterItem {
    let showId: Int
    let filename: String
    let sourceId: Int?

    var fields: [String: Any] {
        var value: [String: Any] = ["showId": showId, "filename": filename]
        value["sourceId"] = sourceId
        return value
    }
}

// Access from one serial queue. SQLite commits each poster and its preference together.
// Listing the wall selects only metadata; images are read as individual tiles appear.
final class ConcertPosterStore {
    static let maxImageBytes = 768 * 1024
    private let directory: URL
    private var connection: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(directory: URL) { self.directory = directory }
    deinit { sqlite3_close(connection) }

    static func thumbnail(at url: URL) throws -> Data {
        guard url.isFileURL, ["jpg", "jpeg", "png"].contains(url.pathExtension.lowercased()) else { throw ConcertPosterError.image }
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true,
              let size = info.fileSize, (1...20 * 1024 * 1024).contains(size) else { throw ConcertPosterError.image }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let data = try handle.read(upToCount: 20 * 1024 * 1024 + 1), data.count == size,
              (data.starts(with: [0xff, 0xd8, 0xff]) || data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10])),
              let image = try? StudioArtworkStore.thumbnail(data, maxPixelSize: 960, maxBytes: maxImageBytes) else { throw ConcertPosterError.image }
        return image
    }

    private func database() throws -> OpaquePointer {
        if let db = connection { return db }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("posters.sqlite").path
        var handle: OpaquePointer?
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK,
              let db = handle else { sqlite3_close(handle); throw ConcertPosterError.store }
        do {
            sqlite3_busy_timeout(db, 3000)
            var version: OpaquePointer?
            guard sqlite3_prepare_v2(db, "PRAGMA user_version", -1, &version, nil) == SQLITE_OK else { throw ConcertPosterError.store }
            let schema = sqlite3_step(version) == SQLITE_ROW ? sqlite3_column_int(version, 0) : -1
            sqlite3_finalize(version)
            guard schema == 0 || schema == 1 else { throw ConcertPosterError.store }
            if schema == 0 {
                let sql = """
                    BEGIN IMMEDIATE;
                    CREATE TABLE IF NOT EXISTS posters (showId INTEGER PRIMARY KEY, filename TEXT NOT NULL, sourceId INTEGER, image BLOB NOT NULL);
                    PRAGMA user_version=1;
                    COMMIT;
                    """
                guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw ConcertPosterError.store }
            }
        } catch {
            sqlite3_close(db)
            throw error
        }
        connection = db
        return db
    }

    private func statement<T>(_ sql: String, showId: Int? = nil, _ operation: (OpaquePointer) throws -> T) throws -> T {
        let db = try database()
        var raw: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &raw, nil) == SQLITE_OK, let query = raw else { throw ConcertPosterError.store }
        defer { sqlite3_finalize(query) }
        if let id = showId {
            guard id > 0, sqlite3_bind_int64(query, 1, Int64(id)) == SQLITE_OK else { throw ConcertPosterError.catalog }
        }
        return try operation(query)
    }

    private func item(_ query: OpaquePointer) throws -> ConcertPosterItem {
        guard let name = sqlite3_column_text(query, 1) else { throw ConcertPosterError.store }
        return ConcertPosterItem(showId: Int(sqlite3_column_int64(query, 0)), filename: String(cString: name),
            sourceId: sqlite3_column_type(query, 2) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(query, 2)))
    }

    func list() throws -> [ConcertPosterItem] {
        try statement("SELECT showId,filename,sourceId FROM posters ORDER BY showId") { query in
            var items = [ConcertPosterItem]()
            var state = sqlite3_step(query)
            while state == SQLITE_ROW {
                items.append(try item(query))
                state = sqlite3_step(query)
            }
            guard state == SQLITE_DONE else { throw ConcertPosterError.store }
            return items
        }
    }

    private func metadata(_ id: Int) throws -> ConcertPosterItem {
        try statement("SELECT showId,filename,sourceId FROM posters WHERE showId=?1", showId: id) { query in
            let result = sqlite3_step(query)
            guard result == SQLITE_ROW else { throw result == SQLITE_DONE ? ConcertPosterError.missing : ConcertPosterError.store }
            return try item(query)
        }
    }

    func image(_ id: Int) throws -> Data {
        try statement("SELECT image FROM posters WHERE showId=?1", showId: id) { query in
            let result = sqlite3_step(query)
            guard result == SQLITE_ROW else { throw result == SQLITE_DONE ? ConcertPosterError.missing : ConcertPosterError.store }
            let bytes = Int(sqlite3_column_bytes(query, 0))
            guard (1...Self.maxImageBytes).contains(bytes), let start = sqlite3_column_blob(query, 0) else { throw ConcertPosterError.store }
            return Data(bytes: start, count: bytes)
        }
    }

    func save(_ id: Int, filename: String, sourceId: Int?, image: Data) throws -> ConcertPosterItem {
        guard (1...Self.maxImageBytes).contains(image.count), !filename.isEmpty else { throw ConcertPosterError.image }
        let sql = """
            INSERT INTO posters (showId,filename,sourceId,image) VALUES (?1,?2,?3,?4)
            ON CONFLICT(showId) DO UPDATE SET filename=excluded.filename, sourceId=COALESCE(excluded.sourceId,posters.sourceId), image=excluded.image
            """
        try statement(sql, showId: id) { query in
            if let sourceId = sourceId { sqlite3_bind_int64(query, 3, Int64(sourceId)) }
            guard sqlite3_bind_text(query, 2, filename, -1, transient) == SQLITE_OK,
                  image.withUnsafeBytes({ sqlite3_bind_blob(query, 4, $0.baseAddress, Int32(image.count), transient) }) == SQLITE_OK,
                  sqlite3_step(query) == SQLITE_DONE else { throw ConcertPosterError.store }
        }
        return try metadata(id)
    }

    func prefer(_ id: Int, sourceId: Int?) throws -> ConcertPosterItem {
        try statement("UPDATE posters SET sourceId=?2 WHERE showId=?1", showId: id) { query in
            if let sourceId = sourceId { sqlite3_bind_int64(query, 2, Int64(sourceId)) }
            guard sqlite3_step(query) == SQLITE_DONE else { throw ConcertPosterError.store }
        }
        return try metadata(id)
    }

    func remove(_ id: Int) throws {
        try statement("DELETE FROM posters WHERE showId=?1", showId: id) { query in
            guard sqlite3_step(query) == SQLITE_DONE else { throw ConcertPosterError.store }
        }
    }
}
