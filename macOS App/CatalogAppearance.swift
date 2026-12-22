import AppKit
import WebKit

enum CatalogPanelColor {
    static let preferenceKey = "iTool.fields.panel"
    static let swatches: [String: UInt32] = [
        "slate": 0x25313d, "ocean": 0x123e59, "forest": 0x184333,
        "violet": 0x413259, "amber": 0x503a17, "rose": 0x522c3d, "oled-black": 0x000000
    ]

    static var selection: String {
        guard let value = UserDefaults.standard.string(forKey: preferenceKey), supports(value) else { return "theme" }
        return value
    }

    static func supports(_ value: String) -> Bool {
        value == "theme" || value == "clear-glass" || swatches[value] != nil
    }

    static var titlebarTint: NSColor? {
        let selection = self.selection
        if selection == "clear-glass" { return .windowBackgroundColor }
        guard let rgb = swatches[selection] else { return nil }
        return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                       green: CGFloat((rgb >> 8) & 255) / 255,
                       blue: CGFloat(rgb & 255) / 255, alpha: 1)
    }
}

enum CatalogTabTextColor: String {
    case selected = "selectedTabText"
    case unselected = "unselectedTabText"

    private var preferenceKey: String { "iTool.fields." + rawValue }

    var selection: String {
        guard let value = UserDefaults.standard.string(forKey: preferenceKey), Self.supports(value) else { return "theme" }
        return value
    }

    func set(_ value: String) {
        guard Self.supports(value) else { return }
        UserDefaults.standard.set(value, forKey: preferenceKey)
    }

    private static func supports(_ value: String) -> Bool {
        value == "theme" || value == "white" || CatalogPanelColor.swatches[value] != nil
    }
}

@available(macOS 26.0, *)
extension NSWindow {
    func setCatalogGlassTitlebar(_ active: Bool, tint: NSColor? = nil) {
        if titlebarAppearsTransparent != active {
            titlebarAppearsTransparent = active
            titlebarSeparatorStyle = active ? .none : .automatic
        }
        let glassDefault = NSColor(srgbRed: 0.045, green: 0.068, blue: 0.12, alpha: 1)
        backgroundColor = active ? (tint ?? glassDefault) : .windowBackgroundColor
    }
}

