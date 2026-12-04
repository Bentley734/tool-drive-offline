import Foundation
import Network

// The catalog can be browsed while this one-shot observer waits for a usable path.
// Both clients call its methods on the main thread, where Network delivers its updates.
final class LaunchCatalogRefresh {
    typealias Observe = (@escaping (Bool) -> Void) -> () -> Void

    private let observe: Observe
    private var stopObserving: (() -> Void)?
    private var consumed = false

    init(observe: @escaping Observe = LaunchCatalogRefresh.observeNetwork) {
        self.observe = observe
    }

    private static func observeNetwork(_ notify: @escaping (Bool) -> Void) -> () -> Void {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in notify(path.status == .satisfied) }
        monitor.start(queue: .main)
        return { monitor.cancel() }
    }

    func whenOnline(_ refresh: @escaping () -> Void) {
        guard !consumed, stopObserving == nil else { return }
        let stop = observe { [weak self] online in
            guard online, let self = self, !self.consumed else { return }
            self.cancel()
            refresh()
        }
        if consumed { stop() } else { stopObserving = stop }
    }

    func cancel() {
        consumed = true
        stopObserving?()
        stopObserving = nil
    }

    deinit { stopObserving?() }
}

struct DeviceReleaseNotice: Identifiable, Hashable {
    let version: String
    let url: URL
    var id: String { version }

    static let latestAPI = URL(string: "https://api.github.com/repos/Bentley734/tool-drive-offline/releases/latest")!

    static func available(in data: Data, current: String, package: String) throws -> Self? {
        struct Release: Decodable {
            struct Asset: Decodable { let name, state, browser_download_url: String }
            let draft, prerelease: Bool
            let tag_name, html_url: String
            let assets: [Asset]
        }
        let release = try JSONDecoder().decode(Release.self, from: data)
        let tag = release.tag_name
        let repository = "https://github.com/Bentley734/tool-drive-offline"
        guard !release.draft, !release.prerelease,
              tag.range(of: #"^v?[0-9]+\.[0-9]+\.[0-9]+$"#, options: .regularExpression) != nil,
              release.html_url == repository + "/releases/tag/" + tag,
              let page = URL(string: release.html_url) else { return nil }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard version.compare(current, options: .numeric) == .orderedDescending else { return nil }
        let matches = release.assets.filter { $0.name == package }
        guard matches.count == 1, matches[0].state == "uploaded",
              matches[0].browser_download_url == repository + "/releases/download/" + tag + "/" + package else { return nil }
        return Self(version: version, url: page)
    }
}
