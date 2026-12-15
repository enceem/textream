import XCTest
@testable import Textream

final class SpeechRecognizerMicrophoneHealthTests: XCTestCase {
    func testStartupGraceAndInputFailures() {
        var monitor = MicrophoneHealthMonitor()
        monitor.beginListening(at: 100)
        monitor.recordAudioLevel(0.2, at: 101.5)

        XCTAssertEqual(status(monitor, at: 101.99), .starting)
        XCTAssertEqual(status(monitor, at: 102), .receivingAudio)

        monitor.setFailure(.permissionDenied)
        XCTAssertEqual(status(monitor, isListening: false, at: 102), .permissionDenied)

        monitor.setFailure(.unavailable)
        XCTAssertEqual(status(monitor, isListening: false, at: 102), .unavailable)
    }

    func testStaleSamplesBecomeUnavailable() {
        var monitor = MicrophoneHealthMonitor()
        monitor.beginListening(at: 0)
        monitor.recordAudioLevel(0.2, at: 2)

        XCTAssertEqual(status(monitor, at: 2), .receivingAudio)
        XCTAssertEqual(status(monitor, at: 3.501), .unavailable)
    }

    func testSustainedSilenceAndUnrecognizedSpeechHaveDistinctStatuses() {
        var silentMonitor = MicrophoneHealthMonitor()
        silentMonitor.beginListening(at: 0)
        silentMonitor.recordAudioLevel(0, at: 4.9)
        XCTAssertEqual(status(silentMonitor, at: 5), .silent)

        var speechMonitor = MicrophoneHealthMonitor()
        speechMonitor.beginListening(at: 0)
        speechMonitor.recordAudioLevel(0.2, at: 5)
        XCTAssertEqual(
            status(speechMonitor, requiresSpeechRecognition: true, at: 5.1),
            .audioNotRecognized
        )
        XCTAssertEqual(
            status(
                speechMonitor,
                requiresSpeechRecognition: true,
                hasRecognizedSpeech: true,
                at: 5.1
            ),
            .receivingAudio
        )
    }

    func testResetClearsFailuresAndAudioSamples() {
        var monitor = MicrophoneHealthMonitor()
        monitor.beginListening(at: 0)
        monitor.recordAudioLevel(0.2, at: 2)
        monitor.setFailure(.unavailable)
        monitor.clearFailure()

        XCTAssertEqual(status(monitor, at: 2), .receivingAudio)

        monitor.setFailure(.permissionDenied)
        monitor.reset()

        XCTAssertEqual(
            status(monitor, isRequested: false, isListening: false, at: 10),
            .inactive
        )
        XCTAssertEqual(status(monitor, at: 10), .starting)

        monitor.beginListening(at: 10)
        monitor.recordAudioLevel(0.2, at: 10.5)
        XCTAssertEqual(status(monitor, at: 12), .receivingAudio)
    }

    private func status(
        _ monitor: MicrophoneHealthMonitor,
        isRequested: Bool = true,
        isListening: Bool = true,
        requiresSpeechRecognition: Bool = false,
        hasRecognizedSpeech: Bool = false,
        at now: TimeInterval
    ) -> MicrophoneHealthStatus {
        monitor.status(
            isRequested: isRequested,
            isStarting: false,
            isListening: isListening,
            requiresSpeechRecognition: requiresSpeechRecognition,
            hasRecognizedSpeech: hasRecognizedSpeech,
            at: now
        )
    }
}