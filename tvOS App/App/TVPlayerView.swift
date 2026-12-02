import SwiftUI

struct TVPlayerView: View {
    @EnvironmentObject private var archive: ArchiveStore
    @EnvironmentObject private var player: AudioPlayer
    @Environment(\.dismiss) private var dismiss
    @State private var equalizer = false
    @State private var visualizer = false

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("Now Playing").font(.title.bold())
                Spacer()
                Button("Done") { dismiss() }
            }
            HStack(alignment: .top, spacing: 52) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        TVArtworkHeader(title: player.collection, subtitle: player.context)
                            .frame(height: 235)
                        if let track = player.currentTrack {
                            Text("Track \(player.index + 1) of \(player.tracks.count)").font(.caption).foregroundStyle(archive.theme.accent)
                            Text(track.title).font(.title3.bold())
                        }
                        if let error = player.errorMessage {
                            Text(error).font(.callout).foregroundStyle(archive.theme.muted)
                        } else if player.phase == .resolving || player.phase == .buffering {
                            ProgressView(player.phase == .resolving ? "Finding recording" : "Buffering")
                        }
                        if player.duration > 0 {
                            ProgressView(value: min(max(0, player.elapsed), player.duration), total: player.duration)
                                .accessibilityLabel("Playback position")
                            HStack {
                                Text(time(player.elapsed))
                                Spacer()
                                Text(time(player.duration))
                            }.font(.caption.monospacedDigit())
                        }
                        HStack(spacing: 18) {
                            transport("Previous track", "backward.end.fill", action: player.previous)
                                .disabled(player.tracks.isEmpty)
                            transport("Back 15 seconds", "gobackward.15") { player.seek(to: player.elapsed - 15) }
                                .disabled(player.duration <= 0)
                            transport(player.phase == .failed ? "Retry" : (player.isPlaying ? "Pause" : "Play"),
                                      player.phase == .failed ? "arrow.clockwise" : (player.isPlaying ? "pause.fill" : "play.fill"),
                                      action: player.toggle)
                                .accessibilityIdentifier("tv.transport").disabled(!player.canToggle)
                            transport("Forward 15 seconds", "goforward.15") { player.seek(to: player.elapsed + 15) }
                                .disabled(player.duration <= 0)
                            transport("Next track", "forward.end.fill", action: player.next)
                                .disabled(player.index + 1 >= player.tracks.count)
                        }.padding(16).archiveControl().focusSection()
                        HStack(spacing: 18) {
                            Button("Equalizer") { equalizer = true }
                            Button("Visualizer") { visualizer = true }
                            Button("Stop") { player.stop(); dismiss() }
                        }
                    }.padding(15)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .focusSection()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Tracklist").font(.title3.bold())
                    ScrollView {
                        LazyVStack(spacing: 14) {
                            ForEach(player.tracks) { track in
                                Button { player.selectTrack(track.id) } label: {
                                    HStack(spacing: 16) {
                                        Text(String(format: "%02d", track.id + 1)).font(.caption.monospacedDigit())
                                        Text(track.title).font(.headline).lineLimit(2)
                                        Spacer()
                                        if track.id == player.index { Image(systemName: "waveform") }
                                        if let duration = track.duration { Text(time(duration)).font(.caption.monospacedDigit()) }
                                    }
                                    .padding(18).foregroundStyle(track.id == player.index ? archive.theme.accent : archive.theme.text)
                                    .archivePanel()
                                }.buttonStyle(.card)
                                .accessibilityAddTraits(track.id == player.index ? .isSelected : [])
                            }
                        }.padding(12)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).focusSection()
            }
        }.padding(40)
        .buttonStyle(TVActionStyle())
        .archivePage(wallpaperID: archive.wallpaperID)
        .onExitCommand { dismiss() }
        .fullScreenCover(isPresented: $equalizer) { TVEqualizerView() }
        .fullScreenCover(isPresented: $visualizer) { TVVisualizerView() }
    }

    private func transport(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(minWidth: 36, minHeight: 38) }
            .accessibilityLabel(label)
    }

    private func time(_ seconds: Double) -> String {
        let value = seconds.isFinite ? max(0, Int(seconds)) : 0
        if value >= 3600 { return String(format: "%d:%02d:%02d", value / 3600, value / 60 % 60, value % 60) }
        return String(format: "%d:%02d", value / 60, value % 60)
    }
}

