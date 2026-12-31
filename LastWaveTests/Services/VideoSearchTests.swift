import Foundation
import Testing
@testable import LastWave

struct VideoSearchTests {
    @Test func videoPagePinsEveryUploadAndPages() {
        let json = """
        {"contents":{"musicShelfRenderer":{"contents":[
          {"musicResponsiveListItemRenderer":{"flexColumns":[
            {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Creator Upload","navigationEndpoint":{"watchEndpoint":{"videoId":"abc12345678"}}}]}}},
            {"musicResponsiveListItemFlexColumnRenderer":{"text":{"runs":[{"text":"Some Creator"}]}}}
          ],"overlay":{"musicItemThumbnailOverlayRenderer":{"content":{"musicPlayButtonRenderer":{"playNavigationEndpoint":{"watchEndpoint":{"videoId":"abc12345678"}}}}}}}}},
          {"continuationItemRenderer":{"continuationEndpoint":{"continuationCommand":{"token":"NEXT"}}}}
        ]}}}
        """
        let page = MusicParser.videoPage(JSONNode(Data(json.utf8)))
        #expect(page.tracks.count == 1)
        #expect(page.tracks.first?.isVideo == true)
        #expect(page.tracks.first?.startsInVideoMode == true)
        #expect(page.continuation == "NEXT")
    }

    @Test func oldQueuedTracksStillDecode() throws {
        let json = #"{"id":"abc12345678","title":"Song","artists":[],"isExplicit":false,"isVideo":true}"#
        let track = try JSONDecoder().decode(Track.self, from: Data(json.utf8))
        #expect(track.startsInVideoMode == false)
        #expect(track.isVideo)
    }

    @MainActor
    @Test func pinnedStartsInVideoAndMovingOnResets() async {
        let model = SongVideoModel()
        var pinned = Track(id: "abc12345678", title: "Video", artists: [])
        pinned.startsInVideoMode = true
        let entry = QueueEntry(track: pinned)
        model.follow(entry)
        #expect(model.mode == .video)
        model.follow(QueueEntry(track: Track(id: "def12345678", title: "Song", artists: [])))
        #expect(model.mode == .song)

        struct NoVideo: VideoProviding {
            func video(for track: Track) async throws -> MusicVideo { throw LastWaveError.notFound("none") }
        }
        let song = QueueEntry(track: Track(id: "ghi12345678", title: "Song", artists: []))
        await model.choose(.video, for: song, provider: NoVideo())
        #expect(model.mode == .song)
        #expect(model.unavailableEntryID == song.id)
    }
}
