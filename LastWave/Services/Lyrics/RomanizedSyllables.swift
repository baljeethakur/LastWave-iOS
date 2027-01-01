import Foundation

/// Word timing for a romanized line, aligned from the sung line's own syllables.
/// Ported from the Kotlin app; arithmetic in milliseconds so the timings hold exactly.
enum RomanizedSyllables {
    private static let fallbackUnitMs = 300

    static func tokenize(_ text: String) -> [String] {
        text.split { $0.isWhitespace || $0 == "\u{00A0}" || $0 == "\u{3000}" }.map(String.init)
    }

    /// Stored timings are trusted only when they spell the text they claim to time.
    static func spellsSame(_ words: [LyricWord], as text: String) -> Bool {
        func bare(_ value: String) -> String { value.filter { !$0.isWhitespace && $0 != "\u{00A0}" && $0 != "\u{3000}" } }
        return !words.isEmpty && bare(words.map(\.text).joined()) == bare(text)
    }

    /// Timing for `text` on `line`: stored romanized words when they spell it,
    /// otherwise aligned from the line's syllables or its span. Empty when untimed.
    static func forLine(_ line: LyricLine, text: String) -> [LyricWord] {
        guard !tokenize(text).isEmpty else { return [] }
        if spellsSame(line.romanizedWords, as: text) { return line.romanizedWords }
        guard line.end > line.start || !line.words.isEmpty else { return [] }
        return align(romanized: text, source: line.words, lineStart: line.start, lineEnd: line.end > line.start ? line.end : nil)
    }

    static func align(romanized: String, source: [LyricWord], lineStart: TimeInterval, lineEnd: TimeInterval?) -> [LyricWord] {
        var tokens = tokenize(romanized)
        guard !tokens.isEmpty else { return [] }
        let startMs = milliseconds(lineStart)
        let endMs = lineEnd.map(milliseconds)
        let syllables = source.filter { !$0.text.allSatisfy(\.isWhitespace) }.sorted { $0.start < $1.start }

        guard !syllables.isEmpty else {
            let end = endMs ?? startMs + tokens.count * fallbackUnitMs
            return distribute(tokens, from: startMs, to: max(end, startMs))
        }

        // One romanized word over many syllables still sweeps, in pieces.
        var joins: [Bool] = Array(repeating: false, count: tokens.count)
        if tokens.count == 1, syllables.count > 1 {
            let pieces = split(tokens[0], into: syllables.count)
            if pieces.count > 1 {
                tokens = pieces
                joins = pieces.indices.map { $0 > 0 }
            }
        }

        let sourceStarts = syllables.map { milliseconds($0.start) }
        let sourceEnds = syllables.map { milliseconds($0.end) }
        let finalEnd = max(sourceEnds.max() ?? 0, sourceStarts[0] + 1) > sourceStarts[0]
            ? max(sourceEnds.max() ?? 0, endMs ?? 0)
            : endMs ?? (sourceStarts.last ?? startMs) + tokens.count * fallbackUnitMs

        var starts: [Int] = []
        var ends: [Int] = []
        if tokens.count == syllables.count {
            for index in tokens.indices {
                starts.append(sourceStarts[index])
                let next = index + 1 < tokens.count ? sourceStarts[index + 1] : finalEnd
                ends.append(sourceEnds[index] > sourceStarts[index] ? sourceEnds[index] : next)
            }
        } else {
            // Tokens map onto syllables in proportion; tokens sharing one syllable
            // share its span in equal slices.
            let groups = tokens.indices.map { $0 * syllables.count / tokens.count }
            for index in tokens.indices {
                let group = groups[index]
                let spanStart = sourceStarts[group]
                let nextGroup = groups.first { $0 > group }
                let spanEnd = nextGroup.map { sourceStarts[$0] } ?? finalEnd
                let sharing = groups.filter { $0 == group }
                let place = groups[..<index].filter { $0 == group }.count
                let width = max(spanEnd - spanStart, 0)
                starts.append(spanStart + width * place / max(sharing.count, 1))
                ends.append(spanStart + width * (place + 1) / max(sharing.count, 1))
            }
        }
        if !starts.isEmpty { starts[0] = min(starts[0], startMs == 0 ? starts[0] : startMs) }
        return tokens.indices.map { index in
            LyricWord(
                text: tokens[index],
                start: Double(starts[index]) / 1_000,
                end: Double(max(ends[index], starts[index])) / 1_000,
                joinsPrevious: joins[index]
            )
        }
    }

    private static func distribute(_ tokens: [String], from start: Int, to end: Int) -> [LyricWord] {
        let weights = tokens.map { max($0.filter { $0.isLetter || $0.isNumber }.count, 1) }
        let total = weights.reduce(0, +)
        var done = 0
        return tokens.indices.map { index in
            let wordStart = start + (end - start) * done / total
            done += weights[index]
            let wordEnd = index == tokens.count - 1 ? end : start + (end - start) * done / total
            return LyricWord(text: tokens[index], start: Double(wordStart) / 1_000, end: Double(wordEnd) / 1_000)
        }
    }

    private static func split(_ token: String, into pieces: Int) -> [String] {
        let scalars = Array(token.unicodeScalars)
        guard scalars.count >= pieces, pieces > 1 else { return [token] }
        return (0..<pieces).map { index in
            let from = index * scalars.count / pieces
            let to = (index + 1) * scalars.count / pieces
            return String(String.UnicodeScalarView(scalars[from..<to]))
        }
    }

    private static func milliseconds(_ seconds: TimeInterval) -> Int { Int((seconds * 1_000).rounded()) }
}
