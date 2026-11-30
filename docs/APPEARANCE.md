# Field colors and clickable logos

Search fields and drop-down boxes have **separate saved choices**:

- Follow theme (the existing appearance)
- Slate
- Ocean blue
- Forest green
- Violet
- Amber
- Rose
- Clear Liquid Glass (Apple platforms)

On Mac, use **Field colors** in the web toolbar, or the native **Appearance → Search
fields / Drop-down boxes** menus when the native glass toolbar is active. On Windows,
use **Appearance**. On iPhone, iPad and Apple TV, use **Appearance → Search fields and
drop-downs**. These choices are independent of the main theme and its glass toggle.
Select **Follow theme** to restore the previous field appearance.

Clear Liquid Glass uses native `NSGlassEffectView.Style.clear` controls on macOS 26+
and SwiftUI's `.clear` glass on iOS/iPadOS/tvOS 26+. Earlier Apple systems use a
translucent material fallback; they do not gain the newer native glass API. Reduce
Transparency or increased contrast uses a solid surface for readability. Windows
has the color palette and Follow theme, without the Apple clear-material option.

Colors apply to desktop search inputs and selection boxes, including Plex and album
controls. Native Apple views cover the catalog search, sort/filter selections and
Plex/library choices. System popup menu presentation remains managed by the OS.

Click the small header logo or the larger hero logo (when the current theme displays
one) to advance to the next existing logo. **Enter** or **Space** works when a logo
has keyboard focus. After the last choice, cycling returns to the first. On iPhone/
iPad, tap the catalog logo; on Apple TV, select the displayed logo. Both logo choices
remain available in Appearance, and the selected logo is remembered using the
existing logo preference.

This changes the in-app logo, not the app icon. All existing icon artwork, alternate
icon choices, selected icon, themes and wallpapers remain intact. Field preferences
use new keys and default to Follow theme, so existing installations keep their
appearance until a field choice is explicitly selected.
