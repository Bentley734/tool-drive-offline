import Foundation

@main
struct ListeningHistoryTests {
    private struct Failure: Error { let message: String }
    private static let now = 1_792_000_000_000

    private static func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw Failure(message: message) }
    }

    private static func payload(id: String = "track-a", seconds: Int = 30, time: Int = now) -> [String: Any] {
        ["id": id, "title": "Forty Six & 2", "context": "1998-08-09 · University of New Orleans",
         "kind": "live", "playedAt": time, "seconds": seconds]
    }

    private static func entry(id: String = "track-a", seconds: Int = 30, time: Int = now) -> ListeningHistoryEntry {
        ListeningHistoryEntry(payload(id: id, seconds: seconds, time: time))!
    }

    static func main() throws {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent("itool-history-tests-" + UUID().uuidString)
        try manager.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: directory) }

        let profile = directory.appendingPathComponent("Profile")
        let file = profile.appendingPathComponent("listening-history.json")
        let store = ListeningHistoryStore(file: file)
        let clean = try store.refresh()
        try check(!clean.enabled && clean.entries.isEmpty, "History starts disabled")
        try check(!manager.fileExists(atPath: profile.path), "Status does not create history files")
        try check(try !store.record(entry(), epoch: clean.epoch), "No record without consent")
        try store.setEnabled(true)
        let enabledEpoch = store.state.epoch
        try check(enabledEpoch != clean.epoch, "Consent change starts a new recording interval")
        try store.setEnabled(true)
        try check(store.state.epoch == enabledEpoch, "Repeated enable keeps the current interval")
        try check(try !store.record(entry(), epoch: clean.epoch), "Disabled interval cannot record")
        try check(try store.record(entry(), epoch: enabledEpoch), "Enabled history records a listen")

        let reopened = ListeningHistoryStore(file: file)
        let persisted = try reopened.refresh()
        try check(persisted.enabled && persisted.epoch == enabledEpoch && persisted.entries == [entry()],
                  "Saved consent and history reopen together")
        var update = payload(seconds: 70, time: now + 100)
        update["title"] = "Replacement"
        update["context"] = "Different context"
        try check(try reopened.record(ListeningHistoryEntry(update)!, epoch: enabledEpoch), "Updates recorded duration")
        try check(reopened.state.entries == [entry(seconds: 70)], "Updates preserve original listen metadata")
        try check(try !reopened.record(entry(), epoch: enabledEpoch), "A delayed sample cannot shorten a listen")

        let destination = directory.appendingPathComponent("Export.json")
        try reopened.export(to: destination)
        let exported = try JSONSerialization.jsonObject(with: Data(contentsOf: destination)) as! [String: Any]
        let rows = exported["entries"] as! [[String: Any]]
        try check(Set(exported.keys) == ["version", "entries"] && rows.count == 1, "Export includes only version and listens")
        try check(Set(rows[0].keys) == ["id", "kind", "title", "context", "playedAt", "seconds"], "Stored metadata is narrowly scoped")
        let permissions = try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? NSNumber
        try check(permissions?.intValue == 0o600, "History is readable only by the current user")
        if (try? reopened.export(to: file)) != nil { throw Failure(message: "Export replaced the profile") }

        try store.setEnabled(false)
        try check(!store.state.enabled && store.state.epoch != enabledEpoch && store.state.entries == [entry(seconds: 70)],
                  "Turning history off keeps the previously saved listens")
        try check(try !reopened.record(entry(id: "track-b"), epoch: enabledEpoch), "Other instances respect opt-out")
        try reopened.setEnabled(true)
        let reenabledEpoch = reopened.state.epoch
        try check(try !store.record(entry(id: "track-b"), epoch: enabledEpoch), "Opting in again rejects the previous interval")
        try check(try store.record(entry(id: "track-b"), epoch: reenabledEpoch), "A fresh interval can record")
        try reopened.clear()
        try check(reopened.state.enabled && reopened.state.entries.isEmpty && reopened.state.epoch != reenabledEpoch,
                  "Clearing history preserves consent and changes the recording interval")
        try check(try !store.record(entry(), epoch: reenabledEpoch), "Pending records cannot re-create cleared history")
        try check(try store.refresh().entries.isEmpty, "Clearing is persisted")

        let suspicious = ["https://example.com/song", "www.example.com/track", "x-plex-token=example",
                          "Bearer example", "/Users/example/track.flac", "../audio.flac", "folder/song.mp3"]
        for metadata in suspicious {
            var candidate = payload()
            candidate["title"] = metadata
            try check(ListeningHistoryEntry(candidate) == nil, "Rejects private metadata")
            candidate = payload()
            candidate["context"] = metadata
            try check(ListeningHistoryEntry(candidate) == nil, "Rejects private context")
        }
        for seconds in [true as Any, 1.5, 0, -2, 86_401] {
            var candidate = payload()
            candidate["seconds"] = seconds
            try check(ListeningHistoryEntry(candidate) == nil, "Rejects non-integer or out-of-range times")
        }

        let beforeRecovery = store.state.epoch
        let invalid = Data("corrupt".utf8)
        try invalid.write(to: file)
        if (try? store.refresh()) != nil { throw Failure(message: "Corrupt data was accepted") }
        try check(store.state.epoch == beforeRecovery, "Unreadable state keeps a valid UI epoch")
        try check(try Data(contentsOf: file) == invalid, "Reading does not overwrite unreadable data")
        try store.clear()
        try check(!store.state.enabled && store.state.entries.isEmpty && store.state.epoch != beforeRecovery,
                  "An explicit clear recovers unreadable history with recording disabled")

        let limited = ListeningHistoryStore(file: nil)
        try limited.setEnabled(true)
        let epoch = limited.state.epoch
        for index in 0...ListeningHistoryStore.maximumEntries {
            _ = try limited.record(entry(id: "bounded-\(index)", time: now + index), epoch: epoch)
        }
        try check(limited.state.entries.count == ListeningHistoryStore.maximumEntries, "Retains at most 2000 listens")
        try check(limited.state.entries.last?.id == "bounded-1", "The oldest listen is pruned first")
        try check(try !limited.record(entry(time: now - 10), epoch: epoch), "A late old entry does not displace newer listens")
        print("macOS listening history tests passed")
    }
}
