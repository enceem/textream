import XCTest
@testable import Textream

@MainActor
final class AudioCleanupTests: XCTestCase {
    func testRepeatedStopBeforeCaptureDoesNotInitializeMicrophone() {
        let recognizer = SpeechRecognizer()
        let start = ProcessInfo.processInfo.systemUptime
        recognizer.forceStop()
        recognizer.forceStop()
        XCTAssertFalse(recognizer.isListening)
        XCTAssertFalse(recognizer.isStarting)
        XCTAssertLessThan(ProcessInfo.processInfo.systemUptime - start, 10)
    }
}
