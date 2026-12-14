import Testing
@testable import TextreamiOS

@Suite("Prompt matcher alignment")
struct PromptMatcherAlignmentTests {
    @Test
    func advancesPastAnnotationsFromBeforeInsideAndAfterCue() {
        let text = "A [cue] B"
        let script = PromptScript(text)
        let ranges = SpeechTextAlignment.annotationRanges(in: text)

        #expect(script.characters == Array(script.text))
        #expect(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 0) == 0)
        #expect(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 1) == 8)
        #expect(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 4) == 8)
        #expect(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 7) == 7)
        #expect(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: ranges, from: 8) == 8)

        var matcher = PromptMatcher(source: script)
        #expect(matcher.jump(to: 1) == 8)
    }

    @Test
    func advancesPastAdjacentAndEmptyCues() {
        let adjacent = "A [one][two] Z"
        let adjacentRanges = SpeechTextAlignment.annotationRanges(in: adjacent)
        #expect(SpeechTextAlignment.advancePastAnnotations(in: adjacent, ranges: adjacentRanges, from: 1) == 13)
        #expect(SpeechTextAlignment.advancePastAnnotations(in: adjacent, ranges: adjacentRanges, from: 6) == 13)
        #expect(SpeechTextAlignment.advancePastAnnotations(in: adjacent, ranges: adjacentRanges, from: 12) == 12)

        let empty = "A [] Z"
        #expect(
            SpeechTextAlignment.advancePastAnnotations(
                in: empty,
                ranges: SpeechTextAlignment.annotationRanges(in: empty),
                from: 1
            ) == 5
        )
    }

    @Test
    func preservesNestedLookingUnmatchedAndUnicodeCharacterOffsets() {
        let nestedLooking = "x [outer [inner] tail] y"
        let nestedRanges = SpeechTextAlignment.annotationRanges(in: nestedLooking)
        #expect(nestedRanges == [2..<16])
        #expect(
            SpeechTextAlignment.advancePastAnnotations(in: nestedLooking, ranges: nestedRanges, from: 1) == 17
        )

        let unmatched = "a [unfinished stray"
        let unmatchedRanges = SpeechTextAlignment.annotationRanges(in: unmatched)
        #expect(unmatchedRanges.isEmpty)
        #expect(
            SpeechTextAlignment.advancePastAnnotations(in: unmatched, ranges: unmatchedRanges, from: 1) == 1
        )

        let unmatchedClosing = "a stray] b"
        let unmatchedClosingRanges = SpeechTextAlignment.annotationRanges(in: unmatchedClosing)
        #expect(unmatchedClosingRanges.isEmpty)
        #expect(
            SpeechTextAlignment.advancePastAnnotations(
                in: unmatchedClosing,
                ranges: unmatchedClosingRanges,
                from: 1
            ) == 1
        )

        let unicode = "🙂e\u{301} [cue] ñ"
        let ranges = SpeechTextAlignment.annotationRanges(in: unicode)
        #expect(Array(unicode).count == 10)
        #expect(ranges == [3..<8])
        #expect(SpeechTextAlignment.advancePastAnnotations(in: unicode, ranges: ranges, from: 2) == 9)
    }

    @Test
    func clampsOffsetsAndHandlesEmptyText() {
        let text = "A [cue] B"
        #expect(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: [2..<7], from: -5) == 0)
        #expect(SpeechTextAlignment.advancePastAnnotations(in: text, ranges: [2..<7], from: 99) == 9)
        #expect(SpeechTextAlignment.advancePastAnnotations(in: "", ranges: [], from: 4) == 0)
    }

    @Test
    func cachedCharacterInputMatchesStringEntryPoint() {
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
            #expect(cachedResult == stringResult, "Mismatch for \(text) at character offset \(offset)")
        }
    }

    @Test
    func staleAndRevisedTranscriptsNeverMoveProgressBackward() {
        var matcher = PromptMatcher(source: PromptScript("alpha [aside] beta gamma"))
        let initialProgress = matcher.match(transcript: "alpha beta")
        let staleProgress = matcher.match(transcript: "alpha")
        let revisedProgress = matcher.match(transcript: "alpha gamma")

        #expect(staleProgress >= initialProgress)
        #expect(revisedProgress >= staleProgress)
    }
}