private struct TVEqualizerView: View {
    @EnvironmentObject private var player: AudioPlayer
    @EnvironmentObject private var archive: ArchiveStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            HStack {
                Text("Equalizer").font(.largeTitle.bold())
                Spacer()
                Button("Done") { dismiss() }
            }
            HStack {
                Button("Flat") { player.setEqualizer(.flat) }
                preset("Bass Boost", bass: 8, mid: 0, treble: 2)
                preset("Vocal", bass: -3, mid: 6, treble: 1)
                preset("Bright", bass: -1, mid: 1, treble: 7)
            }
            VStack(spacing: 20) {
                band("Bass", \.bass)
                band("Mid", \.mid).disabled(player.equalizer.magik)
                band("Treble", \.treble)
            }.padding(24).archivePanel()
            Button {
                var next = player.equalizer
                next.magik.toggle()
                player.setEqualizer(next)
            } label: {
                Label("Magik", systemImage: player.equalizer.magik ? "checkmark.circle.fill" : "circle")
            }.accessibilityAddTraits(player.equalizer.magik ? .isSelected : [])
            if player.equalizerAvailable == false { Text("This track or output doesn’t support equalization.").font(.callout) }
        }
        .padding(55).buttonStyle(TVActionStyle())
        .archivePage(wallpaperID: archive.wallpaperID)
        .onExitCommand { dismiss() }
    }

    private func preset(_ name: String, bass: Double, mid: Double, treble: Double) -> some View {
        Button(name) { player.setEqualizer(PlaybackEQSettings(bass: bass, mid: mid, treble: treble, magik: player.equalizer.magik)) }
    }

    private func band(_ title: String, _ band: WritableKeyPath<PlaybackEQSettings, Double>) -> some View {
        let value = player.equalizer[keyPath: band]
        return HStack {
            Text(title).font(.headline)
            Spacer()
            Button {
                var next = player.equalizer
                next[keyPath: band] = max(-10, value - 1)
                player.setEqualizer(next)
            } label: { Image(systemName: "minus") }.disabled(value <= -10).accessibilityLabel("Decrease " + title)
            Text(String(format: "%+.0f dB", value)).font(.body.monospacedDigit()).frame(width: 125)
            Button {
                var next = player.equalizer
                next[keyPath: band] = min(10, value + 1)
                player.setEqualizer(next)
            } label: { Image(systemName: "plus") }.disabled(value >= 10).accessibilityLabel("Increase " + title)
        }
    }
}

private enum TVVisualizerPreset: String, CaseIterable, Identifiable {
    case rings
    case orbits
    case lattice
    case rosette
    case pendulum
    case wavefront
    case eclipse

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rings: "Ripple Rings"
        case .orbits: "Golden Orbits"
        case .lattice: "Neon Lattice"
        case .rosette: "Verdant Rosette"
        case .pendulum: "Phase Pendulums"
        case .wavefront: "Signal Wavefront"
        case .eclipse: "Eclipse Array"
        }
    }
}

private struct TVVisualizerView: View {
    @EnvironmentObject private var player: AudioPlayer
    @EnvironmentObject private var archive: ArchiveStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("iTool.tvVisualizerPreset") private var preset: TVVisualizerPreset = .rings
    @State private var playbackAnchor = Date()
    private let presetColumns = Array(repeating: GridItem(.flexible(), spacing: 16, alignment: .leading), count: 4)
    private var moving: Bool { scene == .active && !reduceMotion && player.phase == .playing }

