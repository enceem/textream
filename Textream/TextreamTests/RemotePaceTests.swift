import SwiftUI
import XCTest
@testable import Textream

final class RemotePaceTests: XCTestCase {
    @MainActor
    func testConcurrentClientsShareOneClockAndNavigation() {
        let recognizer = SpeechRecognizer()
        let timeline = ReadingTimeline("12345 [pause] 67890")
        let pace = ReadingPace(charactersPerMinute: 300)
        func snapshot(_ now: Double, mode: ListeningMode = .classic) -> RemotePace {
            RemotePace(recognizer: recognizer, timeline: timeline, mode: mode, pace: pace, now: now)
        }
        let start = ProcessInfo.processInfo.systemUptime
        recognizer.playback.advance(timeline: timeline, cpm: 300, now: start, running: false)
        XCTAssertEqual(snapshot(start + 1).offset, 5)
        XCTAssertEqual(snapshot(start + 1).offset, 5)
        XCTAssertEqual(snapshot(start + 1).remainingSeconds, 2)
        XCTAssertEqual(snapshot(start + 2, mode: .silencePaused).offset, 5)
        XCTAssertEqual(snapshot(start + 2.25).offset, 14)
        XCTAssertEqual(snapshot(start + 3).cpm, 300)
        XCTAssertNil(snapshot(start + 4, mode: .wordTracking).cpm)
        XCTAssertEqual(snapshot(start + 4, mode: .wordTracking).offset, 0)
    }
}

extension RemotePaceTests {
    @MainActor
    func testServerStateMatchesDirectorWithRawUnicodeBoundary() throws {
        let settings = NotchSettings.shared
        let mode = settings.listeningMode
        defer { settings.listeningMode = mode }
        settings.listeningMode = .classic
        let speech = SpeechRecognizer()
        let browser = BrowserServer()
        let director = DirectorServer()
        defer {
            browser.hideContent()
            director.hideContent()
        }
        let words = ["🎙️", "test"]
        browser.showContent(speechRecognizer: speech, words: words, totalCharCount: 6, hasNextPage: false)
        director.showContent(speechRecognizer: speech, words: words, totalCharCount: 6)
        director.setSource("🎙️  test", markers: [])
        browser.updateContent(words: words, totalCharCount: 6, hasNextPage: false)
        director.updateContent(words: words, totalCharCount: 6)
        speech.playback.isPaused = true
        speech.playback.seek(characterProgress: 2, timeline: ReadingTimeline("🎙️ test"))
        let remote = browser.currentState()
        let editor = director.currentState()
        XCTAssertEqual(remote.highlightedCharCount, 2)
        XCTAssertEqual(editor.highlightedCharCount, remote.highlightedCharCount)
        XCTAssertEqual(editor.readUTF16, "🎙️  ".utf16.count)
        XCTAssertEqual(editor.readingCPM, settings.readingCPM)
        XCTAssertEqual(editor.remainingSeconds, remote.remainingSeconds)
        let data = try JSONEncoder().encode(remote)
        XCTAssertEqual(try JSONDecoder().decode(BrowserState.self, from: data).readingCPM, settings.readingCPM)
    }

    @MainActor
    func testThreeDisplaysSharePausedPositionAndResetOnPageChange() async throws {
        let settings = NotchSettings.shared
        let saved = settings.listeningMode
        defer { settings.listeningMode = saved }
        let content = OverlayContent()
        let speech = SpeechRecognizer()
        content.words = ["Kurze", "[Pause]", "lange", "Wörter"]
        content.totalCharCount = content.words.joined(separator: " ").count
        let host = NSHostingView(rootView: VStack {
            NotchPreviewContent(settings: settings, menuBarHeight: 30)
            NotchOverlayView(content: content, speechRecognizer: speech, menuBarHeight: 30, frameTracker: NotchFrameTracker())
            FloatingOverlayView(content: content, speechRecognizer: speech, baseHeight: 250)
            ExternalDisplayView(content: content, speechRecognizer: speech, mirrorAxis: .horizontal, handlesAutoNextPage: false)
        }.frame(width: 820, height: 920))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 920),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = host
        defer { window.contentView = nil }
        for mode in [ListeningMode.wordTracking, .silencePaused, .classic] {
            settings.listeningMode = mode
            speech.playback.isPaused = true
            speech.playback.seek(characterProgress: 6, timeline: content.readingTimeline)
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            XCTAssertEqual(host.fittingSize.width, 820)
            XCTAssertEqual(speech.playback.characterProgress, 6)
        }
        speech.playback.isPaused = false
        settings.listeningMode = .silencePaused
        try await Task.sleep(for: .milliseconds(160))
        XCTAssertEqual(speech.playback.characterProgress, 6)
        settings.listeningMode = .classic
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertGreaterThan(speech.playback.characterProgress, 6)
        speech.playback.isPaused = true
        content.currentPageIndex += 1
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(speech.playback.characterProgress, 0)
    }
}
