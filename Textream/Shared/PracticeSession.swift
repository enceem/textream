import Foundation
import Observation

@Observable
@MainActor
final class PracticeSessionModel {
    let script: String
    let cpm: Double
    let audio: PracticeAudio
    let progressStore: PracticeProgressStore

    private(set) var mode: PracticeMode = .listenRepeat
    private(set) var prompts: [PracticePrompt] = []
    private(set) var promptIndex = 0
    private(set) var retryCount = 0
    private(set) var pointsEarned = 0
    private(set) var feedback = ""
    private(set) var feedbackIsSuccess = false
    private(set) var didCompleteSession = false
    private(set) var heardPrompt = false

    private(set) var selectedGroupID: String?
    var targetCPM: Int {
        min(3000, max(100, Int(min(3000, cpm))) + (mode == .speedChallenge ? promptIndex * 25 : 0))
    }

    var currentPrompt: PracticePrompt? {
        guard prompts.indices.contains(promptIndex) else { return nil }
        return prompts[promptIndex]
    }

    var progressFraction: Double {
        guard !prompts.isEmpty else { return 0 }
        return Double(min(promptIndex + (didCompleteSession ? 1 : 0), prompts.count))
            / Double(prompts.count)
    }

    init(
        script: String,
        cpm: Double,
        audio: PracticeAudio? = nil,
        progressStore: PracticeProgressStore? = nil
    ) {
        self.script = script
        self.cpm = cpm.isFinite ? max(0, cpm) : 0
        self.audio = audio ?? PracticeAudio()
        self.progressStore = progressStore ?? PracticeProgressStore()
        if self.audio.localeIdentifier.isEmpty {
            self.audio.localeIdentifier = "de-CH"
        }
        refreshPrompts()
    }

    func selectMode(_ newMode: PracticeMode) {
        guard mode != newMode else { return }
        mode = newMode
        selectedGroupID = nil
        restartSession()
    }

    func selectGroup(_ id: String?) {
        guard selectedGroupID != id else { return }
        selectedGroupID = id
        restartSession()
    }

    func setLocale(_ identifier: String) {
        guard ["de-CH", "de-DE", "de-AT"].contains(identifier) else { return }
        audio.stop()
        heardPrompt = false
        audio.localeIdentifier = identifier
    }

    func listen() {
        guard let prompt = currentPrompt, !didCompleteSession else { return }
        audio.listen(prompt.audioText)
        heardPrompt = true
    }

    func record() {
        guard let prompt = currentPrompt,
              !prompt.isQuiz, !feedbackIsSuccess,
              !didCompleteSession else { return }
        audio.record { [weak self] result in
            self?.handleRecognition(result)
        }
    }

    func replay() {
        guard audio.canReplay else { return }
        audio.replay()
    }

    /// A nil result means the recognizer was uncertain. It leaves score,
    /// accuracy, streak, and weak-sound history untouched.
    func handleRecognition(_ result: String?) {
        guard let prompt = currentPrompt, !prompt.isQuiz, !feedbackIsSuccess, !didCompleteSession else { return }
        guard let result, !result.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            feedback = "Ich war unsicher. Versuch es noch einmal."
            feedbackIsSuccess = false
            return
        }
        submit(result, expected: prompt.expectedText, soundID: prompt.soundID)
    }

    func choose(_ option: String) {
        guard let prompt = currentPrompt, prompt.isQuiz, !feedbackIsSuccess, !didCompleteSession,
              mode != .minimalPairs || heardPrompt else { return }
        submit(option, expected: prompt.answer ?? prompt.expectedText, soundID: prompt.soundID)
    }

    func retry() {
        guard !didCompleteSession, !feedbackIsSuccess else { return }
        audio.stop()
        feedback = ""
        feedbackIsSuccess = false
        heardPrompt = false
    }

    func next() {
        guard feedbackIsSuccess, !didCompleteSession, !prompts.isEmpty else { return }
        audio.stop()
        if promptIndex + 1 >= prompts.count {
            completeSession()
            return
        }
        promptIndex += 1
        retryCount = 0
        pointsEarned = 0
        feedback = ""
        feedbackIsSuccess = false
        heardPrompt = false
    }

    func stop() {
        audio.stop()
    }

    func restartSession() {
        audio.stop()
        promptIndex = 0
        retryCount = 0
        pointsEarned = 0
        feedback = ""
        feedbackIsSuccess = false
        didCompleteSession = false
        heardPrompt = false
        refreshPrompts()
    }

    private func submit(_ response: String, expected: String, soundID: String) {
        guard let prompt = currentPrompt else { return }
        guard prompt.isQuiz ? response == expected : PracticeScoring.matches(
            response,
            target: expected,
            localeIdentifier: audio.localeIdentifier
        ) else {
            let missedWords: [String]
            if mode == .sentences || mode == .speedChallenge
                || ((mode == .readAloud || mode == .weakReview)
                    && prompt.expectedText.split(whereSeparator: \.isWhitespace).count > 1) {
                missedWords = PracticeScoring.missedWords(
                    expected: prompt.expectedText,
                    recognized: response,
                    localeIdentifier: audio.localeIdentifier
                )
            } else {
                missedWords = [prompt.audioText]
            }
            progressStore.recordMistake(soundID: soundID, missedWords: missedWords)
            retryCount += 1
            pointsEarned = 0
            feedback = "Fast. Hör noch einmal hin und versuch es erneut."
            feedbackIsSuccess = false
            return
        }

        pointsEarned = progressStore.recordCorrectAnswer(
            soundID: soundID,
            attempt: retryCount + 1
        )
        feedback = "Gut erkannt! +\(pointsEarned) Punkte"
        feedbackIsSuccess = true
        if mode == .speedChallenge, audio.lastDuration > 0 {
            let measured = Double(prompt.expectedText.count) * 60 / max(0.1, audio.lastDuration)
            progressStore.recordSpeed(cpm: measured)
            feedback += " · \(Int(measured.rounded())) CPM"
        }
    }

    private func completeSession() {
        guard !didCompleteSession else { return }
        didCompleteSession = true
        progressStore.completeSession()
        audio.stop()
        pointsEarned = PracticeScoring.sessionCompletionPoints
        feedback = "Einheit abgeschlossen! +20 Punkte"
        feedbackIsSuccess = true
    }

    private func refreshPrompts() {
        prompts = PracticeCatalog.prompts(
            for: mode,
            script: script,
            weakSoundIDs: progressStore.progress.weakSoundIDs,
            weakWords: progressStore.progress.frequentlyMissedWords
        ).filter { selectedGroupID == nil || $0.soundID == selectedGroupID }
    }
}

