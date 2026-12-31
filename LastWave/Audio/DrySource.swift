import Foundation

/// A provider that served a short preview under a full-length header: the clock
/// runs on silence, waits at the end of what arrived, or the song simply ends
/// far too soon. Ported from the Kotlin app's dry-source recovery.
enum DrySource {
    /// Silence this long, while supposedly playing, is a dry source.
    static let silenceLimit: TimeInterval = 3
    /// Less than this much song left is an ending, not a preview.
    static let tailLimit: TimeInterval = 10
    static let maxRecoveries = 2

    struct Facts {
        var wantsPlay: Bool
        var isPodcast: Bool
        var isSeeking: Bool
        var isMixing: Bool
        var sleepEndsTrack: Bool
        var position: TimeInterval
        var expectedDuration: TimeInterval
        var secondsSinceAudible: TimeInterval?
        var bufferedEnd: TimeInterval?
        var attempts: Int
    }

    private static func plausible(_ facts: Facts) -> Bool {
        facts.wantsPlay && !facts.isPodcast && !facts.isSeeking && !facts.isMixing && !facts.sleepEndsTrack
            && facts.expectedDuration > 0
            && facts.expectedDuration - facts.position > tailLimit
            && facts.attempts < maxRecoveries
    }

    /// Playing, but nothing audible has passed the tap for a while.
    static func isSilent(_ facts: Facts) -> Bool {
        plausible(facts) && facts.position > silenceLimit
            && (facts.secondsSinceAudible ?? 0) > silenceLimit
    }

    /// Waiting for more audio at the end of everything that arrived.
    static func isWaitingDry(_ facts: Facts) -> Bool {
        plausible(facts) && facts.bufferedEnd.map { $0 <= facts.position + 0.5 } == true
    }

    /// The item ended with most of the song still to go.
    static func endedEarly(_ facts: Facts) -> Bool { plausible(facts) }

    /// A track that dried up as lossless is asked for lossy next time.
    static func quality(_ wanted: AudioQuality, driedLossless: Bool) -> AudioQuality {
        guard driedLossless else { return wanted }
        return switch wanted {
        case .lossless, .hiRes, .atmos: .high
        case .low, .high: wanted
        }
    }
}
