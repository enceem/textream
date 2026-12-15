import Foundation
import Observation

enum PracticeMode: String, CaseIterable, Identifiable, Codable {
    case listenRepeat
    case readAloud
    case soundChoice
    case minimalPairs
    case sentences
    case speedChallenge
    case personalScript
    case weakReview

    var id: String { rawValue }

    var title: String {
        switch self {
        case .listenRepeat: "Hören & nachsprechen"
        case .readAloud: "Laut lesen"
        case .soundChoice: "Hörwahl"
        case .minimalPairs: "Wortpaare"
        case .sentences: "Sätze"
        case .speedChallenge: "Tempochallenge"
        case .personalScript: "Eigener Text"
        case .weakReview: "Schwierige Laute"
        }
    }

    var symbol: String {
        switch self {
        case .listenRepeat: "ear"
        case .readAloud: "text.alignleft"
        case .soundChoice: "checklist"
        case .minimalPairs: "arrow.left.arrow.right"
        case .sentences: "text.quote"
        case .speedChallenge: "speedometer"
        case .personalScript: "doc.text.magnifyingglass"
        case .weakReview: "arrow.clockwise.circle"
        }
    }

    var instructions: String {
        switch self {
        case .listenRepeat: "Höre das Wort und sprich es danach."
        case .readAloud: "Lies den angezeigten Text in deinem Tempo vor."
        case .soundChoice: "Wähle den Laut der markierten Buchstaben."
        case .minimalPairs: "Achte auf den kleinen Lautunterschied."
        case .sentences: "Sprich den ganzen Satz klar und natürlich."
        case .speedChallenge: "Finde ein ruhiges Tempo, das du gut halten kannst."
        case .personalScript: "Übe schwierige Wörter aus deinem eigenen Text."
        case .weakReview: "Wiederhole Laute, die dir zuletzt schwerfielen."
        }
    }

    var isChoiceQuiz: Bool {
        self == .soundChoice || self == .minimalPairs
    }

    var showsTextBeforeRecording: Bool {
        self != .soundChoice && self != .minimalPairs && self != .listenRepeat
    }
}

struct PracticePrompt: Identifiable, Equatable {
    var id: String
    var soundID: String
    var instruction: String
    var text: String
    var audioText: String
    var expectedText: String
    var focusGraphemes: [String]
    var choices: [String] = []
    var answer: String? = nil

    var isQuiz: Bool { answer != nil }
}

struct PracticePair: Equatable {
    var first: String
    var second: String
}

struct PracticeSoundGroup: Identifiable, Equatable {
    var id: String
    var title: String
    var explanation: String
    var focusGraphemes: [String]
    var examples: [String]
    var sentences: [String]
    var pairs: [PracticePair]
}

enum PracticeScoring {
    static func answerPoints(attempt: Int, streak: Int) -> Int {
        let base = attempt <= 1 ? 10 : 5
        let bonus = streak == 5 ? 10 : (streak == 10 ? 25 : 0)
        return base + bonus
    }

    static let sessionCompletionPoints = 20

    static func normalized(_ text: String, localeIdentifier: String = "de-CH") -> String {
        let locale = Locale(identifier: localeIdentifier)
        let source = text.precomposedStringWithCanonicalMapping
            .lowercased(with: locale)
            .replacingOccurrences(of: "ß", with: "ss")
        let spokenNumbers = [
            "dreizehn": "13", "dreissig": "30", "dreihundertdreiunddreissig": "333",
            "eintausendzweihundertvierunddreissig komma fünf sechs": "1234,56",
            "tausendzweihundertvierunddreissig komma fünf sechs": "1234,56"
        ]
        let numeric = canonicalizeNumbers(in: spokenNumbers[source.trimmingCharacters(in: .punctuationCharacters)] ?? source)
        return numeric
            .split(whereSeparator: { $0.isWhitespace || $0.isPunctuation })
            .joined(separator: " ")
            .replacingOccurrences(of: "\u{E000}", with: ".")
    }

