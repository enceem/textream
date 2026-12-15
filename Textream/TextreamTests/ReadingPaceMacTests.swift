import AppKit
import SwiftUI
import XCTest
@testable import Textream

@MainActor
final class ReadingPaceMacTests: XCTestCase {
    func testPlaybackUsesOneMonotonicCharacterClockAcrossInterleavedTicks() {
        let playback = PrompterPlayback()
        let timeline = ReadingTimeline(String(repeating: "x", count: 100))
        playback.seek(characterProgress: 0, timeline: timeline, at: 0)

        playback.advance(timeline: timeline, cpm: 600, now: 1, running: true)
        XCTAssertEqual(playback.characterProgress, 10, accuracy: 0.0001)
        playback.advance(timeline: timeline, cpm: 600, now: 1, running: true)
        XCTAssertEqual(playback.characterProgress, 10, accuracy: 0.0001)

        playback.advance(timeline: timeline, cpm: 600, now: 2, running: false)
        playback.advance(timeline: timeline, cpm: 600, now: 3, running: true)
        XCTAssertEqual(playback.characterProgress, 20, accuracy: 0.0001)

        playback.isUserScrolling = true
        playback.advance(timeline: timeline, cpm: 600, now: 4, running: true)
        playback.isUserScrolling = false
        playback.advance(timeline: timeline, cpm: 600, now: 5, running: true)
        XCTAssertEqual(playback.characterProgress, 30, accuracy: 0.0001)
        XCTAssertEqual(playback.wordProgress, timeline.wordProgress(for: 30), accuracy: 0.0001)

        playback.seek(characterProgress: .infinity, timeline: timeline, at: 5)
        XCTAssertEqual(playback.characterProgress, 0)
        playback.seek(characterProgress: 60.5, timeline: timeline, at: 5)
        XCTAssertEqual(playback.characterProgress, 60.5)
        XCTAssertEqual(playback.wordProgress, timeline.wordProgress(for: 60.5), accuracy: 0.0001)
    }

    func testMeasuredPaceRequiresEnoughForwardProgressAndResets() {
        var measurement = ReadingPaceMeasurement()
        measurement.reset(at: 0)

        XCTAssertNil(measurement.update(progress: 3, at: 1))
        XCTAssertEqual(measurement.update(progress: 6, at: 2)?.charactersPerMinute, 175)
        XCTAssertEqual(measurement.update(progress: 12, at: 4)?.charactersPerMinute, 175)
        XCTAssertEqual(measurement.update(progress: 15, at: 3)?.charactersPerMinute, 175)

        measurement.reset(progress: 20, at: 10)
        XCTAssertNil(measurement.pace)
        XCTAssertNil(measurement.update(progress: 21, at: 11))
        XCTAssertEqual(measurement.update(progress: 26, at: 12)?.charactersPerMinute, 175)
    }

    func testMacPreparedTextKeepsAttachedCueTimelineCountNormalized() {
        let script = "Hi[laughs]!"
        let prepared = splitTextIntoWords(script).joined(separator: " ")

        XCTAssertEqual(ReadingTimeline(prepared).count, 4)
    }

    func testOverlayContentHandlesTapsAndManualScrollForAllDisplays() {
        let content = OverlayContent()
        content.words = ["Hello", "world"]
        let playback = PrompterPlayback()
        let timeline = content.readingTimeline
        playback.seek(characterProgress: 0, timeline: timeline, at: 0)
        var tappedOffset: Int?

        content.handleWordTap(atCharacterOffset: 6, playback: playback) { tappedOffset = $0 }
        XCTAssertEqual(tappedOffset, 6)
        XCTAssertEqual(playback.characterProgress, 6)

        content.handleManualScroll(isScrolling: true, toWordProgress: 0.75, playback: playback)
        XCTAssertTrue(playback.isUserScrolling)
        XCTAssertEqual(playback.characterProgress, 6)

        content.handleManualScroll(isScrolling: false, toWordProgress: 1.5, playback: playback)
        XCTAssertFalse(playback.isUserScrolling)
        XCTAssertEqual(playback.characterProgress, 8)

        content.handleManualScroll(isScrolling: false, toWordProgress: 20, playback: playback)
        XCTAssertEqual(playback.characterProgress, Double(timeline.count))
        content.handleManualScroll(isScrolling: false, toWordProgress: -.infinity, playback: playback)
        XCTAssertEqual(playback.characterProgress, 0)
    }

    func testPaceStatusFormatsConfiguredAndMeasuredDurations() {
        let timeline = ReadingTimeline("Hello world!")
        XCTAssertEqual(
            ReadingPaceStatusView.label(cpm: 600, timeline: timeline, progress: 6),
            "600 CPM · 00:01 left · 00:02 total"
        )
        XCTAssertEqual(ReadingPaceStatusView.label(cpm: nil, timeline: timeline, progress: 0), "Measuring pace…")
        XCTAssertEqual(ReadingPaceStatusView.format(3_661), "1:01:01")
        XCTAssertEqual(ReadingPaceStatusView.format(-1), "00:00")
    }

    func testPreviewUsesElapsedMonotonicTimeForConfiguredPace() {
        let timeline = ReadingTimeline(String(repeating: "a", count: 1_000))
        let halfSecond = NotchPreviewContent.advancePreview(
            progress: 0,
            elapsed: 0.5,
            cpm: 700,
            timeline: timeline
        )
        XCTAssertEqual(halfSecond.progress, 700 * 0.5 / 60, accuracy: 0.0001)
        XCTAssertFalse(halfSecond.didWrap)

        let wrapped = NotchPreviewContent.advancePreview(
            progress: 999,
            elapsed: 1,
            cpm: 700,
            timeline: timeline
        )
        XCTAssertEqual(wrapped.progress, 0)
        XCTAssertTrue(wrapped.didWrap)
    }

    func testNotchPreviewFitsWhenHosted() {
        let hostedView = NSHostingView(rootView: NotchPreviewContent(settings: NotchSettings(), menuBarHeight: 30))
        hostedView.frame = NSRect(x: 0, y: 0, width: 900, height: 420)
        hostedView.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(hostedView.fittingSize.width, 0)
        XCTAssertGreaterThan(hostedView.fittingSize.height, 0)
    }

    func testSettingsMigrateLegacySpeedAndPersistCPM() {
        let defaults = UserDefaults.standard
        let keys = ["readingCPM", "scrollSpeed"]
        let savedValues = keys.map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in savedValues {
                if let value {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
        }

        defaults.removeObject(forKey: "readingCPM")
        defaults.set(3.0, forKey: "scrollSpeed")
        let migrated = NotchSettings()
        XCTAssertEqual(migrated.readingCPM, 1_075)
        XCTAssertEqual(defaults.integer(forKey: "readingCPM"), 1_075)
        XCTAssertNil(defaults.object(forKey: "scrollSpeed"))

        migrated.readingCPM = 900
        XCTAssertEqual(defaults.integer(forKey: "readingCPM"), 900)

        defaults.removeObject(forKey: "readingCPM")
        let defaultsToPresentation = NotchSettings()
        XCTAssertEqual(defaultsToPresentation.readingCPM, ReadingPace.Preset.presentation.cpm)
    }
}