extension AppDelegate {
    private func updateCatalogWindowAppearance(_ active: Bool) {
        let oled = catalogThemes.effectiveTheme == "oled-black"
        if #available(macOS 26.0, *) {
            window?.setCatalogGlassTitlebar(active, tint: CatalogPanelColor.titlebarTint)
            if oled { window?.backgroundColor = .black }
        } else {
            window?.backgroundColor = oled ? .black : .windowBackgroundColor
        }
    }

    func applyExclusiveWindowAppearance(_ active: Bool) {
        updateCatalogWindowAppearance(active)
        guard #available(macOS 26.0, *) else { return }
        for case let browser as DownloadBrowser in downloadBrowsers.values {
            browser.setExclusiveGlass(active)
        }
    }

    func setCatalogPanelColor(_ value: String) {
        guard CatalogPanelColor.supports(value) else { return }
        UserDefaults.standard.set(value, forKey: CatalogPanelColor.preferenceKey)
        updateCatalogWindowAppearance(exclusiveGlassActive)
    }

    var supportsNativeGlassToolbar: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    var liquidGlassEnabled: Bool {
        catalogThemes.glassEnabled
    }

    var catalogThemes: CatalogThemePreferences {
        CatalogThemePreferences(defaults: .standard)
    }

    var exclusiveGlassActive: Bool { catalogThemes.effectiveTheme == CatalogThemePreferences.exclusive }

    @discardableResult
    func setCatalogGlassWallpaper(_ id: String) -> Bool {
        glassWallpapers.select(id)
    }

    @discardableResult
    func setCatalogTheme(_ theme: String) -> Bool {
        guard catalogThemes.select(theme) else { return false }
        if exclusiveGlassActive { glassWallpapers.enterTheme() }
        applyExclusiveWindowAppearance(exclusiveGlassActive)
        return true
    }

    func installCatalogContent() {
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(glassDisplayOptionsDidChange(_:)),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        guard #available(macOS 26.0, *) else {
            window.contentView = web
            return
        }
        let content = NSView(frame: window.contentLayoutRect)
        web.frame = content.bounds
        web.autoresizingMask = [.width, .height]
        content.addSubview(web)
        window.contentView = content

        let toolbar = LiquidGlassToolbar { [weak self] action in
            self?.handleGlassAction(action)
        }
        toolbar.setThemeTransparency(CatalogGlassTransparency.saved["theme"] ?? 50)
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        toolbar.isHidden = true
        content.addSubview(toolbar, positioned: .above, relativeTo: web)
        NSLayoutConstraint.activate([
            toolbar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            toolbar.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
            toolbar.widthAnchor.constraint(equalToConstant: toolbar.intrinsicContentSize.width),
            toolbar.heightAnchor.constraint(equalToConstant: toolbar.intrinsicContentSize.height)
        ])
        glassView = toolbar
    }

    func setLiquidGlassEnabled(_ enabled: Bool) {
        let previousTheme = catalogThemes.effectiveTheme
        UserDefaults.standard.set(enabled, forKey: "catalogLiquidGlass")
        let restoreStandard = !enabled && previousTheme == CatalogThemePreferences.exclusive
        setCatalogTheme(restoreStandard ? catalogThemes.lastStandardTheme : previousTheme)
        if !enabled {
            if let responder = window?.firstResponder as? NSView, let glass = glassView,
               responder.isDescendant(of: glass) {
                window.makeFirstResponder(web)
            }
            glassView?.isHidden = true
            glassFocusOnReturn = nil
        }
        syncLiquidGlassPage()
    }

    func setCatalogZoom(_ zoom: CGFloat) {
        web.pageZoom = zoom
        updateGlassPointSize()
    }

    private func updateGlassPointSize() {
        guard supportsNativeGlassToolbar, let web = web else { return }
        // The toolbar is measured in AppKit points and the catalog in CSS pixels.
        let points = 1 / web.pageZoom
        web.evaluateJavaScript("document.documentElement.style.setProperty('--mac-glass-point','\(points)px')", completionHandler: nil)
    }

    @objc private func glassDisplayOptionsDidChange(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.syncGlassAccessibility() }
    }

    private func syncGlassAccessibility() {
        let workspace = NSWorkspace.shared
        if #available(macOS 26.0, *) { (glassView as? LiquidGlassToolbar)?.refreshThemeTransparency() }
        web?.evaluateJavaScript("""
            document.documentElement.dataset.glassReduceTransparency = '\(workspace.accessibilityDisplayShouldReduceTransparency)';
            document.documentElement.dataset.glassIncreaseContrast = '\(workspace.accessibilityDisplayShouldIncreaseContrast)';
            """, completionHandler: nil)
    }

    func previewCatalogGlassThemeTransparency(_ value: Int) {
        if #available(macOS 26.0, *) { (glassView as? LiquidGlassToolbar)?.setThemeTransparency(value) }
    }

    func syncLiquidGlassPage() {
        updateGlassPointSize()
        syncGlassAccessibility()
        // A reloaded document can start with the preferences from its first
        // navigation. Reconcile with the live menu before showing the toolbar.
        let choices = javascriptJSON([catalogThemes.effectiveTheme, glassWallpapers.wallpaper, glassWallpapers.choice])
        web?.evaluateJavaScript("window.macLiquidGlassEnabled?.(\(liquidGlassEnabled), ...\(choices))", completionHandler: nil)
    }

    private func handleGlassAction(_ action: String) {
        guard liquidGlassEnabled else { return }
        if action == "settings" {
            openSettings()
            return
        }
        guard action == "library" || action == "plex" else { return }
        glassFocusOnReturn = action
        window.makeFirstResponder(web)
        let args = javascriptJSON([action])
        web.evaluateJavaScript("window.macGlassAction?.(...\(args))", completionHandler: nil)
    }

    func updateGlassChrome(_ state: [String: Any]) {
        guard #available(macOS 26.0, *), liquidGlassEnabled,
              let toolbar = glassView as? LiquidGlassToolbar,
              let visible = state["visible"] as? Bool, let theme = state["theme"] as? String,
              theme == catalogThemes.effectiveTheme else { return }
        toolbar.update(theme: theme, plexConnected: state["plexConnected"] as? Bool ?? false,
                       updatesReady: state["updatesReady"] as? Bool ?? false)
        let returning = toolbar.isHidden && visible
        toolbar.isHidden = !visible
        if returning, let action = glassFocusOnReturn {
            glassFocusOnReturn = nil
            toolbar.focusAction(action)
        }
    }
}


enum CatalogLogo {
    static var choices: [(String, String)] {
        guard let url = Bundle.main.url(forResource: "catalog-logos", withExtension: "json"),
              let data = try? Data(contentsOf: url), let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: String]],
              rows.count <= 100 else { return [("classic", "Classic"), ("2006", "2006")] }
        return rows.compactMap { row in
            guard let id = row["id"], let title = row["title"], id.range(of: "^[a-z0-9-]{1,40}$", options: .regularExpression) != nil else { return nil }
            return (id, title)
        }
    }
}
