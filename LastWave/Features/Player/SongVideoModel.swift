import AVFoundation
import Observation
import SwiftUI
import UIKit

/// Song or Video for the playing entry. The choice belongs to the queue entry:
/// a pinned upload starts in Video, everything else in Song, and moving on
/// resets it. The video itself is muted and follows the music's clock.
@MainActor
@Observable
final class SongVideoModel {
    enum Mode { case song, video }

    private(set) var mode: Mode = .song
    private(set) var video: MusicVideo?
    /// The entry whose video could not be found; the switch hides for it alone.
    private(set) var unavailableEntryID: QueueEntry.ID?
    @ObservationIgnored private var entryID: QueueEntry.ID?

    /// Call whenever the current entry may have changed.
    func follow(_ entry: QueueEntry?) {
        guard entry?.id != entryID else { return }
        entryID = entry?.id
        video = nil
        unavailableEntryID = nil
        mode = entry?.track.startsInVideoMode == true ? .video : .song
    }

    func choose(_ chosen: Mode, for entry: QueueEntry, provider: any VideoProviding) async {
        follow(entry)
        mode = chosen
        guard chosen == .video, video == nil else { return }
        do {
            let found = try await provider.video(for: entry.track)
            guard entryID == entry.id, mode == .video else { return }
            video = found
        } catch {
            guard entryID == entry.id else { return }
            mode = .song
            unavailableEntryID = entry.id
        }
    }

    /// Resolves the video for a pinned entry, which never asked.
    func loadIfNeeded(for entry: QueueEntry, provider: any VideoProviding) async {
        follow(entry)
        guard mode == .video, video == nil, unavailableEntryID != entry.id else { return }
        await choose(.video, for: entry, provider: provider)
    }
}

/// The muted picture, kept on the music's clock.
struct SyncedVideoView: UIViewRepresentable {
    let video: MusicVideo
    let isPlaying: Bool
    let rate: Float
    /// Where the music is now; the picture reseeks when it drifts from it.
    let position: TimeInterval

    func makeUIView(context: Context) -> PlayerView { PlayerView(video: video) }

    func updateUIView(_ view: PlayerView, context: Context) {
        let drift = abs(view.player.currentTime().seconds - position)
        if drift > 0.35, position.isFinite {
            view.player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }
        if isPlaying {
            if view.player.rate != rate { view.player.playImmediately(atRate: rate) }
        } else {
            view.player.pause()
        }
    }

    static func dismantleUIView(_ view: PlayerView, coordinator: ()) { view.player.replaceCurrentItem(with: nil) }

    final class PlayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        let player: AVPlayer

        init(video: MusicVideo) {
            let asset = AVURLAsset(
                url: video.url,
                options: video.headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": video.headers]
            )
            player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
            super.init(frame: .zero)
            player.isMuted = true
            player.allowsExternalPlayback = false
            player.preventsDisplaySleepDuringVideoPlayback = false
            isUserInteractionEnabled = false
            backgroundColor = .black
            if let layer = layer as? AVPlayerLayer {
                layer.player = player
                layer.videoGravity = .resizeAspect
            }
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("Not made from a storyboard") }
    }
}
