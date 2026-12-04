import AppKit
import WebKit

extension AppDelegate {
    func updateState(_ kind: String, _ text: String, _ button: String = "Check now", busy: Bool = false, ready: Bool = false) {
        let args: [Any] = [kind, text, button, busy, ready]
        guard let data = try? JSONSerialization.data(withJSONObject: args), let json = String(data: data, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.macUpdateState?.(...\(json))", completionHandler: nil)
    }
    func startCatalogUpdate() {
        guard catalogOperation == nil else { return }
        let operation = UpdateOperation(); catalogOperation = operation
        let previous = activeCatalog
        updateState("catalog", "Checking the published metadata…", "Cancel", busy: true)
        DispatchQueue.global(qos: .utility).async {
            do {
                var blobs = [Data]()
                for file in CatalogUpdate.files {
                    try operation.check()
                    blobs.append(try operation.fetch(URL(string: "https://tooldriveproject.net/data/" + file)!, limit: 16 * 1024 * 1024))
                }
                let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withFullDate]
                let candidate = try CatalogUpdate.compile(blobs, date: formatter.string(from: Date()))
                try CatalogUpdate.protect(previous, candidate)
                let summary = CatalogUpdate.summary(previous, candidate)
                try operation.check()
                DispatchQueue.main.async {
                    do {
                        try operation.check()
                        try FileManager.default.createDirectory(at: self.dataURL, withIntermediateDirectories: true)
                        let cache: [String: Any] = ["catalog": candidate, "checkedAt": ISO8601DateFormatter().string(from: Date())]
                        try CatalogUpdate.serialize(cache).write(to: self.dataURL.appendingPathComponent("catalog-update.json"), options: .atomic)
                        self.cancelLiveAlbum()
                        self.activeCatalog = candidate
                        let json = self.javascriptJSON(candidate)
                        self.web.evaluateJavaScript("window.applyMacCatalog(\(json))") { _, error in
                            self.updateState("catalog", error == nil ? summary + " Checked just now." : "Saved update. Reopen the app to load it.")
                        }
                    } catch { self.updateState("catalog", error.localizedDescription) }
                    self.catalogOperation = nil
                }
            } catch { DispatchQueue.main.async { self.catalogOperation = nil; self.updateState("catalog", error.localizedDescription) } }
        }
    }
    func makeAppUpdater() -> MacAppUpdater {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.6.0"
        let updates = dataURL.appendingPathComponent("AppUpdates", isDirectory: true)
        return MacAppUpdater(check: { operation in
            let data = try operation.fetch(URL(string: "https://api.github.com/repos/Bentley734/tool-drive-offline/releases/latest")!, limit: 2 * 1024 * 1024)
            return try AppUpdate.parse(data, current: version)
        }, stage: { release, operation in
            let archive = try operation.fetch(release.url, limit: 128 * 1024 * 1024, redirects: true)
            try operation.check()
            let directory = updates.appendingPathComponent(UUID().uuidString, isDirectory: true)
            do {
                let candidate = try AppUpdate.stage(archive, release: release, directory: directory)
                let installedTeam = try AppUpdate.team(Bundle.main.bundleURL)
                if let installedTeam = installedTeam, try AppUpdate.team(candidate) != installedTeam { throw UpdateError("The update was signed by a different developer.") }
                try operation.check()
                return MacAppUpdater.VerifiedPackage(app: candidate) {
                    try? FileManager.default.removeItem(at: directory)
                }
            } catch {
                try? FileManager.default.removeItem(at: directory)
                throw error
            }
        }, offer: { [weak self] release, respond in
            guard let window = self?.window else { respond(false); return }
            let alert = NSAlert()
            alert.messageText = "iTool " + release.version + " is available"
            alert.informativeText = "You’re running iTool " + version + ". Download the update and restart iTool to install it?"
            alert.addButton(withTitle: "Update and restart")
            alert.addButton(withTitle: "Later").keyEquivalent = "\u{1b}"
            alert.beginSheetModal(for: window) { result in respond(result == .alertFirstButtonReturn) }
        }, install: { [weak self] candidate in
            guard let self = self else { throw UpdateError("The app is closing.") }
            try self.restartToUpdate(candidate)
        }, report: { [weak self] state in
            guard let self = self else { return }
            switch state {
            case .checking: self.updateState("app", "Checking GitHub releases…", "Cancel", busy: true)
            case .current: self.updateState("app", "Version " + version + " is up to date.")
            case .available(let next): self.updateState("app", "Version " + next + " is available.", "Cancel", busy: true)
            case .deferred(let next): self.updateState("app", "Version " + next + " is available. Check again when you’re ready.")
            case .downloading(let next): self.updateState("app", "Downloading and verifying version " + next + " before restarting…", "Cancel", busy: true)
            case .canceled: self.updateState("app", "Update canceled.")
            case .checkFailed(let reason): self.updateState("app", reason)
            case .downloadFailed(let reason):
                self.updateState("app", reason)
                self.alert("iTool couldn’t download or verify the update", reason)
            case .installFailed(let reason):
                self.updateState("app", reason, "Restart to update", ready: true)
                self.alert("iTool couldn’t install the update", reason)
            }
        })
    }

    private func restartToUpdate(_ candidate: URL) throws {
        let installed = Bundle.main.bundleURL
        guard !installed.path.contains("/AppTranslocation/"), FileManager.default.isWritableFile(atPath: installed.deletingLastPathComponent().path) else { throw UpdateError("Move the app into a writable folder, such as Applications, then check again.") }
        // Copy next to the installed app before quitting, so renames stay on one volume.
        let sibling = installed.deletingLastPathComponent().appendingPathComponent(".ToolDrive-update-" + UUID().uuidString + ".app")
        try FileManager.default.copyItem(at: candidate, to: sibling)
        try AppUpdate.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", sibling.path])
        let helper = dataURL.appendingPathComponent("AppUpdates/install-" + UUID().uuidString + ".sh")
        let script = try String(contentsOf: Bundle.main.url(forResource: "install-update", withExtension: "sh")!, encoding: .utf8)
        let ack = dataURL.appendingPathComponent("AppUpdates/ack-" + UUID().uuidString)
        try script.write(to: helper, atomically: true, encoding: .utf8)
        let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/lockf")
        let updateDirectory = helper.deletingLastPathComponent()
        process.arguments = ["-ks", "-t", "0", updateDirectory.appendingPathComponent("install.lock").path,
                             "/bin/sh", helper.path, String(ProcessInfo.processInfo.processIdentifier),
                             installed.path, sibling.path, updateDirectory.appendingPathComponent("install.log").path, ack.path]
        process.standardInput = FileHandle.nullDevice; process.standardOutput = FileHandle.nullDevice; process.standardError = FileHandle.nullDevice
        try process.run(); NSApp.terminate(nil)
    }
    func javascriptJSON(_ object: Any) -> String {
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(data: data, encoding: .utf8)!.replacingOccurrences(of: "<", with: "\\u003c").replacingOccurrences(of: ">", with: "\\u003e").replacingOccurrences(of: "&", with: "\\u0026").replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
