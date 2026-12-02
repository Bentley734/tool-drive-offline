# Visualizers in iTool 3.0.4

Mac, Windows and iPhone/iPad have ten presets. Open Visualizer from the player and choose:

| Stable ID | Preset | Rendering |
| --- | --- | --- |
| ember | Ember Bloom | Existing filament artwork |
| tidal | Tidal Glass | Existing filament artwork |
| prism | Prism Veil | Existing filament artwork |
| tunnel | Infinite Filigree | Existing GPU tunnel, with Canvas fallback |
| orbits | Golden Orbits | Rotating elliptical orbit planes |
| lattice | Neon Lattice | Layered wave lattice |
| rosette | Verdant Rosette | Nested sevenfold radial curves |
| pendulum | Phase Pendulums | Woven harmonograph curves |
| wavefront | Signal Wavefront | Expanding, overlapping wave patterns |
| eclipse | Eclipse Array | Layered arcs with offset centers |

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
On Apple TV, open **Visualizer** from Now Playing and choose **Ripple Rings** (the
original visualizer) or any of the six geometric presets above. Apple TV remembers
your choice and renders all seven in native Canvas with audio bands. It honors
pause, scene changes and Reduce Motion. Physical-device remote and hardware
performance testing remain open.


## Low power

**Low power** is available in the desktop toolbar and the iPhone/iPad visualizer
menu. The setting is remembered. It caps the canvas at 800 pixels along the longest
edge, with an animation target of 30 fps for the GPU tunnel and 15 fps for geometric
and filament modes. On iPhone and iPad, it also requests audio levels about half
as often. Reduce Motion, pause and background suspension still apply. Battery
savings need hardware measurement.