    var body: some View {
        VStack(spacing: 16) {
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { timeline in
                let levels = moving ? player.visualizerLevels() : [0, 0, 0]
                let interpolation = moving ? min(0.65, max(0, timeline.date.timeIntervalSince(playbackAnchor))) : 0
                let time = reduceMotion ? 0.0 : player.elapsed + interpolation
                Canvas { context, size in
                    switch preset {
                    case .rings: drawRings(in: context, size: size, time: time, levels: levels)
                    case .orbits: drawOrbits(in: context, size: size, time: time, levels: levels)
                    case .lattice: drawLattice(in: context, size: size, time: time, levels: levels)
                    case .rosette: drawRosette(in: context, size: size, time: time, levels: levels)
                    case .pendulum: drawPendulums(in: context, size: size, time: time, levels: levels)
                    case .wavefront: drawWavefront(in: context, size: size, time: time, levels: levels)
                    case .eclipse: drawEclipse(in: context, size: size, time: time, levels: levels)
                    }
                }
            }.clipped().accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 24) {
                    Text(player.currentTrack?.title ?? player.collection).font(.headline).lineLimit(1)
                    Spacer(minLength: 12)
                    Button(player.isPlaying ? "Pause" : "Play") { player.toggle() }.disabled(!player.canToggle)
                    Button("Done") { dismiss() }
                }.focusSection()
                LazyVGrid(columns: presetColumns, alignment: .leading, spacing: 16) {
                    ForEach(TVVisualizerPreset.allCases) { choice in
                        Button { preset = choice } label: {
                            Label(choice.title, systemImage: preset == choice ? "checkmark.circle.fill" : "circle")
                                .lineLimit(1).minimumScaleFactor(0.8)
                        }
                        .accessibilityLabel(choice.title)
                        .accessibilityAddTraits(preset == choice ? .isSelected : [])
                        .accessibilityIdentifier("tv.visualizer." + choice.id)
                    }
                }.focusSection()
            }
            .padding(20).archiveControl().padding(.horizontal, 36).padding(.bottom, 24)
        }
        .background(Color.black.ignoresSafeArea())
        .buttonStyle(TVActionStyle())
        .onExitCommand { dismiss() }
        .onChange(of: player.elapsed) { _, _ in playbackAnchor = Date() }
        .onChange(of: moving, initial: true) { _, active in player.setVisualizerActive(active) }
        .onDisappear { player.setVisualizerActive(false) }
    }

    private func drawRings(in context: GraphicsContext, size: CGSize, time: Double, levels: [Double]) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let reach = min(size.width, size.height) * 0.34
        for ring in 0..<32 {
            let depth = Double(ring) / 31
            let radius = reach * (0.1 + 0.9 * depth)
            var path = Path()
            for point in 0...132 {
                let angle = Double(point) * 2 * .pi / 132
                let bass = sin(3 * angle + time * 0.24 + depth * 5) * (0.06 + levels[0] * 0.15)
                let mid = sin(7 * angle - time * 0.16 - depth * 4) * (0.028 + levels[1] * 0.08)
                let treble = sin(13 * angle + depth * 5) * levels[2] * 0.05
                let distance = radius * (1 + bass + mid + treble)
                let location = CGPoint(x: center.x + cos(angle) * distance * 1.3, y: center.y + sin(angle) * distance)
                if point == 0 { path.move(to: location) } else { path.addLine(to: location) }
            }
            path.closeSubpath()
            let color = ring.isMultiple(of: 4) ? archive.theme.accent : Color(hue: 0.54 + depth * 0.26, saturation: 0.75, brightness: 0.95)
            context.stroke(path, with: .color(color.opacity(0.38 + depth * 0.54)), lineWidth: 1.3 + levels[2] * 1.8)
        }
    }

    private func drawOrbits(in context: GraphicsContext, size: CGSize, time: Double, levels: [Double]) {
        for orbit in 0..<12 {
            let layer = Double(orbit)
            let radius = 0.2 + layer * 0.065
            let tilt = layer * 0.24 + time * 0.035
            let tiltCos = cos(tilt), tiltSin = sin(tilt)
            let color = Color(hue: (35 + layer * 6) / 360, saturation: 0.85, brightness: 0.88)
            strokeCurve(in: context, size: size, color: color, levels: levels) { progress in
                let angle = progress * 2 * .pi
                let x = cos(angle) * radius * (1 + levels[0] * 0.08)
                let y = sin(angle) * radius * (0.3 + levels[1] * 0.12)
                return CGPoint(x: x * tiltCos - y * tiltSin, y: x * tiltSin + y * tiltCos)
            }
        }
    }

    private func drawLattice(in context: GraphicsContext, size: CGSize, time: Double, levels: [Double]) {
        for line in 0..<24 {
            let layer = Double(line)
            let baseline = (layer / 23 * 2 - 1) * 0.9
            let color = Color(hue: (180 + layer * 5) / 360, saturation: 0.85, brightness: 0.85)
            strokeCurve(in: context, size: size, color: color, levels: levels) { progress in
                let x = (progress * 2 - 1) * 1.5
                let y = baseline + sin(x * 4 + time * 0.45 + layer * 0.3) * (0.07 + levels[0] * 0.12)
                let offset = sin(y * 3 - time * 0.25) * (0.03 + levels[2] * 0.04)
                return CGPoint(x: x + offset, y: y)
            }
        }
    }

    private func drawRosette(in context: GraphicsContext, size: CGSize, time: Double, levels: [Double]) {
        for ring in 0..<8 {
            let layer = Double(ring)
            let base = 0.42 + layer * 0.065
            let color = Color(hue: (110 + layer * 16) / 360, saturation: 0.75, brightness: 0.9)
            strokeCurve(in: context, size: size, color: color, levels: levels) { progress in
                let angle = progress * 2 * .pi
                let radius = base * (1 + (0.17 + levels[0] * 0.12) * cos(angle * 7 + time * 0.25))
                let rotation = angle + time * 0.025
                return CGPoint(x: cos(rotation) * radius, y: sin(rotation) * radius)
            }
        }
    }

    private func drawPendulums(in context: GraphicsContext, size: CGSize, time: Double, levels: [Double]) {
        for strand in 0..<7 {
            let layer = Double(strand)
            let offset = layer * (0.22 + levels[2] * 0.05)
            let color = Color(hue: (266 + layer * 10) / 360, saturation: 0.75, brightness: 0.95)
            strokeCurve(in: context, size: size, color: color, levels: levels) { progress in
                let phase = progress * 4 * .pi
                let envelope = 1 - progress * 0.35
                let horizontal = sin(3 * phase + time * 0.32 + offset)
                let vertical = sin(4 * phase - time * 0.25 - offset)
                let crossX = (0.22 + levels[0] * 0.12) * sin(5 * phase - time * 0.19)
                let crossY = (0.19 + levels[1] * 0.11) * cos(3 * phase + time * 0.21)
                return CGPoint(x: 0.74 * envelope * (horizontal + crossX), y: 0.74 * envelope * (vertical + crossY))
            }
        }
    }

    private func drawWavefront(in context: GraphicsContext, size: CGSize, time: Double, levels: [Double]) {
        for line in 0..<13 {
            let front = (time * 0.22 + Double(line) / 13).truncatingRemainder(dividingBy: 1)
            let radius = 0.21 + front * 1.53
            let spread = 0.95 + levels[1] * 0.09
            let intensity = pow(sin(front * .pi), 0.7)
            let color = Color(hue: (158 + front * 47) / 360, saturation: 0.84, brightness: 0.92)
            strokeCurve(in: context, size: size, color: color, levels: levels, opacity: intensity) { progress in
                let angle = (progress * 2 - 1) * spread
                let ripple = sin(angle * 9 + front * 13 - time * 1.4) * (0.024 + levels[0] * 0.09)
                let distance = radius * (1 + ripple)
                return CGPoint(x: -0.8 + cos(angle) * distance, y: sin(angle) * distance * 0.74)
            }
        }
    }

    private func drawEclipse(in context: GraphicsContext, size: CGSize, time: Double, levels: [Double]) {
        for arc in 0..<12 {
            let layer = Double(arc) / 11
            let radius = 0.35 + layer * 0.56 + levels[0] * 0.08 * layer
            let rotation = time * 0.14 + layer * 0.88
            let offset = 0.04 + layer * 0.18
            let center = CGPoint(x: -cos(rotation) * offset, y: -sin(rotation) * offset)
            let halfSpan = (0.65 + layer * 0.07 + levels[2] * 0.05) * Double.pi
            let color = Color(hue: (372 - layer * 39).truncatingRemainder(dividingBy: 360) / 360,
                              saturation: 0.77, brightness: 0.97)
            strokeCurve(in: context, size: size, color: color, levels: levels) { progress in
                let angle = rotation + (progress * 2 - 1) * halfSpan
                return CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
            }
        }
    }

    private func strokeCurve(in context: GraphicsContext, size: CGSize, color: Color, levels: [Double], opacity: Double = 1,
                             point: (Double) -> CGPoint) {
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let scale = min(size.width, size.height) * 0.41
        var path = Path()
        for sample in 0...128 {
            let coordinate = point(Double(sample) / 128)
            let location = CGPoint(x: center.x + coordinate.x * scale, y: center.y + coordinate.y * scale)
            if sample == 0 { path.move(to: location) } else { path.addLine(to: location) }
        }
        context.stroke(path, with: .color(color.opacity(opacity * (0.66 + levels[1] * 0.25))), lineWidth: 1.4 + levels[2] * 1.6)
    }
}
