import Foundation
import Observation

/// Loads plays and turns them into numbers. Keeps what it had on screen until the new numbers are there.
@MainActor
@Observable
final class StatsModel {
    struct Key: Hashable, Sendable {
        var source: StatsSource
        /// Whose plays: another login must not show the numbers of the one before.
        var username: String?
        var range: StatsRange
    }

    struct Snapshot: Sendable {
        var stats: ListeningStats
        var isComplete: Bool
        var savedAt: Date?
    }

    private(set) var snapshots: [Key: Snapshot] = [:]
    private(set) var failures: [Key: String] = [:]

    func load(
        _ key: Key, from listens: any ListenHistoryProviding, refresh: Bool = false, now: Date = .now,
        calendar: Calendar = .current, known: [String: Track] = [:]
    ) async {
        failures[key] = nil
        let since = key.range.historyStart(now: now, calendar: calendar)
        do {
            var history = try await listens.history(from: key.source, since: since, refresh: refresh)
            // A play a service only names becomes playable when the library knows it.
            if !known.isEmpty {
                history.listens = history.listens.map { listen in
                    guard listen.trackID == nil,
                          let track = known[SongFinder.key(title: listen.title, artist: listen.artist)]
                    else { return listen }
                    var filled = listen
                    filled.trackID = track.id
                    filled.artworkURL = filled.artworkURL ?? track.artworkURL
                    return filled
                }
            }
            let listens = history.listens
            let isComplete = history.isComplete
            let results = await Task.detached(priority: .userInitiated) {
                let dataStart = isComplete ? since : listens.last?.startedAt ?? since
                // The other ranges these plays cover come along, so switching to them needs no wait.
                return StatsRange.allCases
                    .filter { range in
                        let start = range.historyStart(now: now, calendar: calendar)
                        return start == since || (isComplete && start > since)
                    }
                    .map { ListeningStats(listens, range: $0, calendar: calendar, now: now, since: dataStart) }
            }.value
            guard !Task.isCancelled else { return }
            for stats in results {
                let key = Key(source: key.source, username: key.username, range: stats.range)
                snapshots[key] = Snapshot(stats: stats, isComplete: history.isComplete, savedAt: history.savedAt)
            }
        } catch {
            if !Task.isCancelled { failures[key] = error.localizedDescription }
        }
    }
}
