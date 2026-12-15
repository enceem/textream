import SwiftUI
import XCTest
@testable import Textream

private final class FixtureDictation: DictationManager {
    var requested: SpeechEngine?

    override func start(engine: SpeechEngine = .apple) {
        requested = engine
        isRecording = true
    }
}

@MainActor
final class GuidanceIntegrationTests: XCTestCase {
    func testRevisionsWithNoSurvivingAnchor() {
        var accumulator = LocalTranscriptAccumulator()
        XCTAssertEqual(accumulator.update(with: "Go ", stablePrefix: "Go "), "Go ")
        XCTAssertEqual(accumulator.update(with: "No", stablePrefix: ""), "Go ")
        XCTAssertEqual(accumulator.update(with: "Now, forward", stablePrefix: ""), "Go forward")
        accumulator.reset()
        XCTAssertEqual(accumulator.update(with: "Long prefix ", stablePrefix: "Long prefix "), "Long prefix ")
        XCTAssertEqual(accumulator.update(with: "Unrelated", stablePrefix: ""), "Long prefix ")
        accumulator.reset()
        XCTAssertEqual(accumulator.update(with: "…", stablePrefix: "…"), "…")
        XCTAssertEqual(accumulator.update(with: "!hello", stablePrefix: ""), "…hello")
    }

    func testRevisionsPreserveConfirmedWords() {
        var accumulator = LocalTranscriptAccumulator()
        let prefix = "Café Zürich"
        XCTAssertEqual(accumulator.update(with: prefix, stablePrefix: prefix), prefix)
        XCTAssertEqual(accumulator.update(with: "", stablePrefix: ""), prefix)
        XCTAssertEqual(accumulator.update(with: "CAFE ZURICH north", stablePrefix: "wrong"), prefix + " north")
        XCTAssertEqual(accumulator.update(with: "near Café Zürich south", stablePrefix: ""), prefix + " south")
        accumulator.reset()
        XCTAssertEqual(accumulator.display, "")
        for text in ["안녕", "안녕하세요 세계", "안녕하세요 세계 🎙️", "안녕하세요 세계 🎙️ 오늘"] {
            XCTAssertEqual(accumulator.update(with: text, stablePrefix: ""), text)
        }
        accumulator.reset()
        let long = "one two three four five six seven eight nine ten eleven twelve"
        XCTAssertEqual(accumulator.update(with: long, stablePrefix: ""), long)
        XCTAssertEqual(accumulator.update(with: long + " more", stablePrefix: ""), long + " more")
    }

    func testGuidanceUsesSelectedEngineAndHandlesSegmentChanges() {
        for engine in [SpeechEngine.apple, .local] {
            let fixture = FixtureDictation()
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 480),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = NSHostingView(rootView: GuidanceTestSheet(engine: engine, dictation: fixture))
            window.orderFront(nil)
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            XCTAssertEqual(fixture.requested, engine)
            XCTAssertNotNil(fixture.onNewSegment)
            if engine == .local {
                fixture.onLocalTextUpdate?("Hello world", "Hello", nil)
                for prefix: String? in ["world", "WORLD", "", "unknown", nil] {
                    fixture.onLocalWindowRollover?()
                    fixture.onLocalTextUpdate?("world again world", "world", prefix)
                }
                fixture.onLocalWindowRollover?()
                fixture.onLocalTextUpdate?("world", "world", "world")
                fixture.onNewSegment?()
                fixture.onLocalTextUpdate?("こんにちは", "", nil)
                fixture.onNewSegment?()
                fixture.onLocalTextUpdate?("世界", "", nil)
            } else {
                fixture.onTextUpdate?("First sentence")
                fixture.onNewSegment?()
                fixture.onTextUpdate?(" second sentence")
            }
            fixture.onNewSegment?()
            fixture.isRecording = false
            fixture.error = "No audio"
            window.contentView?.layoutSubtreeIfNeeded()
            window.contentView = nil
        }
    }

    func testLanguageChoiceAndVocabulary() {
        var info = LocalSpeechEngineInfo(arch: "whisper", variant: "tiny", backend: "cpu",
                                         supportsStreaming: false, supportsLanguageDetection: false,
                                         supportsWordTimestamps: true, languages: ["ko-KR", "en-US"])
        XCTAssertTrue(info.usesRollingWindow)
        for resolve in [SpeechRecognizer.localLanguageHint, DictationManager.localLanguageHint] {
            XCTAssertEqual(resolve(info, "ko-kr"), "ko-KR")
            XCTAssertEqual(resolve(info, "ko_KP"), "ko-KR")
            XCTAssertEqual(resolve(info, "fr"), "en-US")
            var limited = info
            limited.languages = ["ja"]
            XCTAssertEqual(resolve(limited, ""), "ja")
            limited.languages = []
            XCTAssertNil(resolve(limited, "de"))
        }
        info.supportsLanguageDetection = true
        XCTAssertNil(SpeechRecognizer.localLanguageHint(for: info, preferredLocale: "fr"))
        XCTAssertNil(DictationManager.localLanguageHint(for: info, preferredLocale: "ko"))
        info.variant = "nemotron-3.5-asr-streaming-0.6b"
        XCTAssertEqual(DictationManager.localLanguageHint(for: info, preferredLocale: "ko"), "ko-KR")
        let recognizer = SpeechRecognizer()
        XCTAssertNil(recognizer.localInitialPrompt())
        recognizer.updateText("Textream, and textream Zürich!", preservingCharCount: 0)
        XCTAssertEqual(recognizer.localInitialPrompt(), "Textream, Zürich")
        XCTAssertEqual(splitTextIntoWords("🎙️  [웃음]안녕하세요 세계"), ["🎙️", "[웃음]", "안녕하세요", "세계"])
    }

    func testMissingModelTerminatesSession() {
        let engine = LocalSpeechEngine.shared
        engine.unloadModelSynchronously()
        let load = expectation(description: "load failure")
        engine.loadModel(at: NSTemporaryDirectory() + UUID().uuidString) { result in
            if case .success = result { XCTFail("Loaded nonexistent model") }
            load.fulfill()
        }
        let failed = expectation(description: "session error")
        let finished = expectation(description: "session finished")
        let session = engine.start(language: nil, initialPrompt: nil, wordTimestamps: true,
                                   onText: { _, _, _, _, _ in XCTFail("Unexpected transcription") },
                                   onError: { message, _ in
            XCTAssertTrue(message.contains("No local model"))
            failed.fulfill()
        }, onFinished: { _ in finished.fulfill() })
        defer { engine.cancel(sessionID: session) }
        wait(for: [load, failed, finished], timeout: 5)
    }
}
