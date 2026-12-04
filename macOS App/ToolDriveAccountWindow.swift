import AppKit
import SwiftUI
import WebKit

@MainActor
private final class MacRecordingReview: ObservableObject {
    let session = ToolDriveReviewSession()
    lazy var editor = ToolDriveReviewEditor(session: session)
    @Published var target: CatalogSourceContext?
    @Published var showsAccount = false
    private(set) var signingIn = false
    private var loginCheck: Task<Void, Never>?

    func show(_ recording: CatalogSourceContext?) {
        guard !editor.isPosting else { return }
        if let recording {
            target = recording
            showEditor()
        } else {
            showAccount()
        }
    }

    func showAccount(signIn: Bool = false) {
        guard !editor.isPosting else { return }
        loginCheck?.cancel()
        editor.suspend()
        showsAccount = true
        signingIn = signIn
        session.openAccount(signIn: signIn)
        if signIn && target != nil {
            loginCheck = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(nanoseconds: 1_000_000_000) } catch { return }
                    guard let self else { return }
                    if await self.session.hasSignedInAccount(), !Task.isCancelled {
                        self.showEditor()
                        return
                    }
                }
            }
        }
    }

    func showEditor() {
        guard let target else { return }
        loginCheck?.cancel()
        showsAccount = false
        editor.open(showID: target.showID, sourceID: target.sourceID)
    }

    func close() {
        loginCheck?.cancel()
        editor.suspend()
        target = nil
    }
}

@MainActor
final class ToolDriveAccountWindow: NSObject, NSWindowDelegate {
    private let model = MacRecordingReview()
    private let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 490),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)

    override init() {
        super.init()
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.title = "Tool Drive Project"
        panel.minSize = NSSize(width: 480, height: 360)
        panel.contentView = NSHostingView(rootView: MacReviewPanel(model: model, editor: model.editor, session: model.session))
        panel.center()
    }

    func show(recording: CatalogSourceContext?) {
        model.show(recording)
        panel.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !model.editor.isPosting }

    func windowWillClose(_ notification: Notification) { model.close() }
}

private struct MacAccountBrowser: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

private struct MacReviewPanel: View {
    @ObservedObject var model: MacRecordingReview
    @ObservedObject var editor: ToolDriveReviewEditor
    @ObservedObject var session: ToolDriveReviewSession

    var body: some View {
        if model.showsAccount {
            VStack(spacing: 0) {
                HStack {
                    Text(session.navigationError ?? "tooldriveproject.net")
                        .font(.callout).foregroundColor(.secondary)
                    Spacer()
                    if session.navigationError != nil {
                        Button("Retry") { model.showAccount(signIn: model.signingIn) }
                    }
                    if model.target != nil {
                        Button("Return to review") { model.showEditor() }
                    }
                }.padding(12)
                Divider()
                MacAccountBrowser(webView: session.webView)
            }
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Rate and review").font(.title2.weight(.semibold))
                if let source = model.target {
                    Text(source.displayContext).font(.headline)
                    let taper = source.taper.trimmingCharacters(in: .whitespacesAndNewlines)
                    let details = [taper.isEmpty || taper.lowercased() == "unknown" ? nil : taper, "Recording #\(source.sourceID)"]
                    Text(details.compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundColor(.secondary)
                }
                Picker("Your rating", selection: $editor.rating) {
                    Text("Choose…").tag(0)
                    ForEach(1...10, id: \.self) { score in Text("\(score) / 10").tag(score) }
                }.frame(maxWidth: 200).disabled(editor.isPosting)
                Text("Your review").font(.headline)
                TextEditor(text: $editor.text)
                    .font(.body)
                    .accessibilityLabel("Your review")
                    .frame(minHeight: 70)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Color.secondary.opacity(0.35)))
                    .disabled(editor.isPosting)
                if !editor.message.isEmpty {
                    Text(editor.message).font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                HStack {
                    if editor.phase == .signedOut {
                        Button("Sign in to Tool Drive") { model.showAccount(signIn: true) }
                    } else {
                        Button("Account") { model.showAccount() }.disabled(editor.isPosting)
                    }
                    if editor.phase == .error || editor.phase == .unknown {
                        Button("Check review") { editor.reload() }
                    }
                    Spacer()
                    Button("Publish review") { editor.publish() }
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(!editor.canPublish)
                }
            }.padding(20)
        }
    }
}
