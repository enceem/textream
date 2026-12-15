import Foundation
import SwiftUI
import XCTest
#if os(macOS)
import AppKit
@testable import Textream
#else
import UIKit
@testable import TextreamiOS
#endif

@MainActor
private final class PracticeAudioFixture: PracticeAudio {
    private(set) var spokenSamples: [String] = []
    private(set) var recordCount = 0
    private(set) var finishCount = 0
    private(set) var stopCount = 0
    private(set) var replayCount = 0
    private var completion: ((String?) -> Void)?

    override func listen(_ text: String) {
        spokenSamples.append(text)
        canReplay = true
    }

    override func record(onResult: @escaping (String?) -> Void) {
        recordCount += 1
        completion = onResult
        isRecording = true
    }

    override func finish() {
        finishCount += 1
        isRecording = false
    }

    override func stop() {
        stopCount += 1
        isRecording = false
    }

    override func replay() {
        replayCount += 1
    }

    func returnTranscript(_ text: String?) {
        isRecording = false
        let callback = completion
        completion = nil
        callback?(text)
    }
}

#if os(iOS)
nonisolated final class PracticeTests: XCTestCase {}
#else
final class PracticeTests: XCTestCase {}
#endif

extension PracticeTests {
    @MainActor
    private func makeStore() -> (PracticeProgressStore, UserDefaults, String) {
        let suite = "PracticeTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let key = "progress"
        return (PracticeProgressStore(defaults: defaults, storageKey: key), defaults, suite)
    }

    @MainActor
    func testScoringAwardsFirstTryRetryAndStreakMilestones() {
        XCTAssertEqual(PracticeScoring.answerPoints(attempt: 1, streak: 1), 10)
        XCTAssertEqual(PracticeScoring.answerPoints(attempt: 2, streak: 2), 5)
        XCTAssertEqual(PracticeScoring.answerPoints(attempt: 1, streak: 5), 20)
        XCTAssertEqual(PracticeScoring.answerPoints(attempt: 2, streak: 10), 30)
        XCTAssertEqual(PracticeScoring.sessionCompletionPoints, 20)
    }

    @MainActor
    func testProgressStoresPerSoundAccuracyMissedWordsAndBestSpeed() throws {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }

        store.recordMistake(soundID: "ich-laut", word: "Kirche")
        store.recordMistake(soundID: "ich-laut", word: "Kirche")
        store.recordMistake(soundID: "umlauts", word: "schön")
        store.recordCorrectAnswer(soundID: "ich-laut", attempt: 2)
        store.recordCorrectAnswer(soundID: "ich-laut", attempt: 1)
        store.recordSpeed(cpm: 230)
        store.recordSpeed(cpm: 180)

