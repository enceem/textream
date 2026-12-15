import XCTest
#if os(macOS)
@testable import Textream
#else
@testable import TextreamiOS
#endif

#if os(iOS)
nonisolated final class ReadingPaceTests: XCTestCase {}
#else
final class ReadingPaceTests: XCTestCase {}
#endif

extension ReadingPaceTests {
    @MainActor
    func testPresetNamesAndRates() {
        XCTAssertEqual(ReadingPace.Preset.allCases.map(\.name), [
            "Very slow", "Relaxed", "Presentation", "Conversational", "Fast", "Very fast"
        ])
        XCTAssertEqual(ReadingPace.Preset.allCases.map(\.cpm), [300, 500, 700, 900, 1_100, 1_400])
    }

    @MainActor
    func testRateBoundsAndTwentyFiveCharacterSteps() {
        XCTAssertEqual(ReadingPace(charactersPerMinute: 0).charactersPerMinute, 100)
        XCTAssertEqual(ReadingPace(charactersPerMinute: 112).charactersPerMinute, 100)
        XCTAssertEqual(ReadingPace(charactersPerMinute: 113).charactersPerMinute, 125)
        XCTAssertEqual(ReadingPace(charactersPerMinute: 3_001).charactersPerMinute, 3_000)
        for value in stride(from: 100, through: 3_000, by: 25) {
            XCTAssertEqual(ReadingPace(charactersPerMinute: value).charactersPerMinute, value)
        }
    }

    @MainActor
    func testLegacyWordsPerSecondMigrationUsesSixCharactersAndSnapsToStep() {
        XCTAssertEqual(ReadingPace(legacyWordsPerSecond: 3).charactersPerMinute, 1_075)
        XCTAssertEqual(ReadingPace(legacyWordsPerSecond: 0.5).charactersPerMinute, 175)
        XCTAssertEqual(ReadingPace(legacyWordsPerSecond: 8).charactersPerMinute, 2_875)
        XCTAssertEqual(ReadingPace(legacyWordsPerSecond: -.infinity).charactersPerMinute, 100)
        XCTAssertEqual(ReadingPace(legacyWordsPerSecond: .nan).charactersPerMinute, 100)
        XCTAssertEqual(ReadingPace(charactersPerMinute: 900).legacyWordsPerSecond, 2.5)
    }

    @MainActor
    func testTimelineNormalizesUnicodeGraphemesAndSkipsBracketCues() {
        let text = "A👩🏽‍💻  [笑い]\te\u{301}!\n中文"
        let timeline = ReadingTimeline(text)

        XCTAssertEqual(timeline.count, 8)
        XCTAssertEqual(timeline.characterOffset(for: 0), 0)
        XCTAssertEqual(timeline.characterOffset(for: 3), 9)
        XCTAssertEqual(timeline.progress(for: 5), 3)
        XCTAssertEqual(timeline.progress(for: text.count), 8)
        XCTAssertEqual(timeline.characterOffset(for: -1), 0)
        XCTAssertEqual(timeline.characterOffset(for: .infinity), text.count)
    }

    @MainActor
    func testAttachedAndSurroundedBracketCuesHaveTheSameNormalizedCount() {
        let samples = [
            "Hi[laughs]!",
            "Hi [laughs] !",
            "Hi[laughs] !",
            "Hi [laughs]!"
        ].map { ReadingTimeline($0) }

        XCTAssertEqual(samples.map(\.count), [4, 4, 4, 4])
        XCTAssertEqual(samples.map { $0.characterOffset(for: 2) }, [2, 2, 2, 2])
        XCTAssertEqual(samples.map { $0.characterOffset(for: 3) }, [10, 12, 11, 11])
    }

    @MainActor
    func testMacAndIOSPromptPreparationKeepTheSameCueTimelineCount() {
        let source = "Hi[laughs]!"
        let canonical = ReadingTimeline(source)
        #if os(macOS)
        let prepared = splitTextIntoWords(source).joined(separator: " ")
        let platformTimeline = ReadingTimeline(prepared)
        #else
        let prompt = PromptScript(source)
        let platformTimeline = ReadingTimeline(prompt.text, words: prompt.words.map(\.characterRange))
        #endif

        XCTAssertEqual(canonical.count, 4)
        XCTAssertEqual(platformTimeline.count, canonical.count)
    }

