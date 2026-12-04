import SwiftUI
import WebKit

struct ReviewRecording: Identifiable {
    let showID, sourceID: Int
    let show, recording: String
    var id: Int { sourceID }
}

@MainActor
final class MobileReviewWorkspace: ObservableObject {
    lazy var session = ToolDriveReviewSession()
    lazy var editor = ToolDriveReviewEditor(session: session)
}

struct RecordingReviewView: View {
    let target: ReviewRecording
    @ObservedObject var editor: ToolDriveReviewEditor
    @ObservedObject var session: ToolDriveReviewSession
    @Environment(\.dismiss) private var dismiss
    @State private var signingIn = false

    var body: some View {
        NavigationStack {
            Group {
                if signingIn {
                    ToolDriveAccountContent(session: session, signingIn: true, onSignIn: returnToReview)
                } else {
                    Form {
                        Section {
                            Text(target.show).font(.headline)
                            Text(target.recording).foregroundStyle(.secondary)
                        }
                        Section("Your review") {
                            Picker("Rating", selection: $editor.rating) {
                                Text("Choose a rating").tag(0)
                                ForEach(1...10, id: \.self) { value in Text("\(value) / 10").tag(value) }
                            }
                            .accessibilityIdentifier("review.rating")
                            TextField("Write your review", text: $editor.text, axis: .vertical)
                                .lineLimit(4...12)
                                .accessibilityLabel("Written review")
                                .accessibilityIdentifier("review.text")
                        }
                        .disabled(editor.isPosting)
                        Section {
                            if editor.phase == .loading || editor.phase == .posting {
                                HStack { ProgressView(); Text(editor.message) }
                            } else if !editor.message.isEmpty {
                                Text(editor.message)
                            }
                            switch editor.phase {
                            case .signedOut:
                                Button("Sign in to Tool Drive") { signingIn = true }
                            case .error, .unknown:
                                Button("Check saved review") { editor.reload() }
                            default: EmptyView()
                            }
                        }
                    }
                }
            }
            .navigationTitle(signingIn ? "Tool Drive account" : "Rate & review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(signingIn ? "Back to review" : "Done") {
                        if signingIn { returnToReview() } else { dismiss() }
                    }
                    .disabled(editor.isPosting)
                }
                if !signingIn {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Publish") { editor.publish() }.disabled(!editor.canPublish)
                            .accessibilityIdentifier("review.publish")
                    }
                }
            }
        }
        .interactiveDismissDisabled(editor.isPosting)
        .onAppear { editor.open(showID: target.showID, sourceID: target.sourceID) }
        .onDisappear { editor.suspend() }
    }

    private func returnToReview() {
        guard signingIn else { return }
        signingIn = false
        editor.reload()
    }
}

struct ToolDriveAccountSheet: View {
    let session: ToolDriveReviewSession
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ToolDriveAccountContent(session: session, signingIn: false, onSignIn: {})
                .navigationTitle("Tool Drive account")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct ToolDriveAccountContent: View {
    @ObservedObject var session: ToolDriveReviewSession
    let signingIn: Bool
    let onSignIn: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if let message = session.navigationError {
                ContentUnavailableView {
                    Label("Tool Drive unavailable", systemImage: "wifi.exclamationmark")
                } description: { Text(message) } actions: {
                    Button("Try again") { session.openAccount(signIn: signingIn) }
                }
            } else {
                ToolDriveBrowser(webView: session.webView)
            }
        }
        .task {
            session.openAccount(signIn: signingIn)
            guard signingIn else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                if await session.hasSignedInAccount(), !Task.isCancelled {
                    onSignIn()
                    return
                }
            }
        }
    }
}

private struct ToolDriveBrowser: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
