import AppKit
import CoreFoundation
import UniformTypeIdentifiers

extension AppDelegate {
    func handleListeningHistory(_ request: [String: Any]) {
        guard let action = request["action"] as? String else { return }
        do {
            switch action {
            case "status":
                try listeningHistory.refresh()
            case "setEnabled":
                guard let enabled = request["enabled"] as? NSNumber,
                      CFGetTypeID(enabled) == CFBooleanGetTypeID() else { return }
                try listeningHistory.setEnabled(enabled.boolValue)
            case "clear":
                try listeningHistory.clear()
            case "record":
                guard let rawEntry = request["entry"] as? [String: Any], let entry = ListeningHistoryEntry(rawEntry),
                      let epoch = request["epoch"] as? String,
                      try listeningHistory.record(entry, epoch: epoch) else { return }
            case "export":
                exportListeningHistory()
                return
            default:
                return
            }
            publishListeningHistory(message: action == "clear" ? "Listening history cleared." : nil)
        } catch {
            let message = action == "status" ? "Listening history could not be read. Clear it to start again."
                : "Listening history could not be updated."
            publishListeningHistory(message: message, error: true)
        }
    }

    private func publishListeningHistory(message: String? = nil, error: Bool = false) {
        var value = listeningHistory.state.summary
        if let message = message { value["message"] = message }
        if error { value["error"] = true }
        evaluateCallback("itoolListeningHistoryState", value)
    }

    private func exportListeningHistory() {
        guard !testing, let window = window, window.attachedSheet == nil else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "iTool Listening History.json"
        panel.prompt = "Export"
        panel.beginSheetModal(for: window) { [weak self] result in
            guard let self = self, result == .OK, let destination = panel.url else { return }
            do {
                try self.listeningHistory.export(to: destination)
                self.publishListeningHistory(message: "Listening history exported.")
            } catch {
                self.publishListeningHistory(message: "Listening history could not be exported.", error: true)
            }
        }
    }
}
