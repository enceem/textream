import XCTest
#if os(macOS)
@testable import Textream
final class PracticeAudioTests: XCTestCase {}
#else
@testable import TextreamiOS
nonisolated final class PracticeAudioTests: XCTestCase {}
#endif

@MainActor
private final class FakePracticeAudioRecorder: PracticeAudioRecorder {
    var currentTime: TimeInterval = 0
    var recordSucceeds = true
    private(set) var recordCount = 0
    private(set) var stopCount = 0

    func record() -> Bool {
        recordCount += 1
        return recordSucceeds
    }

    func stop() { stopCount += 1 }
}

@MainActor
private final class FakePracticeAudioPlayback: PracticeAudioPlayback {
    var playSucceeds = true
    private(set) var playCount = 0
    private(set) var stopCount = 0

    func play() -> Bool {
        playCount += 1
        return playSucceeds
    }

    func stop() { stopCount += 1 }
}

@MainActor
private final class FakePracticeAudioRecognition: PracticeAudioRecognition {
    private(set) var cancelCount = 0
    func cancel() { cancelCount += 1 }
}

@MainActor
private final class FakePracticeAudioTimer: PracticeAudioTimer {
    let seconds: TimeInterval
    private(set) var cancelCount = 0
    private var action: (@MainActor () -> Void)?

    init(seconds: TimeInterval, action: @escaping @MainActor () -> Void) {
        self.seconds = seconds
        self.action = action
    }

    func cancel() {
        cancelCount += 1
        action = nil
    }

    func fire() {
        guard let action else { return }
        self.action = nil
        action()
    }
}

@MainActor
private final class FakePracticeAudioHardware: PracticeAudioHardware {
    var speechAuthorization = true
    var recognitionAvailable = true
    var microphoneAccess = true
    var pauseSpeechAuthorization = false
    var recorderCreationFails = false
    var playbackCreationFails = false

    let recorder = FakePracticeAudioRecorder()
    let playback = FakePracticeAudioPlayback()
    let recognition = FakePracticeAudioRecognition()

    private(set) var speechAuthorizationRequests = 0
    private(set) var microphoneRequests = 0
    private(set) var sessionPrepareCount = 0
    private(set) var sessionReleaseCount = 0
    private(set) var recorderCreationCount = 0
    private(set) var recognitionStartCount = 0
    private(set) var playbackCreationCount = 0
    private(set) var requestedRecordingURL: URL?
    private(set) var timers: [FakePracticeAudioTimer] = []
    private var authorizationContinuation: CheckedContinuation<Bool, Never>?
    private var transcriptionHandler: (@Sendable (PracticeAudioTranscription) -> Void)?

    func requestSpeechAuthorization() async -> Bool {
        speechAuthorizationRequests += 1
        guard pauseSpeechAuthorization else { return speechAuthorization }
        return await withCheckedContinuation { continuation in
            authorizationContinuation = continuation
        }
    }

    func resolveSpeechAuthorization(_ allowed: Bool) {
        authorizationContinuation?.resume(returning: allowed)
        authorizationContinuation = nil
    }

    func supportsOnDeviceRecognition(localeIdentifier: String) -> Bool {
        recognitionAvailable
    }

    func requestMicrophoneAccess() async -> Bool {
        microphoneRequests += 1
        return microphoneAccess
    }

    func prepareRecordingSession() throws {
        sessionPrepareCount += 1
    }

    func makeRecorder(at url: URL) throws -> any PracticeAudioRecorder {
        recorderCreationCount += 1
        requestedRecordingURL = url
        if recorderCreationFails { throw CocoaError(.fileWriteUnknown) }
        return recorder
    }

    func startRecognition(
        at url: URL,
        localeIdentifier: String,
        completion: @escaping @Sendable (PracticeAudioTranscription) -> Void
    ) -> (any PracticeAudioRecognition)? {
        guard recognitionAvailable else { return nil }
        recognitionStartCount += 1
        transcriptionHandler = completion
        return recognition
    }

    func sendTranscription(_ result: PracticeAudioTranscription) {
        transcriptionHandler?(result)
    }

    func makePlayback(at url: URL) throws -> any PracticeAudioPlayback {
        playbackCreationCount += 1
        if playbackCreationFails { throw CocoaError(.fileReadUnknown) }
        return playback
    }

    func schedule(
        after seconds: TimeInterval,
        action: @escaping @MainActor () -> Void
    ) -> any PracticeAudioTimer {
        let timer = FakePracticeAudioTimer(seconds: seconds, action: action)
        timers.append(timer)
        return timer
    }

    func fireTimer(after seconds: TimeInterval) {
        timers.last(where: { $0.seconds == seconds && $0.cancelCount == 0 })?.fire()
    }

    func releaseRecordingSession() {
        sessionReleaseCount += 1
    }
}