@Observable
@MainActor
final class PracticeWarmupSession {
    let plan: PracticeWarmupPlan

    private(set) var stepIndex = 0
    private(set) var secondsRemaining: Int
    private(set) var isPaused = false
    private(set) var isStopped = false
    private(set) var isComplete = false
    private(set) var passageCPM: Int?
    private var lastPassageElapsed = 0

    /// The user marks the last word. Paused time never enters this interval.
    func finishPassage() {
        guard !isPaused, !isComplete, !isStopped, let step = currentStep,
              ["reading", "presentation"].contains(step.id), let sample = step.sample else { return }
        let elapsed = step.seconds - secondsRemaining
        let interval = elapsed - lastPassageElapsed
        guard interval > 0 else { return }
        passageCPM = Int((Double(ReadingTimeline(sample).count) * 60 / Double(interval)).rounded())
        lastPassageElapsed = elapsed
    }

    var currentStep: PracticeWarmupStep? {
        guard plan.steps.indices.contains(stepIndex) else { return nil }
        return plan.steps[stepIndex]
    }

    var progressFraction: Double {
        guard plan.totalSeconds > 0 else { return 1 }
        let completedBeforeStep = plan.steps.prefix(stepIndex).reduce(0) { $0 + $1.seconds }
        let elapsedInStep = max(0, (currentStep?.seconds ?? 0) - secondsRemaining)
        return min(1, Double(completedBeforeStep + elapsedInStep) / Double(plan.totalSeconds))
    }

    init(plan: PracticeWarmupPlan) {
        self.plan = plan
        secondsRemaining = plan.steps.first?.seconds ?? 0
    }

    func pauseOrResume() {
        guard !isStopped, !isComplete else { return }
        isPaused.toggle()
    }

    func tick() {
        guard !isPaused, !isStopped, !isComplete else { return }
        guard secondsRemaining > 1 else {
            advance()
            return
        }
        secondsRemaining -= 1
    }

    func skip() {
        guard !isStopped, !isComplete else { return }
        advance()
    }

    func stop() {
        isStopped = true
        isPaused = true
    }

    private func advance() {
        guard stepIndex + 1 < plan.steps.count else {
            isComplete = true
            secondsRemaining = 0
            return
        }
        passageCPM = nil
        lastPassageElapsed = 0
        stepIndex += 1
        secondsRemaining = plan.steps[stepIndex].seconds
    }
}

enum PracticeGraphemeHighlighter {
    static func ranges(in text: String, focusGraphemes: [String]) -> [NSRange] {
        guard !text.isEmpty else { return [] }
        var matches: [NSRange] = []
        for grapheme in focusGraphemes where !grapheme.isEmpty {
            var searchStart = text.startIndex
            while searchStart < text.endIndex,
                  let range = text.range(
                    of: grapheme,
                    options: [.caseInsensitive],
                    range: searchStart..<text.endIndex
                  ) {
                matches.append(NSRange(range, in: text))
                searchStart = range.upperBound
            }
        }

        let longestFirst = matches.sorted {
            if $0.location == $1.location { return $0.length > $1.length }
            return $0.location < $1.location
        }
        var accepted: [NSRange] = []
        for range in longestFirst where accepted.allSatisfy({ NSIntersectionRange($0, range).length == 0 }) {
            accepted.append(range)
        }
        return accepted.sorted { $0.location < $1.location }
    }
}

extension PracticeWarmupSession {
    func guide(text: String, cpm: Int) -> (line: String, focus: String, caption: String) {
        let elapsed = max(0, (currentStep?.seconds ?? 0) - secondsRemaining)
        let interval = 30
        let increments = currentStep?.id == "faster" ? elapsed / interval : 0
        let rate = min(3000, max(100, cpm))
        let prior = (0..<increments).reduce(0) { $0 + max(100, rate - (increments - $1) * 25) * interval }
        let position = (prior + rate * (elapsed - increments * interval)) / 60
        let words = text.split(whereSeparator: \.isWhitespace)
        let line = words.joined(separator: " ")
        let timeline = ReadingTimeline(line)
        let progress = Double(position % (line.count + 1))
        let index = min(words.count - 1, Int(timeline.wordProgress(for: progress)))
        return (line, index < 0 ? "" : String(words[index]), "Richttempo · \(rate) CPM")
    }
}
