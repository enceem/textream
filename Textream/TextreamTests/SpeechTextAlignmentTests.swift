import XCTest
@testable import Textream

final class SpeechTextAlignmentTests: XCTestCase {
    func testAdvancePastAnnotationsFromBeforeInsideAndAfterCue() {
        let text = "A [cue] B"
        let ranges = SpeechTextAlignment.annotationRanges(in: text)

        XCTAssertEqual(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 0), 0)
        XCTAssertEqual(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 1), 8)
        XCTAssertEqual(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 4), 8)
        XCTAssertEqual(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 7), 7)
        XCTAssertEqual(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 8), 8)
    }

    func testAdvancePastAdjacentAndEmptyCues() {
        let adjacent = "A [one][two] Z"
        let adjacentRanges = SpeechTextAlignment.annotationRanges(in: adjacent)
        XCTAssertEqual(
            SpeechTextAlignment.advancePastAnnotations(in: adjacent, ranges: adjacentRanges, from: 1),
            13
        )
        XCTAssertEqual(
            SpeechTextAlignment.advancePastAnnotations(in: adjacent, ranges: adjacentRanges, from: 6),
            13
        )
        XCTAssertEqual(
            SpeechTextAlignment.advancePastAnnotations(in: adjacent, ranges: adjacentRanges, from: 12),
            12
        )

        let empty = "A [] Z"
        XCTAssertEqual(
            SpeechTextAlignment.advancePastAnnotations(
                in: empty,
                ranges: SpeechTextAlignment.annotationRanges(in: empty),
                from: 1
            ),
            5
        )
    }

    func testNestedLookingAndUnmatchedBracketsKeepExistingRanges() {
        let nestedLooking = "x [outer [inner] tail] y"
        let nestedRanges = SpeechTextAlignment.annotationRanges(in: nestedLooking)
        XCTAssertEqual(nestedRanges, [2..<16])
        XCTAssertEqual(
            SpeechTextAlignment.advancePastAnnotations(in: nestedLooking, ranges: nestedRanges, from: 1),
            17
        )

        let unmatched = "a [unfinished stray"
        let unmatchedRanges = SpeechTextAlignment.annotationRanges(in: unmatched)
        XCTAssertTrue(unmatchedRanges.isEmpty)
        XCTAssertEqual(
            SpeechTextAlignment.advancePastAnnotations(in: unmatched, ranges: unmatchedRanges, from: 1),
            1
        )

        let unmatchedClosing = "a stray] b"
        let unmatchedClosingRanges = SpeechTextAlignment.annotationRanges(in: unmatchedClosing)
        XCTAssertTrue(unmatchedClosingRanges.isEmpty)
        XCTAssertEqual(
            SpeechTextAlignment.advancePastAnnotations(
                in: unmatchedClosing,
                ranges: unmatchedClosingRanges,
                from: 1
            ),
            1
        )
    }

    func testAdvancePastAnnotationsUsesCharacterOffsetsForEmojiAndCombiningMarks() {
        let text = "🙂e\u{301} [cue] ñ"
        let characters = Array(text)
        let ranges = SpeechTextAlignment.annotationRanges(in: text)

        XCTAssertEqual(characters.count, 10)
        XCTAssertEqual(ranges, [3..<8])
        XCTAssertEqual(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 2), 9)
    }

    func testAdvancePastAnnotationsClampsOffsetsAndHandlesEmptyText() {
        XCTAssertEqual(
            SpeechTextAlignment.advancePastAnnotations(in: "A [cue] B", ranges: [2..<7], from: -5),
            0
        )
        XCTAssertEqual(
            SpeechTextAlignment.advancePastAnnotations(in: "A [cue] B", ranges: [2..<7], from: 99),
            9
        )
        XCTAssertEqual(SpeechTextAlignment.advancePastAnnotations(in: "", ranges: [], from: 4), 0)
    }

    func testCachedCharacterInputMatchesStringEntryPoint() {
        let fixtures: [(String, Int)] = [
            ("A [cue] B", 1),
            ("A [one][two] Z", 1),
            ("🙂e\u{301} [cue] ñ", 2),
            ("unmatched [cue", 1)
        ]

        for (text, offset) in fixtures {
            let ranges = SpeechTextAlignment.annotationRanges(in: text)
            let stringResult = SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: offset)
            let cachedResult = SpeechTextAlignment.advancePastAnnotations(
                in: Array(text),
                ranges: ranges,
                from: offset
            )
            XCTAssertEqual(cachedResult, stringResult, "Mismatch for \(text) at character offset \(offset)")
        }
    }

    func testSpeechRecognizerCachesCharactersWhenTextIsUpdated() {
        let recognizer = SpeechRecognizer()

        recognizer.updateText("hello [pause] world", preservingCharCount: 6)

        XCTAssertEqual(recognizer.recognizedCharCount, 14)

        recognizer.forceStop()
        recognizer.jumpTo(charOffset: 6)
        XCTAssertEqual(recognizer.recognizedCharCount, 0)
    }

    func testLongScriptAlignmentPerformance() {
        let text = String(repeating: "w [x] ", count: 3_333) + "ab"
        let characters = Array(text)
        let ranges = SpeechTextAlignment.annotationRanges(in: text)
        let offsets = ranges.map(\.lowerBound)

        XCTAssertEqual(text.count, 20_000)
        XCTAssertEqual(ranges.count, 3_333)

        var samples: [TimeInterval] = []
        for _ in 0..<5 {
            let start = ProcessInfo.processInfo.systemUptime
            for offset in offsets {
                _ = SpeechTextAlignment.advancePastAnnotations(in: characters, ranges: ranges, from: offset)
            }
            samples.append(ProcessInfo.processInfo.systemUptime - start)
        }

        let median = samples.sorted()[samples.count / 2]
        print("SpeechTextAlignment 20k cached median: \(median * 1_000) ms")
        XCTAssertGreaterThan(median, 0)
    }
}