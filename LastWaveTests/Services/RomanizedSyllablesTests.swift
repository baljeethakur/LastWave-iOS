import Foundation
import Testing
@testable import LastWave

struct RomanizedSyllablesTests {
    private func word(_ text: String, _ start: Double, _ end: Double) -> LyricWord {
        LyricWord(text: text, start: start, end: end)
    }

    @Test func tokenizeSplitsEverySpace() {
        #expect(RomanizedSyllables.tokenize(" ni\u{00A0}hao\tma\u{3000} ") == ["ni", "hao", "ma"])
        #expect(RomanizedSyllables.tokenize("  ") == [])
    }

    @Test func equalCountsKeepSourceTiming() {
        let aligned = RomanizedSyllables.align(
            romanized: "yu tu", source: [word("与", 1, 1.5), word("图", 1.5, 2)], lineStart: 1, lineEnd: 2
        )
        #expect(aligned.map(\.text) == ["yu", "tu"])
        #expect(aligned.map(\.start) == [1, 1.5])
        #expect(aligned.map(\.end) == [1.5, 2])
    }

    @Test func fewerTokensSpreadOverSyllables() {
        let source = [word("a", 0, 0.3), word("b", 0.3, 0.6), word("c", 0.6, 0.9), word("d", 0.9, 1.3)]
        let aligned = RomanizedSyllables.align(romanized: "ni hao", source: source, lineStart: 0, lineEnd: 1.3)
        #expect(aligned.map(\.start) == [0, 0.6])
        #expect(aligned.map(\.end) == [0.6, 1.3])
    }

    @Test func moreTokensSplitASpan() {
        let source = [word("a", 0, 0.6), word("b", 0.6, 1.8)]
        let aligned = RomanizedSyllables.align(romanized: "a b c", source: source, lineStart: 0, lineEnd: 1.8)
        #expect(aligned.map(\.start) == [0, 0.6, 1.2])
    }

    @Test func oneTokenSweepsInPieces() {
        let source = (0..<4).map { word("x", Double($0) * 0.25, Double($0 + 1) * 0.25) }
        let aligned = RomanizedSyllables.align(romanized: "konnichiwa", source: source, lineStart: 0, lineEnd: 1)
        #expect(aligned.count == 4)
        let joined = aligned.map(\.text).joined()
        #expect(joined == "konnichiwa")
        let piecesJoin = aligned.dropFirst().allSatisfy(\.joinsPrevious)
        #expect(piecesJoin)
    }

    @Test func noSourceDistributesByWeight() {
        let aligned = RomanizedSyllables.align(romanized: "ni hao", source: [], lineStart: 1, lineEnd: 1.6)
        #expect(aligned.map(\.start) == [1, 1.24])
        #expect(aligned.map(\.end) == [1.24, 1.6])
    }

    @Test func storedTimingMustSpellTheText() {
        var line = LyricLine(id: 0, text: "与图", start: 1, end: 2, words: [word("与", 1, 1.5), word("图", 1.5, 2)])
        line.romanizedWords = [word("yu", 1, 1.4), word("tu", 1.4, 2)]
        #expect(RomanizedSyllables.forLine(line, text: "yu tu").map(\.end) == [1.4, 2])
        #expect(RomanizedSyllables.forLine(line, text: "yu ta").map(\.end) == [1.5, 2])
        let untimed = LyricLine(id: 0, text: "与图", start: 0, end: 0)
        #expect(RomanizedSyllables.forLine(untimed, text: "yu tu").isEmpty)
    }

    @Test func ttmlRomanizationIsKeptAndTimed() {
        let ttml = """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata"><body><div>
        <p begin="1.000" end="2.500"><span begin="1.000" end="1.500">与</span><span begin="1.500" end="2.000">图</span><span ttm:role="x-roman">yu tu</span><span ttm:role="x-translation">with picture</span></p>
        </div></body></tt>
        """
        let lines = TTMLParser.lines(from: ttml)
        #expect(lines.count == 1)
        #expect(lines.first?.romanized == Optional("yu tu"))
        #expect(lines.first?.romanizedWords.map(\.start) == Optional([1.0, 1.5]))
    }

    @Test func oldCachedLinesStillDecode() throws {
        let json = #"{"id":0,"text":"与图","start":1,"end":2,"words":[],"romanized":"yu tu","role":"lead"}"#
        let line = try JSONDecoder().decode(LyricLine.self, from: Data(json.utf8))
        #expect(line.romanizedWords.isEmpty)
        #expect(line.romanized == "yu tu")
    }
}
