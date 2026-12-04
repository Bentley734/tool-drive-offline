import Combine
import Foundation
import WebKit

struct ToolDriveReviewReply {
    let status: String
    let rating: Int?
    let text: String?
    let message: String?
    let accountID: String?
}

/// The recording editor and the site's login use the same first-party browser session.
/// No cookies, login fields, or general-purpose messages are passed to the app.
@MainActor
final class ToolDriveReviewSession: NSObject, ObservableObject, WKNavigationDelegate {
    let webView: WKWebView
    @Published private(set) var navigationError: String?

    private struct Selection: Equatable { let showID, sourceID: Int }
    private var readySelection: Selection?
    private var readyAccount: String?
    private var generation = UUID()
    private var posting = false
    private var documentLoaded = false
    private var navigation: WKNavigation?
    private var waitingForDocument: CheckedContinuation<Void, Error>?
    private var navigationTimeout: Task<Void, Never>?
    private var showLoginOnLoad = false

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init()
        webView.navigationDelegate = self
    }

    static func isOfficial(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme?.lowercased() == "https" && url.host?.lowercased() == "tooldriveproject.net"
            && url.user == nil && url.password == nil && (url.port == nil || url.port == 443)
    }

    func openAccount(signIn: Bool = false) {
        guard !posting else { return }
        cancel()
        showLoginOnLoad = signIn
        documentLoaded = false
        navigationError = nil
        navigation = webView.load(URLRequest(url: ToolDriveRatingPage.accountURL, timeoutInterval: 25))
    }

    // Only used while the user is in the sign-in sheet. Tool Drive renders these menus
    // after successful login. A false result leaves its form / display-name step visible.
    func hasSignedInAccount() async -> Bool {
        guard documentLoaded, Self.isOfficial(webView.url) else { return false }
        let script = """
        return Boolean(document.querySelector('#nav-auth-slot #user-menu, #mobile-nav-auth-slot #mnav-account')) &&
            !document.querySelector('#auth-modal-overlay.open, #displayname-modal-overlay.open, #displayname-confirm-overlay.open');
        """
        return (try? await evaluate(script, arguments: [:], world: .defaultClient)) as? Bool == true
    }

    func read(showID: Int, sourceID: Int) async throws -> ToolDriveReviewReply {
        guard !posting else { throw UpdateError("Wait for the current submission to finish.") }
        cancelRead()
        let stamp = generation
        _ = try await ToolDriveRatingPage.resolve(showID: showID, sourceID: sourceID)
        try check(stamp)
        if !documentLoaded || !Self.isOfficial(webView.url) {
            try await loadDocument(ToolDriveRatingPage.accountURL)
            try check(stamp)
        }
        let reply = try await run(["action": "read", "showId": showID, "sourceId": sourceID])
        try check(stamp)
        if reply.status == "ready", let account = reply.accountID, !account.isEmpty {
            readySelection = Selection(showID: showID, sourceID: sourceID)
            readyAccount = account
        }
        return reply
    }

    func submit(showID: Int, sourceID: Int, rating: Int, text: String, account: String) async throws -> ToolDriveReviewReply {
        guard !posting, readySelection == Selection(showID: showID, sourceID: sourceID),
              readyAccount == account, !account.isEmpty, documentLoaded, Self.isOfficial(webView.url) else {
            throw UpdateError("Check your saved review before submitting.")
        }
        guard (1...10).contains(rating), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw UpdateError("Choose a rating and write a review.")
        }
        posting = true
        defer { posting = false }
        let reply: ToolDriveReviewReply
        do {
            reply = try await run(["action": "submit", "showId": showID, "sourceId": sourceID,
                                   "rating": rating, "review": text, "account": account])
        } catch {
            reply = ToolDriveReviewReply(status: "unknown", rating: nil, text: nil,
                message: "The submission could not be confirmed. Check your saved review before trying again.", accountID: nil)
        }
        if reply.status != "saved" {
            readySelection = nil
            readyAccount = nil
        }
        return reply
    }

    private func evaluate(_ script: String, arguments: [String: Any], world: WKContentWorld) async throws -> Any {
        try await withCheckedThrowingContinuation { continuation in
            webView.callAsyncJavaScript(script, arguments: arguments, in: nil, in: world) { result in
                continuation.resume(with: result)
            }
        }
    }

    private func run(_ request: [String: Any]) async throws -> ToolDriveReviewReply {
        guard documentLoaded, Self.isOfficial(webView.url),
              let resource = Bundle.main.url(forResource: "tool-drive-review", withExtension: "js") else {
            throw UpdateError("The Tool Drive review service is unavailable.")
        }
        let script = try String(contentsOf: resource, encoding: .utf8)
        let value = try await evaluate(script, arguments: ["request": request], world: .defaultClient)
        guard let data = value as? [String: Any], let state = data["state"] as? String,
              ["ready", "signedOut", "saved", "error", "unknown"].contains(state) else {
            throw UpdateError("Tool Drive returned an unexpected review response.")
        }
        return ToolDriveReviewReply(status: state, rating: data["rating"] as? Int, text: data["review"] as? String,
                                    message: data["message"] as? String, accountID: data["account"] as? String)
    }

    func cancel() {
        guard !posting else { return }
        cancelRead()
        webView.stopLoading()
        showLoginOnLoad = false
    }

    private func cancelRead() {
        generation = UUID()
        readySelection = nil
        readyAccount = nil
        if waitingForDocument != nil {
            navigation = nil
            webView.stopLoading()
            finishLoading(.failure(CancellationError()))
        }
    }

    private func check(_ stamp: UUID) throws {
        guard stamp == generation, !Task.isCancelled else { throw CancellationError() }
    }

    private func loadDocument(_ url: URL) async throws {
        navigationError = nil
        showLoginOnLoad = false
        documentLoaded = false
        try await withCheckedThrowingContinuation { continuation in
            waitingForDocument = continuation
            navigation = webView.load(URLRequest(url: url, timeoutInterval: 25))
            navigationTimeout = Task { [weak self] in
                do { try await Task.sleep(nanoseconds: 30_000_000_000) } catch { return }
                guard let self, self.waitingForDocument != nil else { return }
                self.navigation = nil
                self.webView.stopLoading()
                self.finishLoading(.failure(UpdateError("Tool Drive timed out. Check your connection and try again.")))
            }
        }
    }

    private func finishLoading(_ result: Result<Void, Error>) {
        navigationTimeout?.cancel()
        navigationTimeout = nil
        let continuation = waitingForDocument
        waitingForDocument = nil
        continuation?.resume(with: result)
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard Self.isOfficial(action.request.url) else { decisionHandler(.cancel); return }
        if action.targetFrame == nil {
            decisionHandler(.cancel)
            if !posting { navigation = webView.load(action.request) }
        } else { decisionHandler(.allow) }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(Self.isOfficial(response.response.url) && response.canShowMIMEType ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation started: WKNavigation!) {
        documentLoaded = false
        navigationError = nil
        if waitingForDocument == nil { navigation = started }
    }

    func webView(_ webView: WKWebView, didFinish finished: WKNavigation!) {
        guard finished === navigation else { return }
        guard Self.isOfficial(webView.url) else { failed(finished); return }
        documentLoaded = true
        finishLoading(.success(()))
        if showLoginOnLoad {
            showLoginOnLoad = false
            // Activate the site's own login control and let the site handle its form.
            let script = """
            if (!document.querySelector('#nav-auth-slot #user-menu, #mobile-nav-auth-slot #mnav-account, #displayname-modal-overlay.open')) {
                document.querySelector('#nav-auth-slot a[onclick*="login"]')?.click();
            }
            """
            webView.evaluateJavaScript(script, in: nil, in: .defaultClient, completionHandler: nil)
        }
    }

    private func failed(_ failed: WKNavigation?) {
        guard failed === navigation else { return }
        documentLoaded = false
        let message = "Couldn’t connect to Tool Drive. Check your connection and try again."
        navigationError = message
        finishLoading(.failure(UpdateError(message)))
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(navigation)
    }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(navigation)
    }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { failed(navigation) }
}
