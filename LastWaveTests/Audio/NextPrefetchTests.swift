import Foundation
import Testing
@testable import LastWave

struct NextPrefetchTests {
    private func action(
        remaining: TimeInterval = 60, hasUpcoming: Bool = false, isPreloading: Bool = false,
        age: TimeInterval? = nil, expiresIn: TimeInterval? = nil, attempted: Bool = false
    ) -> NextPrefetch.Action {
        NextPrefetch.action(
            remaining: remaining, hasUpcoming: hasUpcoming, isPreloading: isPreloading,
            upcomingAge: age, expiresIn: expiresIn, alreadyAttempted: attempted
        )
    }

    @Test func failedPreloadRetriesNearTheEnd() {
        #expect(action() == .retry)
        #expect(action(remaining: 200) == .none)
        #expect(action(attempted: true) == .none)
        #expect(action(isPreloading: true) == .none)
    }

    @Test func staleOrExpiringUpcomingRefreshes() {
        #expect(action(hasUpcoming: true, age: 300) == .refresh)
        #expect(action(hasUpcoming: true, age: 10, expiresIn: 30) == .refresh)
        #expect(action(hasUpcoming: true, age: 10, expiresIn: 600) == .none)
    }

    @Test func windowIsNextFiveNearestFirst() {
        var queue = PlayQueue()
        queue.replace(with: (1...8).map { Track(id: "\($0)", title: "\($0)", artists: [ArtistRef(name: "T")]) }, startingAt: 1)
        #expect(queue.upcomingIndices(limit: 5) == [2, 3, 4, 5, 6])
        queue.repeatMode = .one
        #expect(queue.upcomingIndices(limit: 5) == [1])
        queue.repeatMode = .all
        queue.select(6)
        #expect(queue.upcomingIndices(limit: 5) == [7, 0, 1, 2, 3])
        queue.repeatMode = .off
        #expect(queue.upcomingIndices(limit: 5) == [7])
    }
}