    private static func canonicalizeNumbers(in text: String) -> String {
        guard let expression = try? NSRegularExpression(
            pattern: #"(?<!\d)(?:\d{1,3}(?:\.\d{3})+|\d+)(?:[,.]\d+)?(?!\d)"#
        ) else { return text }
        let source = text as NSString
        let matches = expression.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return text }

        var result = ""
        var cursor = 0
        for match in matches {
            if match.range.location > cursor {
                result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            }
            let token = source.substring(with: match.range)
            let separator = token.lastIndex(where: { $0 == "," || $0 == "." })
            let hasFraction = separator.map { token.index(after: $0) < token.endIndex } ?? false
            if hasFraction, let separator {
                let integer = String(token[..<separator]).replacingOccurrences(of: ".", with: "")
                let fraction = token[token.index(after: separator)...]
                result += integer + "\u{E000}" + fraction
            } else {
                result += token.replacingOccurrences(of: ".", with: "")
            }
            cursor = NSMaxRange(match.range)
        }
        if cursor < source.length {
            result += source.substring(from: cursor)
        }
        return result
    }

    static func matches(_ spoken: String, target: String, localeIdentifier: String) -> Bool {
        !normalized(target, localeIdentifier: localeIdentifier).isEmpty
            && normalized(spoken, localeIdentifier: localeIdentifier)
                == normalized(target, localeIdentifier: localeIdentifier)
    }

    static func missedWords(
        expected: String,
        recognized: String,
        localeIdentifier: String
    ) -> [String] {
        let expectedWords = wordTokens(expected)
        let recognizedWords = wordTokens(recognized)
        let expectedKeys = expectedWords.map { normalized($0, localeIdentifier: localeIdentifier) }
        let recognizedKeys = recognizedWords.map { normalized($0, localeIdentifier: localeIdentifier) }
        let expectedCount = expectedWords.count
        let recognizedCount = recognizedWords.count

        var distances = Array(
            repeating: Array(repeating: 0, count: recognizedCount + 1),
            count: expectedCount + 1
        )
        for expectedIndex in 0...expectedCount {
            distances[expectedIndex][recognizedCount] = expectedCount - expectedIndex
        }
        for recognizedIndex in 0...recognizedCount {
            distances[expectedCount][recognizedIndex] = recognizedCount - recognizedIndex
        }

        for expectedIndex in (0..<expectedCount).reversed() {
            for recognizedIndex in (0..<recognizedCount).reversed() {
                let substitutionCost = expectedKeys[expectedIndex] == recognizedKeys[recognizedIndex] ? 0 : 1
                distances[expectedIndex][recognizedIndex] = min(
                    substitutionCost + distances[expectedIndex + 1][recognizedIndex + 1],
                    1 + distances[expectedIndex + 1][recognizedIndex],
                    1 + distances[expectedIndex][recognizedIndex + 1]
                )
            }
        }

        var missed: [String] = []
        var expectedIndex = 0
        var recognizedIndex = 0
        while expectedIndex < expectedCount || recognizedIndex < recognizedCount {
            if expectedIndex < expectedCount,
               recognizedIndex < recognizedCount,
               expectedKeys[expectedIndex] == recognizedKeys[recognizedIndex] {
                expectedIndex += 1
                recognizedIndex += 1
                continue
            }

            let bestDistance = distances[expectedIndex][recognizedIndex]
            if expectedIndex < expectedCount,
               recognizedIndex < recognizedCount,
               1 + distances[expectedIndex + 1][recognizedIndex + 1] == bestDistance {
                missed.append(expectedWords[expectedIndex])
                expectedIndex += 1
                recognizedIndex += 1
            } else if expectedIndex < expectedCount,
                      1 + distances[expectedIndex + 1][recognizedIndex] == bestDistance {
                missed.append(expectedWords[expectedIndex])
                expectedIndex += 1
            } else {
                recognizedIndex += 1
            }
        }
        return missed
    }

    private static func wordTokens(_ text: String) -> [String] {
        var words: [String] = []
        var currentWord = ""
        for character in text.precomposedStringWithCanonicalMapping {
            if character.isLetter || character.isNumber {
                currentWord.append(character)
            } else if !currentWord.isEmpty {
                words.append(currentWord)
                currentWord = ""
            }
        }
        if !currentWord.isEmpty {
            words.append(currentWord)
        }
        return words
    }
}

