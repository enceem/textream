import AVFoundation
import XCTest
@testable import Textream

@MainActor
final class LocalInferenceTests: XCTestCase {
    private var info: LocalSpeechEngineInfo {
        LocalSpeechEngineInfo(arch: "whisper", variant: "tiny", backend: "cpu",
                              supportsStreaming: false, supportsLanguageDetection: true,
                              supportsWordTimestamps: true, languages: ["en"])
    }

    private func audio(seconds: Int) throws -> AVAudioPCMBuffer {
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1))
        let frames = AVAudioFrameCount(48_000 * seconds)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let channel = try XCTUnwrap(buffer.floatChannelData?[0])
        channel.update(repeating: 0, count: Int(frames))
        return buffer
    }

    func testRollingDictationKeepsOnlyOneSecondOfOverlap() throws {
        let decoder = LocalSpeechEngine(info: info) { audio, _ in
            if audio.count >= 416_000 {
                return .init(text: "Hello world", segments: [], words: nil)
            }
            XCTAssertLessThan(audio.count, 65_000)
            return .init(text: "world again", segments: [("world", 800), ("again", 2900)],
                         words: [("world", 800), ("again", 2900)])
        }
        let manager = DictationManager(speechEngine: decoder)
        let first = expectation(description: "First window")
        let second = expectation(description: "Next window")
        let final = expectation(description: "Short final buffer")
        let complete = expectation(description: "Released after final text")
        var rolled = false
        manager.onLocalWindowRollover = { rolled = true }
        manager.onLocalTextUpdate = { text, stable, overlap in
            if !rolled {
                XCTAssertEqual(text, "Hello world")
                XCTAssertEqual(stable, text)
                XCTAssertNil(overlap)
                first.fulfill()
            } else {
                XCTAssertEqual(overlap, "world")
                XCTAssertEqual(text, "world again")
                if stable == "world" { second.fulfill() } else {
                    XCTAssertEqual(stable, text)
                    final.fulfill()
                }
            }
        }
        manager.startLocalEngineSession(info: info)
        defer { manager.stop() }
        manager.feedLocalEngine(try audio(seconds: 27))
        wait(for: [first], timeout: 3)
        manager.feedLocalEngine(try audio(seconds: 2))
        wait(for: [second], timeout: 3)
        manager.feedLocalEngine(try audio(seconds: 1))
        manager.stopAndFinalizeLocal { complete.fulfill() }
        wait(for: [final, complete], timeout: 3, enforceOrder: true)
        XCTAssertFalse(manager.isFinalizing)
        XCTAssertFalse(decoder.isSessionActive)
    }

    func testWordTrackingUsesLocalAudioAndCancelsOnStop() throws {
        let decoder = LocalSpeechEngine(info: info) { _, _ in
            .init(text: "Welcome everyone", segments: [], words: nil)
        }
        let recognizer = SpeechRecognizer(speechEngine: decoder)
        recognizer.updateText("Welcome everyone to the presentation", preservingCharCount: 0)
        recognizer.didStartListening(at: ProcessInfo.processInfo.systemUptime)
        recognizer.startLocalEngineSession(info: info)
        defer { recognizer.stop() }
        recognizer.feedLocalEngine(try audio(seconds: 27))
        let deadline = Date().addingTimeInterval(3)
        while recognizer.lastSpokenText.isEmpty && Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(recognizer.lastSpokenText, "Welcome everyone")
        XCTAssertGreaterThan(recognizer.recognizedCharCount, 0)
        recognizer.stop()
        XCTAssertFalse(decoder.isSessionActive)
        decoder.unloadModelSynchronously()
    }

    func testFailedLivePassRetriesOnStopAndSurfacesFinalError() throws {
        let decoder = LocalSpeechEngine(info: info) { _, _ in throw CocoaError(.fileReadCorruptFile) }
        let manager = DictationManager(speechEngine: decoder)
        manager.startLocalEngineSession(info: info)
        manager.feedLocalEngine(try audio(seconds: 2))
        let complete = expectation(description: "Final failure")
        manager.stopAndFinalizeLocal { complete.fulfill() }
        wait(for: [complete], timeout: 3)
        XCTAssertTrue(manager.error?.contains("transcription failed") == true)
        XCTAssertFalse(manager.isFinalizing)
        manager.stopAndFinalizeLocal { XCTAssertFalse(manager.isRecording) }
        decoder.unloadModel()
    }
}

extension LocalInferenceTests {
    func testMissingAndInvalidSelectionStopBeforeAudioCapture() throws {
        let settings = NotchSettings.shared
        let saved = (settings.listeningMode, settings.speechEngine, settings.localModelFilename)
        defer { (settings.listeningMode, settings.speechEngine, settings.localModelFilename) = saved }
        settings.listeningMode = .wordTracking
        settings.speechEngine = .local
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data("invalid".utf8).write(to: root.appendingPathComponent("invalid.gguf"))
        let recognizer = SpeechRecognizer(modelsDirectory: root, microphoneStatus: { .authorized })
        let manager = DictationManager(modelsDirectory: root, microphoneStatus: { .authorized })
        for (file, message) in [("", "No local model"), ("missing.gguf", "missing"), ("invalid.gguf", "load")] {
            settings.localModelFilename = file
            recognizer.start(with: "This is a script")
            let timeout = Date().addingTimeInterval(3)
            while recognizer.isStarting && Date() < timeout {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            XCTAssertTrue(recognizer.error?.contains(message) == true, recognizer.error ?? "missing failure")
            XCTAssertFalse(recognizer.isListening)
            recognizer.stop()
            manager.start(engine: .local)
            while manager.isStarting && Date() < timeout {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            XCTAssertTrue(manager.error?.contains(message) == true, manager.error ?? "missing failure")
            XCTAssertFalse(manager.isRecording)
            manager.stop()
        }
    }

    func testOverlapHandlesSpacingAndUnavailableWordTimes() {
        typealias Result = LocalSpeechEngine.BatchTranscript
        for (words, expected): ([Result.Span]?, String?) in [
            (nil, nil), ([], ""), ([("one", 1500)], ""),
            ([("one", 400), ("two", 900)], "one two"),
            ([("ONE", 400), ("TWO", 900)], "one two")
        ] {
            let engine = LocalSpeechEngine(info: info) { _, _ in
                Result(text: "one two three", segments: [], words: words)
            }
            let first = expectation(description: "Window limit reached")
            let finished = expectation(description: "Overlap resolved")
            let id = engine.start(language: nil, initialPrompt: nil, wordTimestamps: true,
                                  onText: { _, _, overlap, rolled, _ in
                if rolled {
                    XCTAssertEqual(overlap, expected)
                    finished.fulfill()
                } else {
                    first.fulfill()
                }
            }, onError: { message, _ in XCTFail(message) }, onFinished: { _ in })
            engine.feed(Array(repeating: 0, count: 416_000), sessionID: id)
            wait(for: [first], timeout: 3)
            engine.feed([0], sessionID: id)
            engine.stop(sessionID: id)
            wait(for: [finished], timeout: 3)
            engine.unloadModelSynchronously()
        }
    }
}