        XCTAssertEqual(store.progress.accuracy(for: "ich-laut"), 0.5)
        XCTAssertEqual(store.progress.weakSoundIDs.first, "umlauts")
        XCTAssertEqual(store.progress.frequentlyMissedWords.first, "Kirche")
        XCTAssertEqual(store.progress.personalBestCPM, 230)
        let restored = PracticeProgressStore(defaults: defaults, storageKey: "progress")
        XCTAssertEqual(restored.progress, store.progress)
    }

    @MainActor
    func testSwissNormalizationAcceptsCasePunctuationUmlautsAndSharpS() {
        XCTAssertTrue(PracticeScoring.matches("SCHÖN!", target: "schön", localeIdentifier: "de-CH"))
        XCTAssertTrue(PracticeScoring.matches("DREISSIG.", target: "dreißig", localeIdentifier: "de-CH"))
        XCTAssertFalse(PracticeScoring.matches("schon", target: "schön", localeIdentifier: "de-CH"))
        XCTAssertFalse(PracticeScoring.matches("ich", target: "ach", localeIdentifier: "de-CH"))
        XCTAssertTrue(PracticeScoring.matches("13", target: "13", localeIdentifier: "de-CH"))
        XCTAssertTrue(PracticeScoring.matches("30", target: "30", localeIdentifier: "de-CH"))
        XCTAssertTrue(PracticeScoring.matches("333", target: "333", localeIdentifier: "de-CH"))
        XCTAssertTrue(PracticeScoring.matches("1.234,56", target: "1234,56", localeIdentifier: "de-CH"))
        XCTAssertFalse(PracticeScoring.matches("1.234,56", target: "123456", localeIdentifier: "de-CH"))
        XCTAssertTrue(PracticeScoring.matches("13/30/333", target: "13, 30; 333", localeIdentifier: "de-CH"))
        XCTAssertEqual(
            PracticeScoring.normalized("13 / 30 / 333", localeIdentifier: "de-CH"),
            "13 30 333"
        )
    }

    @MainActor
    func testUnknownRecognitionDoesNotChangeProgressOrStreak() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.recordCorrectAnswer(soundID: "sch", attempt: 1)
        let before = store.progress
        let audio = PracticeAudioFixture()
        let session = PracticeSessionModel(script: "", cpm: 190, audio: audio, progressStore: store)

        session.handleRecognition(nil)

        XCTAssertEqual(store.progress, before)
        XCTAssertTrue(session.feedback.contains("unsicher"))
        XCTAssertEqual(session.retryCount, 0)
        XCTAssertEqual(session.pointsEarned, 0)
    }

    @MainActor
    func testRecordingRetriesAndScoresOnlyRecognizedWords() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let audio = PracticeAudioFixture()
        let session = PracticeSessionModel(script: "", cpm: 190, audio: audio, progressStore: store)
        let target = session.currentPrompt!.expectedText

        session.record()
        XCTAssertEqual(audio.recordCount, 1)
        audio.returnTranscript(nil)
        XCTAssertEqual(store.progress.points, 0)
        XCTAssertEqual(store.progress.currentStreak, 0)

        session.retry()
        session.record()
        audio.returnTranscript("incorrect")
        XCTAssertEqual(session.retryCount, 1)
        XCTAssertEqual(store.progress.points, 0)
        XCTAssertEqual(store.progress.frequentlyMissedWords, [target])

        session.retry()
        session.record()
        audio.returnTranscript(target.uppercased() + "!")
        XCTAssertEqual(store.progress.points, 5)
        XCTAssertEqual(store.progress.currentStreak, 1)
        XCTAssertEqual(store.progress.accuracy(for: session.currentPrompt!.soundID), 0.5)
    }

    @MainActor
    func testSoundChoiceQuizUsesSoundLabelsAndCanRetry() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let audio = PracticeAudioFixture()
        let session = PracticeSessionModel(script: "", cpm: 190, audio: audio, progressStore: store)
        session.selectMode(.soundChoice)
        let prompt = session.currentPrompt!

        XCTAssertTrue(prompt.isQuiz)
        XCTAssertTrue(prompt.choices.allSatisfy { $0.contains("Laut") || $0.contains("«") })
        XCTAssertFalse(prompt.choices.contains(prompt.audioText))
        session.listen()
        XCTAssertEqual(audio.spokenSamples.last, prompt.audioText)

        let incorrect = prompt.choices.first { $0 != prompt.answer }!
        session.choose(incorrect)
        XCTAssertFalse(session.feedbackIsSuccess)
        XCTAssertEqual(store.progress.points, 0)
        session.retry()
        session.listen()
        session.choose(prompt.answer!)
        XCTAssertTrue(session.feedbackIsSuccess)
        XCTAssertEqual(store.progress.points, 5)
    }

    @MainActor
    func testMinimalPairChoiceWaitsForListen() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let audio = PracticeAudioFixture()
        let session = PracticeSessionModel(script: "", cpm: 190, audio: audio, progressStore: store)
        session.selectMode(.minimalPairs)
        let prompt = session.currentPrompt!

        session.choose(prompt.answer!)
        XCTAssertEqual(store.progress.points, 0)
        XCTAssertFalse(session.feedbackIsSuccess)
        session.next()
        XCTAssertEqual(session.promptIndex, 0)

        session.listen()
        session.choose(prompt.answer!)
        XCTAssertTrue(session.feedbackIsSuccess)
        XCTAssertEqual(store.progress.points, 10)
        session.choose(prompt.choices.first { $0 != prompt.answer }!)
        XCTAssertEqual(store.progress.points, 10, "A completed prompt cannot score twice.")
    }

    @MainActor
    func testCompletionAddsTwentyOnceAndRetainsLocalBest() {
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let audio = PracticeAudioFixture()
        let session = PracticeSessionModel(script: "", cpm: 195, audio: audio, progressStore: store)
        session.selectMode(.sentences)

        while !session.didCompleteSession {
            guard let prompt = session.currentPrompt else {
                XCTFail("Session ended without a completion state")
                return
            }
            if !session.feedbackIsSuccess {
                session.handleRecognition(prompt.expectedText)
            }
            session.next()
        }
        let points = store.progress.points
        let completed = store.progress.completedSessions
        let stopCount = audio.stopCount

        session.next()

        XCTAssertEqual(store.progress.points, points)
        XCTAssertEqual(store.progress.completedSessions, completed)
        XCTAssertEqual(audio.stopCount, stopCount)
        XCTAssertEqual(points, store.progress.recognizedAnswers * 10
                       + [5, 10].reduce(0) { $0 + ($1 == 5 ? 10 : 25) }
                       + PracticeScoring.sessionCompletionPoints, "streak and completion points are retained")
    }

    @MainActor
    func testSentenceMistakesStoreOnlyIncorrectWordsForWeakReview() {
        for mode in [PracticeMode.sentences, .speedChallenge] {
            let (store, defaults, suite) = makeStore()
            defer { defaults.removePersistentDomain(forName: suite) }
            let audio = PracticeAudioFixture()
            let session = PracticeSessionModel(script: "", cpm: 190, audio: audio, progressStore: store)
            session.selectMode(mode)
            let prompt = session.currentPrompt!
            let recognized = "Ich möchte das Fenster noch ein wenig heller machen."

            XCTAssertEqual(prompt.expectedText, "Ich möchte das Licht noch ein wenig heller machen.")
            XCTAssertEqual(
                PracticeScoring.missedWords(
                    expected: prompt.expectedText,
                    recognized: recognized,
                    localeIdentifier: "de-CH"
                ),
                ["Licht"]
            )

            session.handleRecognition(recognized)

            XCTAssertEqual(store.progress.weakSoundCounts[prompt.soundID], 1)
            XCTAssertEqual(store.progress.attemptsBySound[prompt.soundID], 1)
            XCTAssertEqual(store.progress.frequentlyMissedWords, ["Licht"])

            session.selectMode(.weakReview)
            XCTAssertEqual(session.prompts.map(\.expectedText), ["Licht"])
        }
    }

    @MainActor
    func testSelectedSoundGroupLimitsReadAloudAndWarmupPlansStayUnscored() {
        let audio = PracticeAudioFixture()
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let session = PracticeSessionModel(script: "Meine schöne Präsentation. Ich spreche klar.", cpm: 180,
                                           audio: audio, progressStore: store)
        XCTAssertEqual(audio.localeIdentifier, "de-CH")
        session.setLocale("de-AT")
        XCTAssertEqual(audio.localeIdentifier, "de-AT")
        session.setLocale("fr-FR")
        XCTAssertEqual(audio.localeIdentifier, "de-AT")
        session.selectMode(.readAloud)
        session.selectGroup("umlauts")
        XCTAssertEqual(session.selectedGroupID, "umlauts")
        XCTAssertTrue(session.prompts.allSatisfy { $0.soundID == "umlauts" })

        for minutes in [2, 5, 10] {
            let plan = PracticeWarmupPlan.make(minutes: minutes, weakSoundIDs: ["ach-laut"])
            XCTAssertEqual(plan.totalSeconds, minutes * 60)
            let warmup = PracticeWarmupSession(plan: plan)
            let original = store.progress
            warmup.pauseOrResume()
            warmup.tick()
            XCTAssertEqual(warmup.secondsRemaining, plan.steps[0].seconds)
            warmup.pauseOrResume()
            warmup.skip()
            XCTAssertEqual(warmup.stepIndex, 1)
            warmup.stop()
            XCTAssertEqual(store.progress, original)
        }
    }

    @MainActor
    func testCatalogCoversGermanTargetsAndPersonalTextExtraction() {
        let ids = Set(PracticeCatalog.groups.map(\.id))
        for id in [
            "ich-laut", "ach-laut", "sch", "tsch", "chs", "sibilants",
            "st-sp", "z-tz", "umlauts", "vowel-length", "voicing",
            "clusters", "tongue-twisters", "numbers", "presentation"
        ] {
            XCTAssertTrue(ids.contains(id), "Missing practice group: \(id)")
        }
        XCTAssertTrue(PracticeCatalog.group(id: "tsch")!.examples.contains("Tschüss"))
        XCTAssertFalse(PracticeCatalog.group(id: "tsch")!.examples.contains("Tisch"))
        let personal = PracticeCatalog.scriptPrompts("[Pause] Ich spreche ruhig. Ich spreche schön.")
        XCTAssertEqual(personal.map(\.expectedText), ["Ich", "spreche", "schön"])
        XCTAssertEqual(Set(personal.map(\.expectedText)).count, personal.count)
        XCTAssertFalse(personal.contains { $0.expectedText.contains("Pause") })
        XCTAssertFalse(PracticeCatalog.prompts(for: .minimalPairs).contains {
            $0.choices.count != 2
        })
    }

    @MainActor
    func testGraphemeHighlightingPreservesComposedEmojiAndResolvesOverlap() {
        let text = "👩🏽‍💻 Tschüss · schön"
        let nsText = text as NSString
        let ranges = PracticeGraphemeHighlighter.ranges(in: text, focusGraphemes: ["tsch", "sch", "ö"])
        let words = ranges.map { nsText.substring(with: $0) }

        XCTAssertEqual(words, ["Tsch", "sch", "ö"])
        XCTAssertTrue(ranges.allSatisfy {
            nsText.rangeOfComposedCharacterSequences(for: $0) == $0
        })
    }

    @MainActor
    func testPracticeViewHostsWithLocalScriptAndWithoutStartingAudio() {
        let audio = PracticeAudioFixture()
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        let view = PracticeView(
            script: "Heute sprechen wir über unsere Idee.",
            cpm: 190,
            audio: audio,
            progressStore: store
        )

        #if os(macOS)
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 760, height: 900)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.height, 300)
        #else
        let host = UIHostingController(rootView: view)
        let size = host.sizeThatFits(in: CGSize(width: 760, height: 1000))
        XCTAssertGreaterThan(size.height, 300)
        #endif
        XCTAssertEqual(audio.recordCount, 0)
        XCTAssertEqual(audio.spokenSamples, [])
    }
}

