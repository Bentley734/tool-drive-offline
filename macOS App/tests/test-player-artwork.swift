import AppKit
import AVFoundation
import MediaPlayer
import ImageIO
import UniformTypeIdentifiers

@main
struct PlayerArtworkChecks {
    static func main() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("iTool-player-artwork-" + UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        var count = 0
        func check(_ value: Bool, _ text: String) { precondition(value, text); count += 1 }
        let file = root.appendingPathComponent("fixture.wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1)!
        let audio = try AVAudioFile(forWriting: file, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 800)!
        buffer.frameLength = 800
        memset(buffer.floatChannelData![0], 0, 800 * MemoryLayout<Float>.size)
        try audio.write(from: buffer)
        let canvas = CGContext(data: nil, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        canvas.setFillColor(CGColor(gray: 0.5, alpha: 1)); canvas.fill(CGRect(x: 0, y: 0, width: 16, height: 16))
        let image = NSMutableData(), encoder = CGImageDestinationCreateWithData(image, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(encoder, canvas.makeImage()!, nil); precondition(CGImageDestinationFinalize(encoder))
        let player = PlayerController(media: LiveMediaService())
        var cover: Data?, callbacks = 0
        player.onArtworkChange = { cover = $0; callbacks += 1 }
        let before = player.artworkIdentity
        let track = LiveTrack(number: 1, title: "Fixture", duration: 0.1, url: file)
        player.loadTracks([track], collection: "Studio", autoplay: false)
        let identity = player.artworkIdentity
        check(identity != before && cover == nil, "New queue clears prior cover and changes identity")
        let prior = callbacks
        player.setArtwork(image as Data, for: before)
        check(callbacks == prior && cover == nil, "Late cover from previous queue rejected")
        player.setArtwork(image as Data, for: identity)
        check(cover == image as Data, "Valid cover reaches player UI")
        check(MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] is MPMediaItemArtwork, "System Now Playing carries cover")
        player.selectTrack(0)
        check(player.artworkIdentity == identity && cover != nil, "Track selection retains queue cover")
        player.setArtwork(Data("invalid".utf8), for: identity)
        check(cover == nil, "Invalid cover never reaches player UI")
        player.setArtwork(image as Data, for: identity)
        player.setArtwork(nil, for: identity)
        check(cover == nil && MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] == nil, "Removing cover clears system metadata")
        player.setArtwork(image as Data, for: identity)
        player.loadLocalFiles([file], collection: "Imported audio", autoplay: false)
        check(player.artworkIdentity != identity && cover == nil, "Unrelated local-file playback clears studio cover")
        let next = player.artworkIdentity
        player.setArtwork(Data(repeating: 0, count: 256 * 1024 + 1), for: next)
        check(cover == nil, "Oversize artwork rejected")
        player.setArtwork(image as Data, for: next)
        player.stop()
        check(player.artworkIdentity != next && cover == nil, "Stop clears cover and rejects future old callbacks")
        let stopped = callbacks
        player.setArtwork(image as Data, for: next)
        check(callbacks == stopped && cover == nil, "Stopped queue cannot restore a late image")
        var queueState = [String: Any](), queueTracks = [[String: Any]]()
        player.onStateChange = { queueState = $0 }
        player.onTrackListChange = { queueTracks = $0["tracks"] as? [[String: Any]] ?? [] }
        let originalTracks = (1...4).map { LiveTrack(number: $0, title: "Track \($0)", duration: 0.1, url: file) }
        let originalBytes = try Data(contentsOf: file)
        player.loadTracks(originalTracks, collection: "Queue fixture", autoplay: false)
        let firstRevision = player.queueRevision, artworkIdentity = player.artworkIdentity
        player.setArtwork(image as Data, for: artworkIdentity)
        for index in [-1, 0, 4] { player.removeUpcoming(index, revision: firstRevision) }
        check(queueTracks.count == 4 && player.queueRevision == firstRevision, "Invalid/current indices cannot edit queue")
        player.removeUpcoming(2, revision: firstRevision)
        check(queueTracks.compactMap { $0["title"] as? String } == ["Track 1", "Track 2", "Track 4"], "Only selected upcoming entry removed")
        check(queueState["trackIndex"] as? Int == 0 && player.artworkIdentity == artworkIdentity && cover != nil, "Editing retains current track and cover identity")
        check(player.queueRevision != firstRevision, "Successful edit changes command revision")
        player.removeUpcoming(1, revision: firstRevision); player.clearUpcoming(revision: firstRevision)
        check(queueTracks.count == 3, "Delayed edits with old revision rejected")
        let editedRevision = player.queueRevision
        player.selectTrack(1)
        player.removeUpcoming(0, revision: editedRevision); player.removeUpcoming(1, revision: editedRevision)
        check(queueTracks.count == 3, "Past and current tracks remain protected after advancing")
        player.clearUpcoming(revision: editedRevision)
        check(queueTracks.compactMap { $0["title"] as? String } == ["Track 1", "Track 2"], "Clear upcoming retains history and current track")
        check(queueState["canNext"] as? Bool == false && queueState["trackIndex"] as? Int == 1, "Next availability updates without changing current selection")
        check(MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPNowPlayingInfoPropertyPlaybackQueueCount] as? Int == 2, "System queue count updates")
        let finalRevision = player.queueRevision
        player.clearUpcoming(revision: finalRevision)
        check(player.queueRevision == finalRevision, "Empty upcoming clear is a no-op")
        player.loadTracks(originalTracks, collection: "Replay original", autoplay: false)
        player.clearUpcoming(revision: finalRevision)
        check(queueTracks.count == 4, "Replaying original restores complete order and rejects stale clear")
        check(try Data(contentsOf: file) == originalBytes && originalTracks.map(\.number) == [1,2,3,4], "Session edits preserve original files and source metadata")
        player.stop()
        player.loadTracks(originalTracks, collection: "Reorder", autoplay: false)
        let orderRevision = player.queueRevision, orderArtwork = player.artworkIdentity
        player.moveUpcoming(1, to: 3, revision: orderRevision)
        check(queueTracks.compactMap { $0["title"] as? String } == ["Track 1", "Track 3", "Track 4", "Track 2"], "Moving later uses final destination position")
        check(player.artworkIdentity == orderArtwork && queueState["trackIndex"] as? Int == 0 && player.canUndoQueueEdit, "Reorder preserves current playback and exposes undo")
        let movedRevision = player.queueRevision
        for (source, destination) in [(0,2),(1,0),(2,99),(1,1)] { player.moveUpcoming(source, to: destination, revision: movedRevision) }
        check(player.queueRevision == movedRevision && player.canUndoQueueEdit, "Invalid moves preserve both queue and undo")
        player.undoQueueEdit(revision: orderRevision)
        check(queueTracks[1]["title"] as? String == "Track 3", "Stale undo cannot act on new revision")
        player.undoQueueEdit(revision: movedRevision)
        check(queueTracks.compactMap { $0["title"] as? String } == originalTracks.map(\.title) && !player.canUndoQueueEdit, "Undo restores exact pre-move order once")
        let undoneRevision = player.queueRevision
        player.undoQueueEdit(revision: undoneRevision)
        check(player.queueRevision == undoneRevision, "Consumed undo does not redo")
        player.moveUpcoming(3, to: 1, revision: player.queueRevision)
        check(queueTracks.compactMap { $0["title"] as? String } == ["Track 1", "Track 4", "Track 2", "Track 3"], "Moving earlier preserves every entry once")
        player.removeUpcoming(2, revision: player.queueRevision)
        player.undoQueueEdit(revision: player.queueRevision)
        check(queueTracks.compactMap { $0["title"] as? String } == ["Track 1", "Track 4", "Track 2", "Track 3"], "One-level undo restores last removal rather than older reorder")
        player.clearUpcoming(revision: player.queueRevision)
        player.undoQueueEdit(revision: player.queueRevision)
        check(queueTracks.count == 4 && player.artworkIdentity == orderArtwork, "Undo clear restores upcoming without replacing current item or artwork identity")
        player.removeUpcoming(3, revision: player.queueRevision)
        let beforeAdvance = player.queueRevision
        player.selectTrack(1)
        player.undoQueueEdit(revision: beforeAdvance)
        check(queueTracks.count == 3 && !player.canUndoQueueEdit, "Track selection invalidates undo and cannot rewrite history")
        player.removeUpcoming(2, revision: player.queueRevision)
        player.stop()
        check(!player.canUndoQueueEdit, "Stop discards undo snapshot")
        player.loadTracks(originalTracks, collection: "Fresh session", autoplay: false)
        check(!player.canUndoQueueEdit && queueTracks.count == 4, "New queue starts with no undo history")
        check(queueState["historyKind"] as? String == "live", "Live library playback is classified correctly")
        player.loadTracks(originalTracks, collection: "Offline studio", autoplay: false, historyKind: .studio)
        let selectedTrack = queueState["historyTrackId"] as? String ?? ""
        let seekBefore = queueState["historySeekId"] as? Int ?? -1
        check(UUID(uuidString: selectedTrack) != nil && queueState["historyKind"] as? String == "studio",
              "History receives a playback identity and the studio classification")
        player.moveUpcoming(1, to: 3, revision: player.queueRevision)
        check(queueState["historyTrackId"] as? String == selectedTrack && queueState["historySeekId"] as? Int == seekBefore,
              "Changing the upcoming queue preserves listening history identity")
        player.seek(to: 0.02)
        check(queueState["historyTrackId"] as? String == selectedTrack && queueState["historySeeking"] as? Bool == true &&
              (queueState["historySeekId"] as? Int ?? -1) != seekBefore, "A seek marks the jump before the player moves")
        player.selectTrack(0)
        check(queueState["historyTrackId"] as? String != selectedTrack && queueState["historySeeking"] as? Bool == false,
              "Explicitly selecting the same track starts a new playback identity")
        player.stop()
        check(queueState["historyTrackId"] == nil, "A stopped player has no playback identity")
        print("Player artwork and queue: \(count) checks passed")
    }
}
