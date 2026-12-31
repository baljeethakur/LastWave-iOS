import Testing
@testable import LastWave

struct DrySourceTests {
    private func facts(
        position: Double = 30, expected: Double = 200, audible: Double? = 4,
        buffered: Double? = 30, attempts: Int = 0
    ) -> DrySource.Facts {
        DrySource.Facts(
            wantsPlay: true, isPodcast: false, isSeeking: false, isMixing: false,
            sleepEndsTrack: false, position: position, expectedDuration: expected,
            secondsSinceAudible: audible, bufferedEnd: buffered, attempts: attempts
        )
    }

    @Test func silencePastTheLimitIsDry() {
        #expect(DrySource.isSilent(facts()))
        #expect(!DrySource.isSilent(facts(audible: 2)))
        #expect(!DrySource.isSilent(facts(audible: nil)))
    }

    @Test func waitingAtTheBufferedEndIsDry() {
        #expect(DrySource.isWaitingDry(facts()))
        #expect(!DrySource.isWaitingDry(facts(buffered: 90)))
    }

    @Test func endingsAreNotPreviews() {
        #expect(!DrySource.endedEarly(facts(position: 195)))
        #expect(DrySource.endedEarly(facts()))
        var sleep = facts(); sleep.sleepEndsTrack = true
        #expect(!DrySource.endedEarly(sleep))
        var podcast = facts(); podcast.isPodcast = true
        #expect(!DrySource.isSilent(podcast))
        #expect(!DrySource.endedEarly(facts(attempts: DrySource.maxRecoveries)))
    }

    @Test func driedLosslessIsAskedLossy() {
        #expect(DrySource.quality(.atmos, driedLossless: true) == .high)
        #expect(DrySource.quality(.lossless, driedLossless: true) == .high)
        #expect(DrySource.quality(.lossless, driedLossless: false) == .lossless)
        #expect(DrySource.quality(.low, driedLossless: true) == .low)
    }
}
