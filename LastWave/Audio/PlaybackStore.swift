import Foundation

/// Remembers the queue and position between launches.
@MainActor
final class PlaybackStore {
    private struct Position: Codable {
        var entry: QueueEntry.ID?
        var seconds: TimeInterval
    }

    private let queueFile: URL
    private let positionFile: URL
    private var pending: Task<Void, Never>?

    init(folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        queueFile = folder.appending(path: "queue.json")
        positionFile = folder.appending(path: "position.json")
    }

    func load() -> (queue: PlayQueue, position: TimeInterval)? {
        guard let queue = (try? Data(contentsOf: queueFile)).flatMap({ try? JSONDecoder().decode(PlayQueue.self, from: $0) }) else { return nil }
        let saved = (try? Data(contentsOf: positionFile)).flatMap { try? JSONDecoder().decode(Position.self, from: $0) }
        guard saved?.entry == queue.current?.id else { return (queue, 0) }
        let seconds = max(0, saved?.seconds ?? 0)
        // A position saved at or past the end (killed in the end-of-track race) restarts
        // the same song instead of seeking past it and advancing to the next.
        if let length = queue.current?.track.duration, length > 0, seconds >= length { return (queue, 0) }
        return (queue, seconds)
    }

    /// Waits a moment, so a burst of edits is written once.
    func save(_ queue: PlayQueue) {
        pending?.cancel()
        pending = Task { [queueFile] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await Self.write(queue, to: queueFile)
        }
    }

    func save(position: TimeInterval, of entry: QueueEntry.ID?) {
        try? JSONEncoder().encode(Position(entry: entry, seconds: position)).write(to: positionFile, options: .atomic)
    }

    /// Off the main thread: a long queue takes a while to encode.
    private nonisolated static func write(_ queue: PlayQueue, to file: URL) async {
        try? JSONEncoder().encode(queue).write(to: file, options: .atomic)
    }
}
