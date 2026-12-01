# Visualizers in iTool 3.0.1

Mac, Windows and iPhone/iPad now have seven presets. Open Visualizer from the player and choose:

| Stable ID | Preset | Rendering |
| --- | --- | --- |
| ember | Ember Bloom | Existing filament artwork |
| tidal | Tidal Glass | Existing filament artwork |
| prism | Prism Veil | Existing filament artwork |
| tunnel | Infinite Filigree | Existing GPU tunnel, with Canvas fallback |
| orbits | Golden Orbits | Rotating elliptical orbit planes |
| lattice | Neon Lattice | Layered wave lattice |
| rosette | Verdant Rosette | Nested sevenfold radial curves |

The new presets react to available bass/mid/treble analysis and use bounded Canvas
geometry. They inherit the player's 30 fps scheduling and 1,200-pixel canvas bound.
The tunnel keeps its existing scheduling, adaptive GPU resolution and fallback.
Pause freezes animation. Reduce Motion holds a still frame; hidden/minimized stages
stop their display loop and native analysis requests. This is not a measured battery
or GPU-performance guarantee; hardware profiling remains pending.

The original four IDs and saved selection key are preserved. The registry is bundled
locally in visualizers.json and supplies the desktop picker/renderer metadata and
native Mac allowed IDs. Windows validates choices against the embedded registry.
All art is rendered locally with no new downloaded images, accounts or services.

iPhone/iPad uses the same geometry source and catalog, while preserving its existing
960-pixel tunnel / 1,000-pixel Canvas bounds and native pause/scene/Reduce Motion bridge.
Apple TV retains its existing native Canvas visualizer; its separate preset expansion
and reaching 30 presets remain roadmap work. Real
Windows playback, hardware frame-time/memory and physical-device accessibility tests
are still needed. Existing theme, wallpaper, icon, audio and EQ choices are preserved.


## Low power

The desktop visualizer toolbar now has a remembered **Low power** checkbox. It caps
the tunnel at 30 fps and other presets at 15 fps, with an 800-pixel longest canvas
edge. Turn it off to return to normal scheduling/resolution bounds; the tunnel can
still adapt downward under load. Preset, theme, artwork and audio/EQ choices stay
unchanged. Reduce Motion, pause and hidden-window suspension take priority in both
modes. These limits reduce requested rendering work; battery savings need hardware
measurement. Native mobile low-power controls remain pending.
