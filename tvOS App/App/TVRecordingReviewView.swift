import SwiftUI

@MainActor
final class TVToolDriveAccount: ObservableObject {
    let service = TVReviewService { showID, sourceID in
        _ = try await ToolDriveRatingPage.resolve(showID: showID, sourceID: sourceID)
    }
    @Published private(set) var user: TVReviewIdentity?
    @Published private(set) var checked = false
    @Published private(set) var busy = false
    @Published private(set) var message = ""

    func refresh() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            let identity = try await service.identity()
            try Task.checkCancellation()
            user = identity
            checked = true
            message = ""
        } catch {
            if !Task.isCancelled { message = error.localizedDescription }
        }
    }

    func login(_ username: String, _ password: String) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do {
            user = try await service.login(username: username.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
            checked = true
            message = ""
        } catch { message = error.localizedDescription }
    }

    func logout() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        do { try await service.logout(); message = "Signed out." }
        catch { message = "Signed out on this Apple TV. The server could not confirm sign-out." }
        user = nil
        checked = true
    }

    func publish(showID: Int, sourceID: Int, username: String,
                 initial: TVRecordingReview, edited: TVRecordingReview) async throws {
        guard !busy else { throw TVReviewFailure.rejected("busy") }
        busy = true
        defer { busy = false }
        try await service.publish(showID: showID, sourceID: sourceID, username: username, initial: initial, edited: edited)
    }

    func handle(_ error: Error) async {
        switch error {
        case TVReviewFailure.rejected("not_logged_in"):
            user = nil
            checked = true
            message = "Your session expired. Sign in to continue."
        case TVReviewFailure.changedUser, TVReviewFailure.setup, TVReviewFailure.rejected("display_name_not_set_yet"):
            await refresh()
        default: break
        }
    }
}

struct TVToolDriveAccountView: View {
    @EnvironmentObject private var account: TVToolDriveAccount
    @State private var username = ""
    @State private var password = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Tool Drive Project").font(.title.bold())
                if let user = account.user {
                    Text("Signed in as " + user.label)
                    if user.needsSetup {
                        Text("Choose your display name on Tool Drive Project before posting a review.")
                        NavigationLink("Set up account on your phone") {
                            TVWebLinkView(url: ToolDriveRatingPage.accountURL, title: "Set up your account",
                                          detail: "Sign in on your phone and choose your display name, then check your account here.")
                        }
                        Button("Check account") { Task { await account.refresh() } }
                    }
                    Button("Sign out") { Task { await account.logout() } }
                } else if account.checked {
                    TextField("Username", text: $username)
                        .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("Password", text: $password).textContentType(.password)
                    Button("Sign in") {
                        let entry = password
                        password = ""
                        Task { await account.login(username, entry) }
                    }
                    .disabled(username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                } else if !account.busy {
                    Button("Check account") { Task { await account.refresh() } }
                }
                if account.busy { ProgressView() }
                if !account.message.isEmpty { Text(account.message).font(.callout) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(account.busy)
            .padding(48)
            .frame(maxWidth: 1050, alignment: .leading)
        }
        .task { await account.refresh() }
    }
}

struct TVRecordingReviewView: View {
    let show: Concert
    let source: RecordingSource
    @EnvironmentObject private var account: TVToolDriveAccount
    @State private var initial: TVRecordingReview?
    @State private var draft = TVRecordingReview()
    @State private var draftOwner: String?
    @State private var busy = false
    @State private var conflict = false
    @State private var message = ""

    var body: some View {
        Group {
            if let user = account.user, !user.needsSetup {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        Text("Rate & review").font(.title.bold())
                        Text([show.date, show.venue, source.version, source.taper].filter { !$0.isEmpty }.joined(separator: " · "))
                        Text("Posting as " + user.label).font(.callout).foregroundStyle(.secondary)
                        if draftOwner == user.username, initial != nil {
                            Picker("Your rating", selection: $draft.rating) {
                                Text("Choose a rating").tag(0)
                                ForEach(1...10, id: \.self) { Text("\($0) / 10").tag($0) }
                            }
                            TextField("Write your review", text: $draft.text, axis: .vertical)
                                .lineLimit(2...6).accessibilityLabel("Your review")
                            if conflict {
                                Button("Replace draft with saved review") {
                                    Task { await load(for: user, replaceDraft: true) }
                                }
                            } else {
                                Button(initial?.text.isEmpty == false ? "Update review" : "Publish review") {
                                    guard !busy else { return }
                                    busy = true
                                    Task { await submit(for: user) }
                                }.disabled(!draft.canPublish || draft.trimmed == initial?.trimmed)
                            }
                        } else if !busy {
                            Button("Load saved review") { Task { await load(for: user, replaceDraft: false) } }
                        }
                        if busy { ProgressView() }
                        if !message.isEmpty { Text(message).font(.callout) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy)
                    .padding(48)
                    .frame(maxWidth: 1250, alignment: .leading)
                }
                .task(id: user.username) { await load(for: user, replaceDraft: false) }
            } else {
                TVToolDriveAccountView()
            }
        }
    }

    private func load(for user: TVReviewIdentity, replaceDraft: Bool) async {
        guard !busy else { return }
        let keepDraft = !replaceDraft && draftOwner == user.username && initial != nil
        busy = true
        defer { busy = false }
        if !keepDraft {
            draftOwner = user.username
            initial = nil
            draft = TVRecordingReview()
        }
        do {
            let saved = try await account.service.load(showID: show.id, sourceID: source.id, username: user.username)
            try Task.checkCancellation()
            guard account.user?.username == user.username else { return }
            if keepDraft, let initial, saved != initial, draft.trimmed != saved.trimmed {
                conflict = true
                message = TVReviewFailure.changed.localizedDescription
            } else {
                if !keepDraft { draft = saved }
                initial = saved
                conflict = false
                message = ""
            }
        } catch {
            if !Task.isCancelled {
                message = error.localizedDescription
                await account.handle(error)
            }
        }
    }

    private func submit(for user: TVReviewIdentity) async {
        defer { busy = false }
        guard let initial, draftOwner == user.username, account.user?.username == user.username else { return }
        let submitted = draft.trimmed
        do {
            try await account.publish(showID: show.id, sourceID: source.id, username: user.username,
                                              initial: initial, edited: submitted)
            guard account.user?.username == user.username else { return }
            self.initial = submitted
            draft = submitted
            message = "Your review was saved on Tool Drive Project."
        } catch {
            if case TVReviewFailure.changed = error { conflict = true }
            message = error.localizedDescription
            await account.handle(error)
        }
    }
}
