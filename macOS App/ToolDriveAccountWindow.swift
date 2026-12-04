import AppKit
import WebKit

/// The official site owns authentication and votes. Its browser has no native message handlers.
final class ToolDriveAccountWindow: NSObject, WKNavigationDelegate, NSWindowDelegate {
    private let web = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
    private let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 650),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    private let status = NSTextField(wrappingLabelWithString: "")
    private var target: CatalogSourceContext?
    private var lookup: Task<Void, Never>?
    private var navigation: WKNavigation?

    override init() {
        super.init()
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.title = "Tool Drive Project · tooldriveproject.net"
        panel.minSize = NSSize(width: 480, height: 400)
        panel.center()
        web.navigationDelegate = self
        web.allowsMagnification = true
        let retry = NSButton(title: "Reopen page", target: self, action: #selector(reopen))
        let account = NSButton(title: "Account", target: self, action: #selector(openAccount))
        let controls = NSStackView(views: [status, retry, account])
        controls.orientation = .horizontal
        controls.edgeInsets = NSEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        status.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let content = NSView()
        for subview in [controls, web] as [NSView] {
            subview.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(subview)
        }
        panel.contentView = content
        NSLayoutConstraint.activate([
            controls.topAnchor.constraint(equalTo: content.topAnchor),
            controls.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            controls.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            web.topAnchor.constraint(equalTo: controls.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            web.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])
    }

    func show(recording: CatalogSourceContext?) {
        target = recording
        panel.makeKeyAndOrderFront(nil)
        reopen()
    }

    @objc private func openAccount() {
        // Retain the selected tape so Reopen page can return to it after login.
        lookup?.cancel()
        lookup = nil
        web.stopLoading()
        web.isHidden = false
        status.stringValue = "Tool Drive Project account"
        navigation = web.load(URLRequest(url: ToolDriveRatingPage.accountURL))
    }

    @objc private func reopen() {
        guard let source = target else { openAccount(); return }
        lookup?.cancel()
        navigation = nil
        web.stopLoading()
        web.isHidden = true
        status.stringValue = "Finding " + source.displayContext + "…"
        lookup = Task { @MainActor [weak self] in
            do {
                let url = try await ToolDriveRatingPage.resolve(showID: source.showID, sourceID: source.sourceID)
                guard !Task.isCancelled, let self = self else { return }
                self.status.stringValue = source.displayContext
                self.web.isHidden = false
                self.navigation = self.web.load(URLRequest(url: url))
            } catch {
                guard !Task.isCancelled, let self = self else { return }
                self.status.stringValue = "Couldn’t open this recording. " + error.localizedDescription
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        lookup?.cancel()
        lookup = nil
        navigation = nil
        web.stopLoading()
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "tooldriveproject.net", url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else { decisionHandler(.cancel); return }
        if action.targetFrame == nil {
            decisionHandler(.cancel)
            navigation = webView.load(action.request)
        } else { decisionHandler(.allow) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation failed: WKNavigation!, withError error: Error) {
        guard failed === navigation, (error as NSError).code != NSURLErrorCancelled else { return }
        web.isHidden = true
        status.stringValue = "Couldn’t reach tooldriveproject.net. Choose Reopen page to try again."
    }
}
