import AVFoundation

/// A resolved song, ready to hand to the player.
@MainActor
struct PreparedSong {
    let entryID: QueueEntry.ID
    private(set) var stream: AudioStream
    /// True when it was resolved past every cache, so another try would change nothing.
    let isFresh: Bool
    /// When its stream address was resolved; old addresses are rechecked before use.
    let resolvedAt = Date.now
    let item: AVPlayerItem
    let equalizer: EqualizerControl
    /// The asset only keeps a weak reference to its loader.
    private let loader: MediaLoader?
    var media: StreamedMedia? { loader?.media }

    init(_ entry: QueueEntry, stream: AudioStream, isFresh: Bool) async {
        entryID = entry.id
        self.stream = stream
        self.isFresh = isFresh
        equalizer = EqualizerControl()
        let (asset, loader) = Self.asset(for: stream.source)
        self.loader = loader
        item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = .spectral
        // The system renders HLS itself; it does not let an app at the samples.
        if case .hls = stream.source { return }
        // A failure here also fails the item, which is where the engine handles it.
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return }
        // The label follows the track that arrived, not the one that was promised:
        // an AAC file sent as Atmos is labelled AAC and gets its equalizer back.
        if let description = try? await track.load(.formatDescriptions).first,
           let found = Self.found(CMFormatDescriptionGetMediaSubType(description)) {
            var quality = stream.quality.corrected(by: found)
            if quality != stream.quality, !quality.isLossless, quality.bitrate == nil,
               let rate = try? await track.load(.estimatedDataRate), rate > 0 {
                quality.bitrate = Int(rate)
            }
            var corrected = stream
            corrected.quality = quality
            self.stream = corrected
        }
        guard !self.stream.quality.isAtmos, self.stream.quality.codec != .eac3 else { return }
        item.audioMix = equalizer.audioMix(for: track)
    }

    /// The codec a track's format description names, if it is one we label.
    nonisolated static func found(_ subtype: FourCharCode) -> MP4AudioProbe.Found? {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: subtype >> $0) }
        return switch String(decoding: bytes, as: Unicode.ASCII.self) {
        case "aac ", "mp4a": .init(codec: .aac, isAtmos: false)
        case "flac", "fLaC": .init(codec: .flac, isAtmos: false)
        case "alac": .init(codec: .alac, isAtmos: false)
        case "ec-3", "ac-4": .init(codec: .eac3, isAtmos: true)
        case "ac-3": .init(codec: .ac3, isAtmos: false)
        case "opus", "Opus": .init(codec: .opus, isAtmos: false)
        case ".mp3", "mp3 ": .init(codec: .mp3, isAtmos: false)
        default: nil
        }
    }

    static func asset(for source: StreamSource) -> (AVURLAsset, MediaLoader?) {
        switch source {
        case .file(let url):
            return (AVURLAsset(url: url), nil)
        case .hls(let url, let headers):
            return (AVURLAsset(url: url, options: headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]), nil)
        case .remote(let url, let headers):
            return loaded(StreamedMedia(url, headers: headers))
        case .hybrid(let plan):
            return loaded(StreamedMedia(plan))
        case .sabr(let plan):
            return loaded(StreamedMedia(plan))
        }
    }

    static func loaded(_ media: StreamedMedia) -> (AVURLAsset, MediaLoader?) {
        let loader = MediaLoader(media)
        // Any scheme AVFoundation does not know makes it ask the loader.
        var address = URLComponents()
        address.scheme = "lastwave-media"
        address.host = UUID().uuidString
        let asset = AVURLAsset(url: address.url ?? URL(filePath: "/"))
        asset.resourceLoader.setDelegate(loader, queue: DispatchQueue(label: "in.clashprojects.lastwave.media"))
        return (asset, loader)
    }
}
