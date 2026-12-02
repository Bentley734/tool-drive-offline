# Appearance settings

Search fields, drop-down boxes, the desktop archive table, and the desktop
minimum rating box each have an independent color setting.

- Follow theme (the existing appearance)
- Slate
- Ocean blue
- Forest green
- Violet
- Amber
- Rose
- OLED Black
- Clear Liquid Glass (Apple platforms)

Choose **OLED Black** under **Theme** for a pure black catalog surface, or
choose it in one color group to customize a field, border, or panel. Turn off
**Show hero** to hide the archive banner, its logo, and its text.

On Mac and Windows, open **Settings** to preview and choose colors. On iPhone, iPad, and Apple TV, open **Appearance → Search fields and drop-downs**. Select **Follow theme** to restore the theme’s colors.

On desktop, **Settings → Colors → Minimum rating box** colors the numeric field
in Live Archive filters. In the Mac Liquid Glass theme, **Follow theme** adopts
the search bar’s Clear Liquid Glass material and transparency when selected for
search. Choose **Clear Liquid Glass** for the rating box to adjust its transparency
independently. **Panel color** changes panels, cards, tabs, and playback surfaces.
**Option border color** changes
the outlines of the Settings tiles, including icons, logos, wallpaper and color
previews. **Option background color** changes the fill inside those outlines.
Each has its own saved choice, preview, and **Follow theme** option. Selected
and keyboard-focused tiles keep their theme indicators.

**Selected tab text color** and **Unselected tab text color** independently color
the catalog tab labels on Mac and Windows. Both groups offer live previews,
including White, OLED Black, and **Follow theme**.

On Mac and Windows, select **Liquid Glass** under **Settings → Appearance → Theme**.
The **Theme transparency** slider adjusts the theme's default glass surfaces
and remembers its value when you switch themes or reopen iTool. The default
50% matches the original theme appearance. The color settings below keep their
own selections and transparency amounts.

On Mac, select **Clear Liquid Glass** to show the **Transparency** slider for
that color setting. Search fields, drop-down boxes, the minimum rating box,
the archive table, panels, option borders, and option backgrounds each remember
their own amount. A
higher setting reveals more of the surface behind the glass. Reduce
Transparency and Increase Contrast take priority over the sliders.

On macOS 26+, the Liquid Glass titlebar uses the selected solid panel tint
or the system color when Clear Liquid Glass is selected.

Clear Liquid Glass uses native `NSGlassEffectView.Style.clear` search, selection,
and minimum rating controls on macOS 26+ and SwiftUI’s `.clear` glass on iOS,
iPadOS, and tvOS 26+. Earlier Apple systems use a translucent material. The Mac
archive table uses neutral backdrop blur. Reduce
Transparency or increased contrast uses a solid surface for readability.

Colors apply to desktop search inputs and selection boxes, including Plex and album
controls. Native Apple views cover the catalog search, sort/filter selections and
Plex/library choices. System popup menu presentation remains managed by the OS.

Click the small header logo or the larger hero logo (when the current theme displays
one) to advance to the next existing logo. **Enter** or **Space** works when a logo
has keyboard focus. After the last choice, cycling returns to the first. On iPhone/
iPad, tap the catalog logo. On Apple TV, select the displayed logo. Desktop Settings
shows all 22 options for both logos, each saved independently. Both inherit the saved
shared selection on upgrade.

The desktop **App icon** settings show a matching icon for each of the 22 logos.
Multicolor, Classic, and 2006 use the existing packaged icons. The other 19 use the
original logo artwork on a purpose-built icon background. The previous app icon
selection carries forward.


## Restored logo catalog in 3.0.2

The release checkout exposed only Classic and 2006, while the older local app copy
contained a 22-entry catalog absent from that checkout. The original catalog and all
20 additional PNGs were recovered without changing their bytes. Classic and 2006
keep their existing artwork/IDs; added choices keep their original IDs and titles.
Desktop and Apple mobile/TV pickers use the same logo catalog. Click-to-cycle wraps
around every choice. Existing saved logo IDs remain valid.

Choices: Classic, 2006, Opiate, Opiate², Fear Inoculum, Multicolor, Marbled, Spectrum,
Block, Sawblade, Reflection, Framed, Orbit, Static, Erosion, Afterimage, Light Trail,
Flare, Blue Mist, 1992, Ænima and Bone. Original full-color artwork stays in color;
Classic/2006 retain their theme-tinted behavior. Frozen artwork hashes and picker/
asset parity tests guard against silently losing the larger collection again.