extension PracticeAudioTests {
    @MainActor
    func testRejectsNoiseAndUncertainSpeech() {
        XCTAssertTrue(PracticeAudio.isClear("Küche", confidences: [0.85]))
        XCTAssertTrue(PracticeAudio.isClear("13", confidences: [0.5]))
        XCTAssertFalse(PracticeAudio.isClear(" ", confidences: [0.94]))
        XCTAssertFalse(PracticeAudio.isClear("…", confidences: [0.98]))
        XCTAssertFalse(PracticeAudio.isClear("Kirche", confidences: []))
        XCTAssertFalse(PracticeAudio.isClear("Kirsche", confidences: [.nan]))
        XCTAssertFalse(PracticeAudio.isClear("Guten Tag", confidences: [0.99, 0.1]))
    }

    @MainActor
    func testIdleCleanupDoesNotRequestAudioHardware() {
        let hardware = FakePracticeAudioHardware()
        let audio = PracticeAudio(hardware: hardware)
        XCTAssertEqual(audio.localeIdentifier, "de-CH")
        audio.replay()
        audio.finish()
        audio.stop()
        audio.stop()
        XCTAssertNil(audio.errorMessage)
        XCTAssertFalse(audio.isRecording)
        XCTAssertFalse(audio.canReplay)
        XCTAssertEqual(hardware.speechAuthorizationRequests, 0)
        XCTAssertEqual(hardware.microphoneRequests, 0)
        XCTAssertEqual(hardware.sessionPrepareCount, 0)
    }

    @MainActor
    func testRecordingMeasuresDurationRecognizesAndReplays() async {
        let hardware = FakePracticeAudioHardware()
        let audio = PracticeAudio(hardware: hardware)
        var results: [String?] = []
        audio.record { results.append($0) }

        let didStart = await waitUntil { audio.isRecording }
        XCTAssertTrue(didStart)
        XCTAssertEqual(audio.lastDuration, 0)
        XCTAssertEqual(hardware.speechAuthorizationRequests, 1)
        XCTAssertEqual(hardware.microphoneRequests, 1)
        XCTAssertEqual(hardware.sessionPrepareCount, 1)
        XCTAssertEqual(hardware.recorder.recordCount, 1)
        XCTAssertFalse(audio.canReplay)

        hardware.recorder.currentTime = 3.75
        audio.finish()

        XCTAssertFalse(audio.isRecording)
        XCTAssertEqual(audio.lastDuration, 3.75, accuracy: 0.001)
        XCTAssertTrue(audio.canReplay)
        XCTAssertEqual(hardware.recorder.stopCount, 1)
        XCTAssertEqual(hardware.sessionReleaseCount, 1)
        XCTAssertEqual(hardware.recognitionStartCount, 1)
        XCTAssertEqual(hardware.timers.first?.cancelCount, 1)

        hardware.sendTranscription(.init(text: "Küche", confidences: [0.9], failed: false))
        let didComplete = await waitUntil { results.count == 1 }
        XCTAssertTrue(didComplete)
        XCTAssertEqual(results.first!, "Küche")
        XCTAssertNil(audio.errorMessage)
        XCTAssertEqual(hardware.recognition.cancelCount, 1)
        XCTAssertEqual(hardware.timers.last?.cancelCount, 1)

        audio.replay()
        XCTAssertEqual(hardware.playbackCreationCount, 1)
        XCTAssertEqual(hardware.playback.playCount, 1)
        audio.stop()
        XCTAssertFalse(audio.canReplay)
        XCTAssertEqual(hardware.playback.stopCount, 1)
        XCTAssertEqual(audio.lastDuration, 3.75, accuracy: 0.001)
    }

    @MainActor
    func testPermissionAndOnDeviceFailuresCompleteWithoutRecording() async {
        let cases: [((FakePracticeAudioHardware) -> Void, String, Int)] = [
            ({ $0.speechAuthorization = false }, "Allow Speech Recognition", 0),
            ({ $0.recognitionAvailable = false }, "On-device speech is unavailable", 0),
            ({ $0.microphoneAccess = false }, "Allow microphone access", 1)
        ]

        for (configure, expectedMessage, expectedMicrophoneRequests) in cases {
            let hardware = FakePracticeAudioHardware()
            configure(hardware)
            let audio = PracticeAudio(hardware: hardware)
            var results: [String?] = []
            audio.record { results.append($0) }

            let didFail = await waitUntil { audio.errorMessage != nil }
            XCTAssertTrue(didFail)
            XCTAssertTrue(audio.errorMessage?.contains(expectedMessage) == true)
            XCTAssertEqual(results.count, 1)
            XCTAssertNil(results.first!)
            XCTAssertFalse(audio.isRecording)
            XCTAssertFalse(audio.canReplay)
            XCTAssertEqual(hardware.microphoneRequests, expectedMicrophoneRequests)
            XCTAssertEqual(hardware.recorderCreationCount, 0)
            XCTAssertEqual(hardware.sessionPrepareCount, 0)
        }
    }

