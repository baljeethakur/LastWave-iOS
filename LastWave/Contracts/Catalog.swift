import Foundation

struct ArtistRef: Codable, Hashable, Sendable {
    /// Catalogue browse ID; nil when only the name is known.
    var id: String?
    var name: String
}

struct AlbumRef: Codable, Hashable, Sendable {
    var id: String?
    var title: String
}

struct PodcastRef: Codable, Hashable, Sendable {
    var id: String?
    var title: String
}

struct Track: Codable, Hashable, Identifiable, Sendable {
    /// YouTube video ID.
    var id: String
    var title: String
    var artists: [ArtistRef]
    var album: AlbumRef?
    var duration: TimeInterval?
    var artworkURL: URL?
    var isExplicit = false
    var isVideo = false
    /// Chosen as this exact upload from Videos search: plays that upload, in video
    /// mode, and is never substituted by a download, addon or rematch.
    var startsInVideoMode = false
    var isrc: String?
    /// Set for episodes of podcasts, which are never scrobbled, mixed or followed by radio.
    var podcast: PodcastRef?

    init(
        id: String, title: String, artists: [ArtistRef], album: AlbumRef? = nil, duration: TimeInterval? = nil,
        artworkURL: URL? = nil, isExplicit: Bool = false, isVideo: Bool = false, startsInVideoMode: Bool = false,
        isrc: String? = nil, podcast: PodcastRef? = nil
    ) {
        self.id = id
        self.title = title
        self.artists = artists
        self.album = album
        self.duration = duration
        self.artworkURL = artworkURL
        self.isExplicit = isExplicit
        self.isVideo = isVideo
        self.startsInVideoMode = startsInVideoMode
        self.isrc = isrc
        self.podcast = podcast
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        artists = try container.decode([ArtistRef].self, forKey: .artists)
        album = try container.decodeIfPresent(AlbumRef.self, forKey: .album)
        duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration)
        artworkURL = try container.decodeIfPresent(URL.self, forKey: .artworkURL)
        isExplicit = try container.decodeIfPresent(Bool.self, forKey: .isExplicit) ?? false
        isVideo = try container.decodeIfPresent(Bool.self, forKey: .isVideo) ?? false
        // Queues saved before Videos search could pin an upload have no such key.
        startsInVideoMode = try container.decodeIfPresent(Bool.self, forKey: .startsInVideoMode) ?? false
        isrc = try container.decodeIfPresent(String.self, forKey: .isrc)
        podcast = try container.decodeIfPresent(PodcastRef.self, forKey: .podcast)
    }

    var artistLine: String { artists.map(\.name).formatted(.list(type: .and, width: .narrow)) }
    var primaryArtist: String { artists.first?.name ?? "" }
}

struct AlbumSummary: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var artists: [ArtistRef]
    var year: String?
    var artworkURL: URL?
    var isExplicit = false
}

struct ArtistSummary: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var name: String
    var subtitle: String?
    var artworkURL: URL?
}

struct PlaylistSummary: Codable, Hashable, Identifiable, Sendable {
    var id: String
    var title: String
    var subtitle: String?
    var artworkURL: URL?
}

enum CatalogItem: Codable, Hashable, Identifiable, Sendable {
    case track(Track)
    case album(AlbumSummary)
    case artist(ArtistSummary)
    case playlist(PlaylistSummary)

    var id: String {
        switch self {
        case .track(let value): "track-\(value.id)"
        case .album(let value): "album-\(value.id)"
        case .artist(let value): "artist-\(value.id)"
        case .playlist(let value): "playlist-\(value.id)"
        }
    }
}

struct Shelf: Codable, Hashable, Identifiable, Sendable {
    enum Style: String, Codable, Sendable {
        /// Compact song rows, several per column.
        case songs
        /// Square cards that scroll sideways.
        case cards
    }

    var id: String
    var title: String
    var subtitle: String?
    var style: Style
    var items: [CatalogItem]
}

struct HomePage: Codable, Hashable, Sendable {
    var shelves: [Shelf]
    /// Pass back to `MusicCatalog.home(continuation:)` for the next page; nil at the end.
    var continuation: String?
}

enum SearchScope: String, CaseIterable, Codable, Hashable, Identifiable, Sendable {
    case all, songs, videos, albums, artists, playlists
    var id: Self { self }
}

struct SearchResults: Codable, Hashable, Sendable {
    var topResult: CatalogItem?
    var tracks: [Track] = []
    var videos: [Track] = []
    var albums: [AlbumSummary] = []
    var artists: [ArtistSummary] = []
    var playlists: [PlaylistSummary] = []
    /// Pass back for the next page of Videos; nil at the end.
    var continuation: String?

    var isEmpty: Bool {
        topResult == nil && tracks.isEmpty && videos.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty
    }
}

struct AlbumDetail: Codable, Hashable, Sendable {
    var summary: AlbumSummary
    var tracks: [Track]
    var description: String?
}

struct ArtistDetail: Codable, Hashable, Sendable {
    var summary: ArtistSummary
    var description: String?
    var topTracks: [Track]
    var shelves: [Shelf]
}

struct PlaylistDetail: Codable, Hashable, Sendable {
    var summary: PlaylistSummary
    var tracks: [Track]
    var description: String?
}

/// Browsing and search. Implemented by `YouTubeCatalog`.
protocol MusicCatalog: Sendable {
    func home(continuation: String?) async throws -> HomePage
    func search(_ query: String, scope: SearchScope) async throws -> SearchResults
    func search(_ query: String, scope: SearchScope, continuation: String?) async throws -> SearchResults
    func suggestions(for query: String) async throws -> [String]
    func album(id: String) async throws -> AlbumDetail
    func artist(id: String) async throws -> ArtistDetail
    func playlist(id: String) async throws -> PlaylistDetail
    /// Endless-play continuation for a song; excludes the song itself.
    func radio(for track: Track) async throws -> [Track]
    /// Nil when the ID is not a song that can be played.
    func track(id: Track.ID) async throws -> Track?
}

extension MusicCatalog {
    func track(id: Track.ID) async throws -> Track? { nil }
    func search(_ query: String, scope: SearchScope) async throws -> SearchResults {
        try await search(query, scope: scope, continuation: nil)
    }
    func search(_ query: String, scope: SearchScope, continuation: String?) async throws -> SearchResults {
        try await search(query, scope: scope)
    }
}
