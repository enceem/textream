import XCTest
@testable import Textream

final class MicrophoneHealthStatusTests: XCTestCase {
    func testPermissionDenialIsReportedSeparatelyFromUnavailableInput() {
        XCTAssertEqual(
            classify(isListening: false, failure: .permissionDenied, hasRecentAudio: false),
            .permissionDenied
        )
        XCTAssertEqual(
            classify(isListening: false, failure: .unavailable, hasRecentAudio: false),
            .unavailable
        )
    }

    func testMissingRecentAudioIsUnavailable() {
        XCTAssertEqual(classify(hasRecentAudio: false), .unavailable)
    }

    func testSustainedSilenceDiffersFromAudioWithoutRecognizedSpeech() {
        let silent = classify(isSilent: true, expectsSpeechRecognition: true)
        let unrecognized = classify(expectsSpeechRecognition: true, hasRecognizedSpeech: false)

        XCTAssertEqual(silent, .silent)
        XCTAssertEqual(unrecognized, .audioNotRecognized)
        XCTAssertNotEqual(silent.warningMessage, unrecognized.warningMessage)
    }

    func testRecognizedSpeechAndInactiveInputDoNotShowWarnings() {
        XCTAssertEqual(classify(), .receivingAudio)
        XCTAssertEqual(classify(isRequested: false), .inactive)
        XCTAssertNil(MicrophoneHealthStatus.receivingAudio.warningMessage)
    }

    func testSilenceWarningDoesNotClaimTeamsHasExclusiveAccess() throws {
        let warning = try XCTUnwrap(MicrophoneHealthStatus.silent.warningMessage)

        XCTAssertTrue(warning.contains("Silence alone cannot show whether another app has exclusive access."))
        XCTAssertFalse(warning.localizedCaseInsensitiveContains("Teams has exclusive access"))
    }

    private func classify(
        isRequested: Bool = true,
        isStarting: Bool = false,
        isListening: Bool = true,
        failure: MicrophoneInputFailure? = nil,
        hasRecentAudio: Bool = true,
        isSilent: Bool = false,
        expectsSpeechRecognition: Bool = false,
        hasRecognizedSpeech: Bool = true
    ) -> MicrophoneHealthStatus {
        MicrophoneHealthStatus.classify(
            isRequested: isRequested,
            isStarting: isStarting,
            isListening: isListening,
            failure: failure,
            hasRecentAudio: hasRecentAudio,
            isSilent: isSilent,
            expectsSpeechRecognition: expectsSpeechRecognition,
            hasRecognizedSpeech: hasRecognizedSpeech
        )
    }
}