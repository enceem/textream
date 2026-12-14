import CucumberSwift
import Foundation
import XCTest
@testable import Textream

private struct NoOpRecentDocumentRegisterer: RecentDocumentRegistering {
    func register(_: URL) {}
}

extension Cucumber: @retroactive StepImplementation {
    public var bundle: Bundle {
        class FeatureBundle {}
        return Bundle(for: FeatureBundle.self)
    }

    public func setupSteps() {
        var service: TextreamService?
        var directoryURL: URL?
        var expectedPages: [String] = []
        var lastDocumentURLBeforeScenario: String?
        var microphoneHealthStatus: MicrophoneHealthStatus?
        var microphoneWarning: String?

        BeforeScenario { _ in
            MainActor.assumeIsolated {
                lastDocumentURLBeforeScenario = UserDefaults.standard.string(forKey: "lastDocumentURL")
                microphoneHealthStatus = nil
                microphoneWarning = nil
            }
        }

        Given("the presenter has a two-page script") { _, _ in
            MainActor.assumeIsolated {
                let directory = FileManager.default.temporaryDirectory
                    .appendingPathComponent("TextreamAcceptance-\(UUID().uuidString)", isDirectory: true)
                do {
                    try FileManager.default.createDirectory(
                        at: directory,
                        withIntermediateDirectories: true
                    )
                } catch {
                    XCTFail("could not create an isolated script folder: \(error)")
                    return
                }

                let pages = ["Welcome to the opening line.", "The second page follows."]
                let presenter = service ?? TextreamService(
                    recentDocumentRegisterer: NoOpRecentDocumentRegisterer()
                )
                presenter.pages = pages
                presenter.savedPages = [""]
                presenter.currentPageIndex = 0
                presenter.readPages = []
                presenter.currentFileURL = directory.appendingPathComponent("presentation.textream")

                directoryURL = directory
                expectedPages = pages
                service = presenter
            }
        }

        When("they save and reopen the script") { _, _ in
            MainActor.assumeIsolated {
                guard let service, let currentFileURL = service.currentFileURL else {
                    XCTFail("scenario did not prepare a script file")
                    return
                }
                service.saveFile()
                service.pages = ["Temporary edit that must be replaced on reopen."]
                service.openFileAtURL(currentFileURL)
            }
        }

        Then("both page texts and their order are preserved") { _, _ in
            MainActor.assumeIsolated {
                XCTAssertEqual(service?.pages, expectedPages)
                XCTAssertEqual(service?.currentPageIndex, 0)
            }
        }

        Given("microphone input has remained silent") { _, _ in
            microphoneHealthStatus = MicrophoneHealthStatus.classify(
                isRequested: true,
                isStarting: false,
                isListening: true,
                failure: nil,
                hasRecentAudio: true,
                isSilent: true,
                expectsSpeechRecognition: false,
                hasRecognizedSpeech: false
            )
        }

        Given("audio is reaching Textream but speech has not been recognized") { _, _ in
            microphoneHealthStatus = MicrophoneHealthStatus.classify(
                isRequested: true,
                isStarting: false,
                isListening: true,
                failure: nil,
                hasRecentAudio: true,
                isSilent: false,
                expectsSpeechRecognition: true,
                hasRecognizedSpeech: false
            )
        }

        When("Textream checks microphone health") { _, _ in
            microphoneWarning = microphoneHealthStatus?.warningMessage
        }

        Then("the warning distinguishes silence from speech that is not recognized") { _, _ in
            MainActor.assumeIsolated {
                XCTAssertEqual(microphoneHealthStatus, .silent)
                XCTAssertNotEqual(
                    microphoneHealthStatus?.warningMessage,
                    MicrophoneHealthStatus.audioNotRecognized.warningMessage
                )
            }
        }

        Then("the warning does not claim Teams has exclusive microphone access") { _, _ in
            MainActor.assumeIsolated {
                XCTAssertEqual(
                    microphoneHealthStatus,
                    MicrophoneHealthStatus.classify(
                        isRequested: true,
                        isStarting: false,
                        isListening: true,
                        failure: nil,
                        hasRecentAudio: true,
                        isSilent: true,
                        expectsSpeechRecognition: false,
                        hasRecognizedSpeech: false
                    )
                )
                XCTAssertTrue(microphoneWarning?.contains("Silence alone cannot show") == true)
                XCTAssertFalse(microphoneWarning?.localizedCaseInsensitiveContains("Teams has exclusive") == true)
            }
        }

        Then("the warning says audio is reaching Textream rather than calling the microphone unavailable") { _, _ in
            MainActor.assumeIsolated {
                XCTAssertEqual(microphoneHealthStatus, .audioNotRecognized)
                XCTAssertTrue(microphoneWarning?.contains("Audio is reaching Textream") == true)
                XCTAssertNotEqual(microphoneHealthStatus, .unavailable)
            }
        }

        AfterScenario { _ in
            MainActor.assumeIsolated {
                if let lastDocumentURLBeforeScenario {
                    UserDefaults.standard.set(lastDocumentURLBeforeScenario, forKey: "lastDocumentURL")
                } else {
                    UserDefaults.standard.removeObject(forKey: "lastDocumentURL")
                }
                service?.currentFileURL = nil
                service?.pages = [""]
                service?.savedPages = [""]
                service?.currentPageIndex = 0
                service?.readPages = []
                if let directoryURL {
                    try? FileManager.default.removeItem(at: directoryURL)
                }
                directoryURL = nil
                expectedPages = []
                microphoneHealthStatus = nil
                microphoneWarning = nil
                lastDocumentURLBeforeScenario = nil
            }
        }
    }
}