    @MainActor
    func testStopInvalidatesPendingAuthorization() async {
        let hardware = FakePracticeAudioHardware()
        hardware.pauseSpeechAuthorization = true
        let audio = PracticeAudio(hardware: hardware)
        var callbackCount = 0
        audio.record { _ in callbackCount += 1 }

        let requested = await waitUntil { hardware.speechAuthorizationRequests == 1 }
        XCTAssertTrue(requested)
        audio.stop()
        hardware.resolveSpeechAuthorization(true)
        for _ in 0..<8 { await Task.yield() }

        XCTAssertFalse(audio.isRecording)
        XCTAssertNil(audio.errorMessage)
        XCTAssertFalse(audio.canReplay)
        XCTAssertEqual(callbackCount, 0)
        XCTAssertEqual(hardware.microphoneRequests, 0)
        XCTAssertEqual(hardware.recorderCreationCount, 0)
    }

    @MainActor
    func testRecordingAndRecognitionTimeoutsUseMeasuredDuration() async {
        let hardware = FakePracticeAudioHardware()
        let audio = PracticeAudio(hardware: hardware)
        var results: [String?] = []
        audio.record { results.append($0) }
        let didStart = await waitUntil { audio.isRecording }
        XCTAssertTrue(didStart)
        hardware.recorder.currentTime = 2.5

        hardware.fireTimer(after: 30)

        XCTAssertFalse(audio.isRecording)
        XCTAssertTrue(audio.canReplay)
        XCTAssertEqual(audio.lastDuration, 2.5, accuracy: 0.001)
        hardware.fireTimer(after: 15)
        let didComplete = await waitUntil { results.count == 1 }
        XCTAssertTrue(didComplete)
        XCTAssertNil(results.first!)
        XCTAssertEqual(audio.errorMessage, "Recognition timed out. Please try again.")
        XCTAssertEqual(hardware.recognition.cancelCount, 1)
    }

    @MainActor
    func testRecorderAndPlaybackFailuresAreReportedAndCleanedUp() async {
        let hardware = FakePracticeAudioHardware()
        hardware.recorder.recordSucceeds = false
        let audio = PracticeAudio(hardware: hardware)
        var results: [String?] = []
        audio.record { results.append($0) }

        let didFail = await waitUntil { audio.errorMessage != nil }
        XCTAssertTrue(didFail)
        XCTAssertEqual(audio.errorMessage, "Recording failed. Check your microphone and try again.")
        XCTAssertEqual(results.count, 1)
        XCTAssertFalse(audio.canReplay)
        XCTAssertFalse(audio.isRecording)
        XCTAssertEqual(hardware.recorder.stopCount, 1)
        XCTAssertEqual(hardware.sessionReleaseCount, 1)

        let replayHardware = FakePracticeAudioHardware()
        replayHardware.playbackCreationFails = true
        let replayAudio = PracticeAudio(hardware: replayHardware)
        defer { replayAudio.stop() }
        replayAudio.record { _ in }
        let started = await waitUntil { replayAudio.isRecording }
        XCTAssertTrue(started)
        replayAudio.finish()
        XCTAssertTrue(replayAudio.canReplay)
        replayAudio.replay()
        XCTAssertEqual(replayAudio.errorMessage, "Playback unavailable.")
        XCTAssertEqual(replayHardware.playbackCreationCount, 1)
    }

    @MainActor
    private func waitUntil(
        _ condition: @MainActor () -> Bool,
        iterations: Int = 100
    ) async -> Bool {
        for _ in 0..<iterations {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }
}

extension PracticeAudioTests {
    @MainActor
    func testSpeedPointsRequireARecognizedSentenceAndUseRecordedTime() async throws {
        let suite = "SpeedPractice.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PracticeProgressStore(defaults: defaults)
        let hardware = FakePracticeAudioHardware()
        let audio = PracticeAudio(hardware: hardware)
        defer { audio.stop() }
        let session = PracticeSessionModel(script: "", cpm: 900, audio: audio, progressStore: store)
        session.selectMode(.speedChallenge)
        let expected = try XCTUnwrap(session.currentPrompt?.expectedText)
        session.record()
        let started = await waitUntil { audio.isRecording }
        XCTAssertTrue(started)
        let recording = try XCTUnwrap(hardware.requestedRecordingURL)
        try Data("temporary test".utf8).write(to: recording)
        hardware.recorder.currentTime = 10
        audio.finish()
        hardware.sendTranscription(.init(text: expected, confidences: [0.9], failed: false))
        let accepted = await waitUntil { session.feedbackIsSuccess }
        XCTAssertTrue(accepted)
        XCTAssertEqual(store.progress.personalBestCPM, Double(expected.count) * 6)
        session.replay()
        XCTAssertEqual(hardware.playback.playCount, 1)
        session.retry()
        session.handleRecognition(expected)
        XCTAssertEqual(store.progress.points, 10)
        session.next()
        XCTAssertFalse(FileManager.default.fileExists(atPath: recording.path))
        XCTAssertEqual(session.targetCPM, 925)
    }
}