    @MainActor
    func testTimelineOffsetsAreMonotonicAndRoundTripAtGraphemeBoundaries() {
        let text = "  e\u{301} 👩🏽‍💻 [cue] 中文!"
        let timeline = ReadingTimeline(text)
        var previousOffset = 0
        for progress in 0...timeline.count {
            let offset = timeline.characterOffset(for: Double(progress))
            XCTAssertGreaterThanOrEqual(offset, previousOffset)
            XCTAssertLessThanOrEqual(offset, text.count)
            XCTAssertEqual(timeline.progress(for: offset), Double(progress))
            previousOffset = offset
        }
        for offset in 0...text.count {
            let progress = timeline.progress(for: offset)
            XCTAssertGreaterThanOrEqual(progress, 0)
            XCTAssertLessThanOrEqual(progress, Double(timeline.count))
        }
    }

    @MainActor
    func testWordProgressRetainsFractionalCharactersAndSkipsSeparator() {
        let timeline = ReadingTimeline("hello world!")
        XCTAssertEqual(timeline.wordProgress(for: 2.5), 0.5, accuracy: 0.0001)
        XCTAssertEqual(timeline.wordProgress(for: 5.5), 1, accuracy: 0.0001)
        XCTAssertEqual(timeline.wordProgress(for: 8), 1 + 2.0 / 6, accuracy: 0.0001)
        XCTAssertEqual(timeline.wordProgress(for: Double(timeline.count)), 2)
        XCTAssertEqual(timeline.wordProgress(for: -.infinity), 0)
        XCTAssertEqual(timeline.wordProgress(for: .infinity), 2)
    }

    @MainActor
    func testDurationProgressAndRemainingUseSameTimeline() {
        let timeline = ReadingTimeline("Hi[laughs]!")
        let pace = ReadingPace(charactersPerMinute: 700)
        XCTAssertEqual(timeline.count, 4)
        XCTAssertEqual(pace.duration(for: timeline), 4 * 60.0 / 700, accuracy: 0.0001)
        XCTAssertEqual(pace.progress(after: 0.1, in: timeline), 700 * 0.1 / 60, accuracy: 0.0001)
        XCTAssertEqual(pace.progress(after: 60, in: timeline), 4)
        XCTAssertEqual(pace.progress(after: -.infinity, in: timeline), 0)
        XCTAssertEqual(pace.remainingDuration(in: timeline, from: 1.25), 2.75 * 60 / 700, accuracy: 0.0001)
        XCTAssertEqual(pace.remainingDuration(in: timeline, from: .infinity), 0)
        XCTAssertEqual(pace.remainingDuration(in: timeline, from: .nan), pace.duration(for: timeline))
    }

    @MainActor
    func testMeasuredPaceUsesForwardProgressAndSharedTwentyFiveCPMSteps() {
        var measurement = ReadingPaceMeasurement()
        measurement.reset(progress: 0, at: 0)

        XCTAssertNil(measurement.update(progress: 3, at: 1))
        XCTAssertEqual(measurement.update(progress: 7, at: 2)?.charactersPerMinute, 200)
        XCTAssertEqual(measurement.update(progress: 7, at: 12)?.charactersPerMinute, 200)

        measurement.reset(progress: 20, at: 30)
        XCTAssertNil(measurement.pace)
        XCTAssertNil(measurement.update(progress: 21, at: 31))
        XCTAssertEqual(measurement.update(progress: 26, at: 32)?.charactersPerMinute, 175)
    }
}

extension ReadingPaceTests {
    @MainActor
    func testFiveMinuteScript() {
        let pace = ReadingPace(charactersPerMinute: 900)
        let timeline = ReadingTimeline(String(repeating: "ü", count: 4_500))
        XCTAssertEqual(pace.duration(for: timeline), 300)
    }
}
