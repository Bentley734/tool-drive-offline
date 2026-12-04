import Foundation

@MainActor
private final class FakeReviewService: ToolDriveReviewTransport {
    var readReply = reply("ready", 7, "Old review", "A")
    var postReply = reply("saved", 9, "Great taper", "A")
    var writes = [(Int, Int, Int, String, String)]()
    var delayRead = false
    private var pendingRead: CheckedContinuation<ToolDriveReviewReply, Never>?

    func read(showID: Int, sourceID: Int) async throws -> ToolDriveReviewReply {
        if delayRead {
            delayRead = false
            return await withCheckedContinuation { pendingRead = $0 }
        }
        return readReply
    }

    func submit(showID: Int, sourceID: Int, rating: Int, text: String, account: String) async throws -> ToolDriveReviewReply {
        writes.append((showID, sourceID, rating, text, account))
        return postReply
    }

    func resumeRead() { pendingRead?.resume(returning: reply("ready", 1, "Obsolete", "A")); pendingRead = nil }
    func cancel() {}
}

private func reply(_ status: String, _ rating: Int? = nil, _ text: String? = nil, _ account: String? = nil) -> ToolDriveReviewReply {
    ToolDriveReviewReply(status: status, rating: rating, text: text, message: nil, accountID: account)
}

@main
private struct ReviewEditorTests {
    @MainActor static func until(_ test: () -> Bool) async {
        for _ in 0..<1000 {
            if test() { return }
            await Task.yield()
        }
        fatalError("Timed out waiting for review state")
    }

    @MainActor static func main() async {
        let service = FakeReviewService()
        let editor = ToolDriveReviewEditor(session: service)
        editor.open(showID: 10, sourceID: 2)
        await until { editor.phase == .ready }
        precondition(editor.rating == 7 && editor.text == "Old review" && !editor.canPublish)
        editor.rating = 10
        editor.text = "  "
        precondition(!editor.canPublish)
        editor.rating = 9
        editor.text = " Great taper "
        precondition(editor.canPublish)
        editor.publish()
        editor.publish()
        editor.open(showID: 99, sourceID: 1)
        await until { editor.phase == .saved }
        precondition(service.writes.count == 1 && service.writes[0].0 == 10 && service.writes[0].1 == 2)
        precondition(service.writes[0].4 == "A" && !editor.canPublish && editor.text == "Great taper")

        editor.text = "A new edit"
        service.postReply = reply("signedOut")
        editor.publish()
        await until { editor.phase == .signedOut }
        precondition(editor.text == "A new edit" && !editor.canPublish)
        editor.suspend()
        service.readReply = reply("ready", 9, "Great taper", "A")
        editor.open(showID: 10, sourceID: 2)
        await until { editor.phase == .ready }
        precondition(editor.text == "A new edit" && editor.canPublish)

        // Other sources have separate drafts. Ignore a previous source's late completion.
        service.delayRead = true
        editor.open(showID: 10, sourceID: 3)
        await until { !service.delayRead }
        editor.open(showID: 10, sourceID: 2)
        await until { editor.phase == .ready }
        service.resumeRead()
        await Task.yield()
        precondition(editor.text == "A new edit" && editor.rating == 9)

        // An unknown write cannot be repeated until a fresh read. A matching read confirms it.
        editor.text = "  A new edit  "
        service.postReply = reply("unknown")
        editor.publish()
        await until { editor.phase == .unknown }
        precondition(!editor.canPublish && editor.text == "  A new edit  ")
        editor.publish()
        precondition(service.writes.count == 3)
        service.readReply = reply("ready", 9, "A new edit", "A")
        editor.reload()
        await until { editor.phase == .saved }
        precondition(!editor.canPublish && editor.text == "A new edit" && service.writes.count == 3)

        // A draft from account A cannot overwrite account B's prior review.
        editor.text = "Private unfinished draft"
        editor.suspend()
        service.readReply = reply("ready", nil, nil, "B")
        editor.open(showID: 10, sourceID: 2)
        await until { editor.phase == .ready }
        precondition(editor.text.isEmpty && editor.rating == 0 && !editor.canPublish)
        print("Tool Drive review prefills, validation, drafts, auth, double-submit and uncertain writes passed")
    }
}
