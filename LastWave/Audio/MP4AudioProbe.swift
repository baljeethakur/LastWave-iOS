import Foundation

/// What codec an MP4/M4A file actually holds, read from its sample entry.
/// The resolver's claim describes the song as often as the bytes; this is the bytes.
/// Nil when unsure, so a label is never changed on a guess.
enum MP4AudioProbe {
    struct Found: Equatable {
        var codec: StreamQuality.Codec
        var isAtmos: Bool
    }

    static func probe(_ file: URL) -> Found? {
        guard let moov = moov(of: file) else { return nil }
        return probe(moov: moov)
    }

    static func probe(moov bytes: [UInt8]) -> Found? {
        guard let tracks = try? bytes.boxes(in: 0..<bytes.count).filter({ $0.type == "trak" }) else { return nil }
        for track in tracks {
            guard let stsd = try? bytes.box("mdia", "minf", "stbl", "stsd", in: track.content),
                  stsd.content.count >= 8,
                  let entries = try? bytes.boxes(in: stsd.content.lowerBound + 8..<stsd.end)
            else { continue }
            for entry in entries {
                if let found = found(entry.type) { return found }
                // Encrypted entries name their real format inside sinf/frma.
                if entry.type == "enca", entry.end - entry.start > 36,
                   let sinf = try? bytes.box("sinf", in: entry.start + 36..<entry.end),
                   let frma = try? bytes.box("frma", in: sinf.content), frma.content.count >= 4,
                   let format = try? bytes.fourCC(at: frma.content.lowerBound),
                   let found = found(format) {
                    return found
                }
            }
        }
        return nil
    }

    private static func found(_ entry: String) -> Found? {
        switch entry {
        case "mp4a": Found(codec: .aac, isAtmos: false)
        case "fLaC": Found(codec: .flac, isAtmos: false)
        case "alac": Found(codec: .alac, isAtmos: false)
        case "ec-3", "ac-4": Found(codec: .eac3, isAtmos: true)
        case "ac-3": Found(codec: .ac3, isAtmos: false)
        case "Opus": Found(codec: .opus, isAtmos: false)
        case ".mp3": Found(codec: .mp3, isAtmos: false)
        default: nil
        }
    }

    /// The moov box, wherever it sits; capped, since only its sample entries matter.
    private static func moov(of file: URL) -> [UInt8]? {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        let length = (try? handle.seekToEnd()) ?? 0
        var offset: UInt64 = 0
        while offset + 8 <= length {
            try? handle.seek(toOffset: offset)
            guard let head = try? handle.read(upToCount: 16), head.count >= 8 else { return nil }
            let bytes = [UInt8](head)
            guard let (type, stated, header) = try? bytes.boxHeader(at: 0) else { return nil }
            let size = stated == 0 ? length - offset : stated
            guard size >= UInt64(header) else { return nil }
            if type == "moov" {
                let wanted = min(size - UInt64(header), 8 * 1024 * 1024)
                try? handle.seek(toOffset: offset + UInt64(header))
                guard let data = try? handle.read(upToCount: Int(wanted)) else { return nil }
                return [UInt8](data)
            }
            offset += size
        }
        return nil
    }
}

extension StreamQuality {
    /// This quality corrected by what the file turned out to hold. A lossy file never
    /// keeps the depth or bitrate of the lossless one it replaced.
    func corrected(by found: MP4AudioProbe.Found) -> StreamQuality {
        guard found.codec != codec || found.isAtmos != isAtmos else { return self }
        var quality = self
        let brokePromise = (isLossless || isAtmos) && !found.isAtmos
            && [.aac, .mp3, .opus, .ac3].contains(found.codec)
        quality.codec = found.codec
        quality.isAtmos = found.isAtmos
        if !quality.isLossless { quality.bitDepth = nil }
        if brokePromise { quality.bitrate = nil }
        return quality
    }
}
