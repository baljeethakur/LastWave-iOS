import Testing
@testable import LastWave

private struct FinderCatalog: MusicCatalog {
    var songs: [Track] = []
    var videos: [Track] = []
    let searches = Mutex(0)

    func home(continuation: String?) async throws -> HomePage { HomePage(shelves: []) }
    func search(_ query: String, scope: SearchScope) async throws -> SearchResults {
        searches.withLock { $0 += 1 }
        var results = SearchResults()
        results.tracks = songs
        results.videos = videos
        return results
    }
    func suggestions(for query: String) async throws -> [String] { [] }
    func album(id: String) async throws -> AlbumDetail { throw LastWaveError.notFound(id) }
    func artist(id: String) async throws -> ArtistDetail { throw LastWaveError.notFound(id) }
    func playlist(id: String) async throws -> PlaylistDetail { throw LastWaveError.notFound(id) }
    func radio(for track: Track) async throws -> [Track] { [] }
}

private func track(_ id: String, _ title: String, by artist: String, album: String? = nil, duration: Double = 200) -> Track {
    Track(id: id, title: title, artists: [ArtistRef(name: artist)],
          album: album.map { AlbumRef(id: nil, title: $0) }, duration: duration)
}

struct SongFinderTests {
    @Test func theAskedForLanguageOutranksItsDubs() {
        let hindi = track("hi", "Chaleya (Hindi)", by: "Arijit Singh")
        let tamil = track("ta", "Chaleya (Tamil)", by: "Arijit Singh")
        let plain = track("pl", "Chaleya", by: "Arijit Singh")
        let asked = ImportedRow(title: "Chaleya (Hindi)", artist: "Arijit Singh", duration: 200)
        #expect(SongFinder.best([tamil, plain, hindi], for: asked)?.id == "hi")
        let unasked = ImportedRow(title: "Chaleya", artist: "Arijit Singh", duration: 200)
        #expect(SongFinder.best([tamil, plain], for: unasked)?.id == "pl")
    }

    @Test func forgivingTierKeepsTheSameTakeOnly() {
        let row = ImportedRow(title: "Kesariya Reprise", artist: "Arijit Singh", duration: 200)
        let live = track("live", "Kesariya (Live)", by: "Someone Else")
        let dub = track("dub", "Kesariya (Tamil)", by: "Someone Else")
        let far = track("far", "Kesariya", by: "Someone Else", duration: 400)
        let close = track("close", "Kesariya", by: "Someone Else")
        #expect(SongFinder.forgivingBest([live, dub, far], for: row) == nil)
        #expect(SongFinder.forgivingBest([live, close], for: row)?.id == "close")
    }

    @Test func aKnownSongNeedsNoSearch() async throws {
        let catalog = FinderCatalog()
        let known = track("known", "Kesariya", by: "Arijit Singh")
        let finder = SongFinder(catalog: catalog, known: [SongFinder.key(title: "Kesariya", artist: "Arijit Singh"): known])
        let found = try await finder.find(ImportedRow(title: "Kesariya", artist: "Pritam, Arijit Singh"))
        #expect(found?.id == "known")
        #expect(catalog.searches.withLock { $0 } == 0)
    }

    @Test func forgivingTierRunsAfterStrictSearchesFail() async throws {
        let catalog = FinderCatalog(songs: [track("close", "Kesariya", by: "Someone Else")])
        let finder = SongFinder(catalog: catalog)
        let found = try await finder.find(ImportedRow(title: "Kesariya Reprise", artist: "Arijit Singh", duration: 200))
        #expect(found?.id == "close")
    }
}