struct PracticeProgress: Codable, Equatable {
    var points = 0
    var currentStreak = 0
    var longestStreak = 0
    var completedSessions = 0
    var recognizedAnswers = 0
    var personalBestCPM = 0.0
    var weakSoundCounts: [String: Int] = [:]
    var attemptsBySound: [String: Int] = [:]
    var correctBySound: [String: Int] = [:]
    var missedWordCounts: [String: Int] = [:]

    var weakSoundIDs: [String] {
        attemptsBySound
            .filter { weakSoundCounts[$0.key, default: 0] > 0 }
            .sorted {
                let errorRate1 = Double(weakSoundCounts[$0.key, default: 0]) / Double(max($0.value, 1))
                let errorRate2 = Double(weakSoundCounts[$1.key, default: 0]) / Double(max($1.value, 1))
                if errorRate1 == errorRate2 { return $0.key < $1.key }
                return errorRate1 > errorRate2
            }
            .map(\.key)
    }

    var frequentlyMissedWords: [String] {
        missedWordCounts
            .filter { $0.value > 0 }
            .sorted {
                if $0.value == $1.value {
                    return $0.key.localizedStandardCompare($1.key) == .orderedAscending
                }
                return $0.value > $1.value
            }
            .map(\.key)
    }

    func accuracy(for soundID: String) -> Double? {
        guard let attempts = attemptsBySound[soundID], attempts > 0 else { return nil }
        return Double(correctBySound[soundID, default: 0]) / Double(attempts)
    }
}

@Observable
@MainActor
final class PracticeProgressStore {
    private(set) var progress: PracticeProgress

    private let defaults: UserDefaults
    private let storageKey: String

    init(
        defaults: UserDefaults = .standard,
        storageKey: String = "textream.speakingCoach.progress.v1"
    ) {
        self.defaults = defaults
        self.storageKey = storageKey
        if let data = defaults.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode(PracticeProgress.self, from: data) {
            progress = saved
        } else {
            progress = PracticeProgress()
        }
    }

    @discardableResult
    func recordCorrectAnswer(soundID: String, attempt: Int) -> Int {
        let nextStreak = progress.currentStreak + 1
        let points = PracticeScoring.answerPoints(attempt: attempt, streak: nextStreak)
        progress.points += points
        progress.currentStreak = nextStreak
        progress.longestStreak = max(progress.longestStreak, nextStreak)
        progress.recognizedAnswers += 1
        progress.attemptsBySound[soundID, default: 0] += 1
        progress.correctBySound[soundID, default: 0] += 1
        if let mistakes = progress.weakSoundCounts[soundID], mistakes > 0 {
            progress.weakSoundCounts[soundID] = mistakes - 1
        }
        save()
        return points
    }

    func recordMistake(soundID: String, word: String? = nil) {
        recordMistake(soundID: soundID, missedWords: word.map { [$0] } ?? [])
    }

    func recordMistake(soundID: String, missedWords: [String]) {
        progress.currentStreak = 0
        progress.weakSoundCounts[soundID, default: 0] += 1
        progress.attemptsBySound[soundID, default: 0] += 1
        var recordedWords = Set<String>()
        for word in missedWords where !word.isEmpty && recordedWords.insert(word).inserted {
            progress.missedWordCounts[word, default: 0] += 1
        }
        save()
    }

    func completeSession() {
        progress.points += PracticeScoring.sessionCompletionPoints
        progress.completedSessions += 1
        save()
    }

    func recordSpeed(cpm: Double) {
        guard cpm.isFinite, cpm > progress.personalBestCPM else { return }
        progress.personalBestCPM = cpm
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(progress) else { return }
        defaults.set(data, forKey: storageKey)
    }
}

struct PracticeWarmupStep: Identifiable, Equatable {
    var id: String
    var title: String
    var cue: String
    var sample: String?
    var seconds: Int
}

struct PracticeWarmupPlan: Identifiable, Equatable {
    var id: Int { minutes }
    var minutes: Int
    var steps: [PracticeWarmupStep]

    var totalSeconds: Int { steps.reduce(0) { $0 + $1.seconds } }

