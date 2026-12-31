import Testing
@testable import LastWave

struct MP4AudioProbeTests {
    @Test func fixturesAreReadByTheirSampleEntry() throws {
        #expect(MP4AudioProbe.probe(try Fixture.url("aac-clear")) == .init(codec: .aac, isAtmos: false))
        #expect(MP4AudioProbe.probe(try Fixture.url("flac-clear")) == .init(codec: .flac, isAtmos: false))
        #expect(MP4AudioProbe.probe(try Fixture.url("aac-cenc")) == .init(codec: .aac, isAtmos: false))
        #expect(MP4AudioProbe.probe(try Fixture.url("flac-cenc")) == .init(codec: .flac, isAtmos: false))
    }

    @Test(arguments: [
        ("ec-3", StreamQuality.Codec.eac3, true), ("ac-4", .eac3, true), ("ac-3", .ac3, false),
        ("alac", .alac, false), ("mp4a", .aac, false),
    ] as [(String, StreamQuality.Codec, Bool)])
    func spatialAndLosslessEntries(entry: String, codec: StreamQuality.Codec, atmos: Bool) {
        let stsd = box("stsd", number(0) + number(1), box(entry, [UInt8](repeating: 0, count: 36)))
        let moov = box("trak", box("mdia", box("minf", box("stbl", stsd))))
        #expect(MP4AudioProbe.probe(moov: moov) == .init(codec: codec, isAtmos: atmos))
    }

    @Test func garbageIsUnknown() {
        #expect(MP4AudioProbe.probe(moov: [1, 2, 3]) == nil)
        #expect(MP4AudioProbe.probe(moov: box("free", [0, 0, 0, 0])) == nil)
    }

    @Test func aLossyFileNeverKeepsTheLosslessLabel() {
        let promised = StreamQuality(codec: .eac3, bitDepth: 24, sampleRate: 48_000, bitrate: 768_000, isAtmos: true)
        let corrected = promised.corrected(by: .init(codec: .aac, isAtmos: false))
        #expect(corrected.codec == .aac)
        #expect(!corrected.isAtmos)
        #expect(corrected.bitDepth == nil)
        #expect(corrected.bitrate == nil)
        #expect(corrected.badge == "AAC")

        let savedAsAAC = StreamQuality(codec: .aac, bitrate: 256_000)
        #expect(savedAsAAC.corrected(by: .init(codec: .flac, isAtmos: false)).codec == .flac)
        #expect(StreamQuality(codec: .ac3).badge == "Dolby")
    }
}
