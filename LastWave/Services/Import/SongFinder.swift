import Foundation

/// Finds a song from somewhere else on YouTube Music.
struct SongFinder: Sendable {
    let catalog: any MusicCatalog
    /// Songs the library already knows, by normalised title and artist, so a song
    /// that was resolved before is not searched for again.
    var known: [String: Track] = [:]

    @MainActor
    static func knownTracks(in library: any LibraryStoring) -> [String: Track] {
        var known: [String: Track] = [:]
        let tracks = library.liked + library.playlists.flatMap(\.tracks) + library.history.map(\.track)
        for track in tracks {
            for artist in [track.artistLine, track.primaryArtist] {
                let key = key(title: track.title, artist: artist)
                if known[key] == nil { known[key] = track }
            }
        }
        return known
    }

    static func key(title: String, artist: String) -> String {
        "\(SongMatcher.normalize(title))|\(SongMatcher.normalize(artist))"
    }

    func find(_ row: ImportedRow) async throws -> Track? {
        if let id = row.videoID?.trimmingCharacters(in: .whitespaces), !id.isEmpty,
           let track = try await catalog.track(id: id) { return track }
        guard !row.title.isEmpty else { return nil }
        if let track = known[Self.key(title: row.title, artist: row.artist)] { return track }
        for name in SongMatcher.creditSeparators.split(row.artist) {
            if let track = known[Self.key(title: row.title, artist: name)] { return track }
        }

        let queries = SongMatcher.queries(for: SongIdentity(row, artist: row.artist))
        var pool: [Track] = []
        var seen: Set<Track.ID> = []
        func remember(_ tracks: [Track]) {
            for track in tracks where seen.insert(track.id).inserted { pool.append(track) }
        }
        for query in queries.prefix(3) {
            let found = try await catalog.search(query, scope: .songs).tracks
            remember(found)
            if let track = Self.best(found, for: row) { return track }
        }
        // Some songs are there as videos only.
        if let query = queries.first {
            let found = try await catalog.search(query, scope: .videos).videos
            remember(found)
            if let track = Self.best(found, for: row) { return track }
        }
        // Nothing passed the strict rules; a same-take, same-language candidate that
        // shares a title word is still better than losing the song.
        return Self.forgivingBest(pool, for: row)
    }

    static func best(_ found: [Track], for row: ImportedRow) -> Track? {
        let rated = found.prefix(10).compactMap { track -> (track: Track, score: Int)? in
            let song = SongIdentity(track)
            // Plain lists often name no artist. The title still has to fit.
            return SongMatcher.score(song, for: SongIdentity(row, artist: row.artist.isEmpty ? song.artist : row.artist))
                .map { (track, $0 + languageBonus(candidate: song, for: row)) }
        }
        return rated.max { $0.score < $1.score }?.track
    }

    /// A named dub is demoted when no language was asked for, and the asked-for
    /// language outranks its dubs. Title only on the wanted side, as in the Kotlin app.
    static func languageBonus(candidate: SongIdentity, for row: ImportedRow) -> Int {
        let wanted = SongMatcher.languages(in: row.title)
        let context = "\(candidate.title) \(candidate.album)"
        if wanted.isEmpty {
            return SongMatcher.namedLanguages(in: context).isEmpty ? 0 : -300
        }
        return SongMatcher.languages(in: context).isDisjoint(with: wanted) ? 0 : 400
    }

    static func forgivingBest(_ pool: [Track], for row: ImportedRow) -> Track? {
        let song = SongIdentity(row, artist: row.artist)
        let wantedTokens = SongMatcher.tokens(song.title)
            .union(SongMatcher.parse(song.title, artist: song.artist, album: song.album).words)
            .filter { $0.count >= 2 }
        let artistTokens = SongMatcher.tokens(song.artist)
        let wantedTakes = SongMatcher.takes(song.title, ignoring: artistTokens).subtracting(["reprise", "version"])
        let candidates = pool.enumerated().filter { _, track in
            let found = SongIdentity(track)
            if SongMatcher.languageConflict(song.title, "\(found.title) \(found.album)") { return false }
            // A named dub is never the plain song that was asked for.
            if SongMatcher.languages(in: song.title).isEmpty,
               !SongMatcher.namedLanguages(in: "\(found.title) \(found.album)").isEmpty { return false }
            if song.duration > 0, found.duration > 0, abs(song.duration - found.duration) > 30 { return false }
            guard SongMatcher.takes(found.title, ignoring: artistTokens).subtracting(["reprise", "version"]) == wantedTakes else { return false }
            if !SongMatcher.tokens(found.title).isDisjoint(with: wantedTokens) { return true }
            return wantedTokens.isEmpty
                && SongMatcher.sharesArtist(candidateTitle: found.title, candidateArtist: found.artist, wantedArtist: song.artist)
        }
        return candidates.max { first, second in
            let a = rank(first.element, at: first.offset, for: row, song: song, wantedTokens: wantedTokens)
            let b = rank(second.element, at: second.offset, for: row, song: song, wantedTokens: wantedTokens)
            for (x, y) in zip(a, b) where x != y { return x < y }
            return a.count < b.count
        }?.element
    }

    private static func rank(
        _ track: Track, at index: Int, for row: ImportedRow, song: SongIdentity, wantedTokens: Set<String>
    ) -> [Int] {
        let found = SongIdentity(track)
        let artist = SongMatcher.isSameArtist(song.artist, found.artist)
            || SongMatcher.sharesArtist(candidateTitle: found.title, candidateArtist: found.artist, wantedArtist: song.artist)
        let candidateTokens = SongMatcher.tokens(found.title)
        let dice = wantedTokens.isEmpty || candidateTokens.isEmpty ? 0
            : 200 * wantedTokens.intersection(candidateTokens).count / (wantedTokens.count + candidateTokens.count)
        let offBy = song.duration > 0 && found.duration > 0 ? abs(song.duration - found.duration) : 0
        return [languageBonus(candidate: found, for: row), artist ? 1 : 0, dice, -offBy, -index]
    }
}

private extension SongIdentity {
    init(_ row: ImportedRow, artist: String) {
        self.init(title: row.title, artist: artist, album: row.album ?? "", duration: row.duration ?? 0)
    }
}
