import Combine
import Foundation

@MainActor
protocol ToolDriveReviewTransport: AnyObject {
    func read(showID: Int, sourceID: Int) async throws -> ToolDriveReviewReply
    func submit(showID: Int, sourceID: Int, rating: Int, text: String, account: String) async throws -> ToolDriveReviewReply
    func cancel()
}

extension ToolDriveReviewSession: ToolDriveReviewTransport {}

@MainActor
final class ToolDriveReviewEditor: ObservableObject {
    enum Phase { case loading, ready, signedOut, posting, saved, error, unknown }

    private struct Recording: Hashable {
        let show: Int
        let source: Int
    }

    private struct Fields: Equatable {
        var rating = 0
        var text = ""
    }

    private struct Draft {
        let account: String?
        let fields: Fields
        let original: Fields
        let uncertain: Bool
    }

    @Published var rating = 0
    @Published var text = ""
    @Published private(set) var phase = Phase.loading
    @Published private(set) var message = ""

    private let session: ToolDriveReviewTransport
    private var recording: Recording?
    private var account: String?
    private var baseline = Fields()
    private var drafts = [Recording: Draft]()
    private var uncertain = false
    private var request: Task<Void, Never>?
    private var generation = UUID()

    init(session: ToolDriveReviewTransport) { self.session = session }

    private var fields: Fields { Fields(rating: rating, text: text) }
    var isPosting: Bool { phase == .posting }
    var canPublish: Bool {
        (phase == .ready || phase == .saved) && account != nil && (1...10).contains(rating) &&
            !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && fields != baseline
    }

    // A scene owns one editor. Keep unpublished work in memory, scoped to recording and account.
    func open(showID: Int, sourceID: Int) {
        guard !isPosting else { return }
        let next = Recording(show: showID, source: sourceID)
        if next != recording {
            suspend()
            recording = next
            let draft = drafts[next]
            account = draft?.account
            uncertain = draft?.uncertain ?? false
            baseline = draft?.original ?? Fields()
            display(draft?.fields ?? Fields())
        }
        reload()
    }

    func reload() {
        guard let recording, !isPosting else { return }
        invalidate()
        let token = generation
        phase = .loading
        message = "Checking your Tool Drive review…"
        request = Task {
            do {
                let reply = try await session.read(showID: recording.show, sourceID: recording.source)
                guard token == generation else { return }
                absorb(reply)
            } catch {
                guard token == generation else { return }
                phase = uncertain ? .unknown : .error
                message = error.localizedDescription
            }
        }
    }

    func publish() {
        guard canPublish, let account, let recording else { return }
        let submitted = fields
        let token = generation
        phase = .posting
        message = "Sending your review…"
        request = Task {
            do {
                let reply = try await session.submit(showID: recording.show, sourceID: recording.source,
                                                     rating: submitted.rating, text: submitted.text, account: account)
                guard token == generation else { return }
                if reply.status == "saved" {
                    baseline = Fields(rating: reply.rating ?? submitted.rating, text: reply.text ?? submitted.text)
                    display(baseline)
                    uncertain = false
                    drafts[recording] = nil
                    phase = .saved
                    message = reply.message ?? "Your review was saved on Tool Drive."
                } else {
                    absorbFailure(reply)
                }
            } catch {
                guard token == generation else { return }
                // A lost reply cannot distinguish a rejected request from a completed write.
                uncertain = true
                phase = .unknown
                message = "The result couldn’t be confirmed. Check your review before trying again."
            }
        }
    }

    func suspend() {
        guard !isPosting else { return }
        if let recording {
            drafts[recording] = fields != baseline || uncertain ?
                Draft(account: account, fields: fields, original: baseline, uncertain: uncertain) : nil
        }
        invalidate()
        recording = nil
        account = nil
        baseline = Fields()
        uncertain = false
        display(Fields())
        phase = .loading
        message = ""
    }

    private func invalidate() {
        generation = UUID()
        request?.cancel()
        request = nil
        session.cancel()
    }

    private func display(_ next: Fields) {
        rating = next.rating
        text = next.text
    }

    private func absorb(_ reply: ToolDriveReviewReply) {
        guard reply.status == "ready" else { absorbFailure(reply); return }
        guard let newAccount = reply.accountID, !newAccount.isEmpty,
              reply.rating.map({ (1...10).contains($0) }) ?? true else {
            phase = .error
            message = "Tool Drive returned an unreadable review. Check again to retry."
            return
        }
        let server = Fields(rating: reply.rating ?? 0, text: reply.text ?? "")
        let previous = fields
        let changedOwner = account != nil && account != newAccount
        let normalized = Fields(rating: previous.rating, text: previous.text.trimmingCharacters(in: .whitespacesAndNewlines))
        let alreadySaved = uncertain && !changedOwner && normalized == server
        if changedOwner || previous == baseline || alreadySaved {
            display(server)
        } else {
            // Retain edits made before reconnecting and refresh fields the user did not edit.
            display(Fields(rating: previous.rating == baseline.rating ? server.rating : previous.rating,
                           text: previous.text == baseline.text ? server.text : previous.text))
        }
        account = newAccount
        baseline = server
        if let recording { drafts[recording] = nil }
        phase = alreadySaved ? .saved : .ready
        if alreadySaved {
            message = "Your review is saved on Tool Drive."
        } else if changedOwner {
            message = "Showing the review for the account you just signed in to."
        } else if uncertain {
            message = "Checked your published review. Review your draft before sending again."
        } else {
            message = reply.message ?? ""
        }
        uncertain = false
    }

    private func absorbFailure(_ reply: ToolDriveReviewReply) {
        switch reply.status {
        case "signedOut":
            phase = .signedOut
            message = reply.message ?? "Sign in to Tool Drive to publish your review."
            if fields == baseline {
                baseline = Fields()
                display(baseline)
            }
        case "unknown":
            uncertain = true
            phase = .unknown
            message = reply.message ?? "The result couldn’t be confirmed. Check your review before trying again."
        default:
            phase = uncertain ? .unknown : .error
            message = reply.message ?? "Couldn’t access this review. Check your connection and try again."
        }
    }
}
