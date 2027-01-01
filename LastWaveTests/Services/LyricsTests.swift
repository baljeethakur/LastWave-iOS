import Foundation
import Testing
@testable import LastWave

struct LRCParserTests {
    @Test func lineTimesRunToTheNextLine() {
        let lines = LRCParser.lines(from: "[ar: Someone]\n[00:05.5]Hello\n[00:08.250]\n[01:05.43]World\n")
        #expect(lines.map(\.text) == ["Hello", "World"])
        #expect(lines.map(\.start) == [5.5, 65.43])
        #expect(lines[0].end == 8.25)
        #expect(lines[1].end > lines[1].start)
        #expect(lines.map(\.id) == [0, 1])
    }

    @Test func repeatedLinesAndOffsets() {
        // A positive offset shows the lines sooner, a negative one later.
        let lines = LRCParser.lines(from: "[offset:500]\n[00:10.00][00:30.00]Chorus\n[00:20.00]Verse")
        #expect(lines.map(\.text) == ["Chorus", "Verse", "Chorus"])
        #expect(lines.map(\.start) == [9.5, 19.5, 29.5])
        let later = LRCParser.lines(from: "[offset:-500]\n[00:00.20]Intro\n[00:10.00]Hello")
        #expect(abs(later[0].start - 0.7) < 0.0001 && later[1].start == 10.5)
        let sooner = LRCParser.lines(from: "[offset:+500]\n[00:00.20]Intro\n[00:10.00]Hello")
        #expect(sooner.map(\.start) == [0, 9.5])
    }

    @Test func anOffsetMovesTheWordsWithTheirLine() {
        let lines = LRCParser.lines(from: "[offset:500]\n[00:10.00]<00:10.00>Hello <00:11.00>world\n[00:12.00]Next")
        #expect(lines[0].start == 9.5)
        #expect(lines[0].end == 11.5)
        #expect(lines[0].words.map(\.start) == [9.5, 10.5])
        #expect(lines[0].words.map(\.end) == [10.5, 11.5])
    }

    @Test func wordTimesAndJoins() {
        let lines = LRCParser.lines(from: "[00:10.00]<00:10.00>Hello <00:10.50>with<00:11.00>drawals\n[00:12.00]Next")
        #expect(lines[0].text == "Hello withdrawals")
        #expect(lines[0].words == [
            LyricWord(text: "Hello", start: 10, end: 10.5),
            LyricWord(text: "with", start: 10.5, end: 11),
            LyricWord(text: "drawals", start: 11, end: 12, joinsPrevious: true),
        ])
        #expect(lines[1].words.isEmpty)
    }

    @Test func aBackingRowDoesNotEndTheLead() {
        let lines = LRCParser.lines(from: "[00:02.00]<00:02.00>Go <00:04.00>on\n[00:03.00]<00:03.00>(ooh)\n[00:08.00]Next")
        #expect(lines.map(\.role) == [.lead, .background, .lead])
        #expect(lines[0].end == 8)
        #expect(lines[0].words.last?.end == 8)
        #expect(lines[1].text == "ooh")
        #expect(lines[1].words.map(\.text) == ["ooh"])
    }

    @Test func untimedAllZeroLyricsArePlainNotSynced() {
        let zero = LRCParser.lines(from: "[00:00.00]First\n[00:00.00]Second\n[00:00.00]Third")
        #expect(Lyrics(zero, from: .lrclib)?.sync == Optional(Lyrics.Sync.none))
        // A timed credit footer does not make untimed sung lines synced.
        let withFooter = zero + [LyricLine(id: 3, text: "Written by Someone", start: 200, end: 205)]
        #expect(!Lyrics.hasSyncTimestamps(withFooter))
        // One sung line, or any positive line or word start, still counts as timed.
        #expect(Lyrics.hasSyncTimestamps(Array(zero.prefix(1))))
        #expect(Lyrics.hasSyncTimestamps(zero + [LyricLine(id: 3, text: "Later", start: 5, end: 8)]))
        var wordTimed = zero
        wordTimed[1].words = [LyricWord(text: "Second", start: 2, end: 3)]
        #expect(Lyrics.hasSyncTimestamps(wordTimed))
        let timed = LRCParser.lines(from: "[00:00.00]First\n[00:05.00]Second")
        #expect(Lyrics(timed, from: .lrclib)?.sync == .line)
    }

    @Test func creditsAreDropped() {
        let lines = LRCParser.lines(from: "[00:00.00]作词 : 某人\n[00:01.00]Written by Someone\n[00:02.00]Words that I wrote by the sea\n")
        #expect(lines.map(\.text) == ["Words that I wrote by the sea"])
    }
}

