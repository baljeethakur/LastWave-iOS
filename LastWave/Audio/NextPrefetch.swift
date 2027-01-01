import Foundation

/// When the song after this one should be (re)checked before its turn.
///
/// The next song is already resolved as soon as the current one starts, so a
/// skip or a short song finds it waiting. Two cases still left a delay at the
/// join: that early resolve failed (and was never retried until the song's
/// turn, when it resolved fresh in front of the listener), or it succeeded so
/// long ago that its stream address may have died during a long current song.
/// Both are fixed by one more check near the end, while there is still time
/// for a slow addon (they may take up to their 30-second deadline).
enum NextPrefetch {
    enum Action: Equatable {
        case none
        /// No prepared next song: resolve it now, past the suspect mark.
        case retry
        /// A prepared next song whose address is old: resolve it again, fresh.
        case refresh
    }

    /// Start the near-end check this long before the current song ends.
    static let window: TimeInterval = 75
    /// A stream address older than this is rechecked. Matches the addon
    /// stream cache lifetime, so a refresh really asks again.
    static let staleAfter: TimeInterval = 120

    static func action(
        remaining: TimeInterval,
        hasUpcoming: Bool,
        isPreloading: Bool,
        upcomingAge: TimeInterval?,
        expiresIn: TimeInterval?,
        alreadyAttempted: Bool
    ) -> Action {
        guard remaining > 0, remaining <= window, !isPreloading, !alreadyAttempted else { return .none }
        guard hasUpcoming else { return .retry }
        if let expiresIn, expiresIn <= window { return .refresh }
        if let upcomingAge, upcomingAge > staleAfter { return .refresh }
        return .none
    }
}