    static func make(minutes: Int, weakSoundIDs: [String] = []) -> PracticeWarmupPlan {
        switch minutes {
        case 2:
            return PracticeWarmupPlan(minutes: 2, steps: [
                .init(id: "breathe", title: "Ruhig atmen", cue: "Atme durch die Nase ein und langsam aus. Lass Schultern und Kiefer locker.", seconds: 30),
                .init(id: "hum", title: "Sanft summen", cue: "Summe bequem auf einer Tonhöhe. Spüre die leichte Vibration.", seconds: 30),
                .init(id: "lips", title: "Lippen und Vokale", cue: "Lockere Lippen und Zunge und sprich die Vokale weich und deutlich.", sample: "a – e – i – o – u", seconds: 30),
                .init(id: "phrase", title: "Ein kurzer Satz", cue: "Sprich den Satz einmal langsam, dann in deinem natürlichen Tempo.", sample: "Guten Morgen, schön, dass du da bist.", seconds: 30)
            ])
        case 5:
            return PracticeWarmupPlan(minutes: 5, steps: [
                .init(id: "breathe", title: "Atmen und summen", cue: "Atme entspannt aus. Summe danach auf einem bequemen Ton.", seconds: 60),
                .init(id: "vowels", title: "Vokale formen", cue: "Sprich die Vokale klar und ohne Druck.", sample: "a – e – i – o – u – ä – ö – ü", seconds: 60),
                .init(id: "consonants", title: "Konsonanten lösen", cue: "Sprich langsam, mit lockerer Zunge und präzisen Konsonanten.", sample: "pa – ta – ka · ba – da – ga", seconds: 60),
                .init(id: "twister", title: "Zungenbrecher", cue: "Wiederhole den Satz erst langsam, dann flüssiger.", sample: "Fischers Fritze fischt frische Fische.", seconds: 60),
                .init(id: "reading", title: "Laut lesen", cue: "Lies den Satz deutlich. Achte auf Pausen und einen ruhigen Atem.", sample: "Heute teile ich eine Idee, die uns gemeinsam weiterbringt.", seconds: 60)
            ])
        case 10:
            let focus = weakSoundIDs.first.flatMap { PracticeCatalog.group(id: $0) }?.examples.first
                ?? "Ich spreche klar und bleibe bei meinem Tempo."
            return PracticeWarmupPlan(minutes: 10, steps: [
                .init(id: "breathe", title: "Atem und Haltung", cue: "Stelle beide Füsse bequem auf. Atme ruhig aus und entspanne die Schultern.", seconds: 60),
                .init(id: "hum", title: "Summen und Vokale", cue: "Summe sanft und öffne dann die Vokale deutlich.", sample: "m – a – e – i – o – u – ä – ö – ü", seconds: 60),
                .init(id: "weak", title: "Schwieriger Laut", cue: "Sprich das Wort langsam und ohne den Laut zu forcieren.", sample: focus, seconds: 120),
                .init(id: "clusters", title: "Konsonantenverbindungen", cue: "Sprich jede Verbindung sauber, dann im ganzen Wort.", sample: "Strumpf · Herbst · Pflanze · Angst", seconds: 120),
                .init(id: "faster", title: "Sätze im Fluss", cue: "Wiederhole den Satz in einem etwas zügigeren, weiterhin bequemen Tempo.", sample: "Heute sprechen wir klar, ruhig und gemeinsam.", seconds: 120),
                .init(id: "numbers", title: "Zahlen und Vortrag", cue: "Sprich Zahlen und anschliessend den kurzen Vortragsausschnitt deutlich aus.", sample: "Drei, dreizehn, dreissig. Wirtschaftswachstum und Digitalisierung.", seconds: 60),
                .init(id: "presentation", title: "Kurzvortrag", cue: "Folge dem markierten Wort. Wiederhole die Passage in diesem Tempo.", sample: "Willkommen zu unserer Präsentation. Heute zeige ich Ihnen, wie wir unsere Ziele gemeinsam erreichen können.", seconds: 60)
            ])
        default:
            return make(minutes: 5, weakSoundIDs: weakSoundIDs)
        }
    }
}