extension PracticeTests {
    @MainActor
    func testSpokenNumbersRegionalSpellingAndReview() throws {
        let prompts = PracticeCatalog.prompts(for: .readAloud).filter { $0.soundID == "numbers" }
        XCTAssertEqual(prompts.count, 4)
        for prompt in prompts {
            XCTAssertTrue(PracticeScoring.matches(prompt.audioText, target: prompt.expectedText, localeIdentifier: "de-CH"))
        }
        XCTAssertTrue(PracticeScoring.matches("dreißig", target: "30", localeIdentifier: "de-DE"))
        XCTAssertFalse(PracticeScoring.matches("dreizehn", target: "30", localeIdentifier: "de-CH"))
        XCTAssertEqual(PracticeCatalog.prompts(for: .weakReview, weakSoundIDs: ["sch"]).first?.soundID, "sch")
        XCTAssertEqual(PracticeWarmupPlan.make(minutes: 4).minutes, 5)
        let (store, defaults, suite) = makeStore()
        defer { defaults.removePersistentDomain(forName: suite) }
        store.recordMistake(soundID: "ich-laut", word: "ich")
        store.recordMistake(soundID: "tsch", word: "Tschüss")
        XCTAssertEqual(store.progress.weakSoundIDs, ["ich-laut", "tsch"])
        XCTAssertEqual(store.progress.frequentlyMissedWords, ["ich", "Tschüss"])
    }
}