struct LyricsRepositoryTests {
    private static let api = """
    {"durationMs":20000,"syncType":"word","lines":[
      {"start":10000,"end":12000,"text":"I'm goin' home","isBg":false,"words":[
        {"text":"I'm ","start":10000},{"text":"go","start":10500},{"text":"in' ","start":10700,"end":11900},{"text":"home","start":11000}]},
      {"start":11000,"text":"(ooh)","isBg":true,"vocalist":"v2"},
      {"start":15000,"text":"You too","vocalist":"v2","romanized":"yu tu"},
      {"start":16000,"text":"  "}]}
    """

    private let track = stubTrack("Song Name", by: "Artist", album: "Album", duration: 200)

    @Test func apiLyricsAreJoinedAndClosed() throws {
        let lyrics = try #require(try LastWaveLyrics.parse(Data(Self.api.utf8)))
        #expect(lyrics.sync == .word)
        #expect(lyrics.lines.map(\.role) == [.lead, .background, .duet])
        #expect(lyrics.lines.map(\.end) == [12, 20, 20])
        #expect(lyrics.lines[2].romanized == "yu tu")
        let words = lyrics.lines[0].words
        #expect(words.map(\.text) == ["I'm", "go", "in'", "home"])
        #expect(words.map(\.joinsPrevious) == [false, false, true, false])
        #expect(words.map(\.end) == [10.5, 10.7, 11, 12])
    }

    @Test func theAPIComesFirstAndIsAskedOnce() async throws {
        let server = ServiceStub { _ in .init(body: Self.api) }
        let folder = temporaryFolder()
        let first = LyricsRepository(fetch: server.fetch, folder: folder)
        #expect(try await first.lyrics(for: track)?.source == "LastWave Lyrics")
        let relaunched = LyricsRepository(fetch: server.fetch, folder: folder)
        #expect(try await relaunched.lyrics(for: track)?.sync == .word)
        let requests = server.requests(to: "/")
        #expect(requests.count == 1)
        let query = requests.first?.url?.query() ?? ""
        #expect(query.contains("title=Song%20Name") && query.contains("yt_id=abc123def45") && query.contains("duration=200"))
    }

    @Test func lrclibFillsInWithTheRightSong() async throws {
        let server = ServiceStub { request in
            guard request.url?.path == "/api/search" else { return .init(status: 404) }
            return .init(body: """
            [{"trackName":"Song Name (Live)","artistName":"Artist","duration":200,"syncedLyrics":"[00:01.00]Wrong"},
             {"trackName":"Song Name","artistName":"Artist","duration":201,"plainLyrics":"Plain"},
             {"trackName":"Song Name","artistName":"Artist","duration":225,"syncedLyrics":"[00:01.00]Far"},
             {"trackName":"Song Name","artistName":"Artist","duration":203,"syncedLyrics":"[00:01.00]Right"}]
            """)
        }
        let lyrics = try await LyricsRepository(fetch: server.fetch, folder: temporaryFolder()).lyrics(for: track)
        #expect(lyrics?.lines.map(\.text) == ["Right"])
        #expect(lyrics?.source == "LRCLIB")
    }

    @Test func missesAreRememberedAndFailuresAreNot() async throws {
        let isDown = Mutex(true)
        let server = ServiceStub { _ in .init(status: isDown.withLock { $0 } ? 503 : 404) }
        let repository = LyricsRepository(fetch: server.fetch, folder: temporaryFolder())
        await #expect(throws: LastWaveError.http(status: 503)) { try await repository.lyrics(for: track) }
        isDown.withLock { $0 = false }
        #expect(try await repository.lyrics(for: track) == nil)
        let asked = server.requests(to: "/").count
        #expect(try await repository.lyrics(for: track) == nil)
        #expect(server.requests(to: "/").count == asked)
    }

    @Test func theCacheKeepsToItsLimit() async throws {
        let server = ServiceStub { _ in .init(body: Self.api) }
        let folder = temporaryFolder()
        let repository = LyricsRepository(fetch: server.fetch, folder: folder, sizeLimit: 5_000)
        for index in 0..<20 { _ = try await repository.lyrics(for: stubTrack("Song", by: "Artist", id: "id-\(index)")) }
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey])
        let size = try files.reduce(0) { try $0 + ($1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
        #expect(!files.isEmpty && size <= 5_000)
    }
}
