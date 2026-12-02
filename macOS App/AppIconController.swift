import AppKit

enum AppIconController {
    private static let defaultID = "multicolor"
    private static let resources = ["multicolor": "ToolDriveIcon", "classic": "AppIcon", "2006": "AppIcon2006"]
    private static let preference = "dockIconOverride"

    static var selectedID: String {
        guard let saved = UserDefaults.standard.string(forKey: preference), resource(for: saved) != nil else {
            return defaultID
        }
        return saved
    }

    private static func resource(for id: String) -> URL? {
        if let name = resources[id] {
            return Bundle.main.url(forResource: name, withExtension: "icns")
        }
        guard CatalogLogo.choices.contains(where: { $0.0 == id }) else { return nil }
        return Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "AppIcons")
    }

    static func image(for id: String) -> NSImage? {
        guard let url = resource(for: id) else { return nil }
        return NSImage(contentsOf: url)
    }

    static func previews() -> [String: String] {
        var previews = resources.keys.reduce(into: [String: String]()) { previews, id in
            guard let icon = image(for: id) else { return }
            let thumbnail = NSImage(size: NSSize(width: 80, height: 80), flipped: false) { bounds in
                icon.draw(in: bounds)
                return true
            }
            guard let preview = thumbnail.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let png = NSBitmapImageRep(cgImage: preview).representation(using: .png, properties: [:]) else { return }
            previews[id] = "data:image/png;base64," + png.base64EncodedString()
        }
        for (id, _) in CatalogLogo.choices where resources[id] == nil {
            if Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "AppIcons") != nil {
                previews[id] = "AppIcons/" + id + ".png"
            }
        }
        return previews
    }

    static func restore() {
        NSApp.applicationIconImage = selectedID == defaultID ? nil : image(for: selectedID)
    }

    @discardableResult
    static func select(_ id: String) -> Bool {
        guard let icon = image(for: id) else { return false }
        NSApp.applicationIconImage = id == defaultID ? nil : icon
        if id == defaultID {
            UserDefaults.standard.removeObject(forKey: preference)
        } else {
            UserDefaults.standard.set(id, forKey: preference)
        }
        return true
    }
}
