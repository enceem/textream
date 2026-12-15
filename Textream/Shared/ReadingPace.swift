import Foundation

/// A fixed reading speed expressed in normalized source characters per minute.
struct ReadingPace: Equatable, Sendable {
    static let minimumCPM = 100
    static let maximumCPM = 3_000
    static let stepCPM = 25
    static let charactersPerWord = 6

    enum Preset: String, CaseIterable, Identifiable, Sendable {
        case verySlow
        case relaxed
        case presentation
        case conversational
        case fast
        case veryFast

        var id: String { rawValue }

        var name: String {
            switch self {
            case .verySlow: "Very slow"
            case .relaxed: "Relaxed"
            case .presentation: "Presentation"
            case .conversational: "Conversational"
            case .fast: "Fast"
            case .veryFast: "Very fast"
            }
        }

        var cpm: Int {
            switch self {
            case .verySlow: 300
            case .relaxed: 500
            case .presentation: 700
            case .conversational: 900
            case .fast: 1_100
            case .veryFast: 1_400
            }
        }
    }

    let charactersPerMinute: Int

    init(charactersPerMinute: Int) {
        let clamped = min(Self.maximumCPM, max(Self.minimumCPM, charactersPerMinute))
        let steps = Double(clamped - Self.minimumCPM) / Double(Self.stepCPM)
        self.charactersPerMinute = Self.minimumCPM + Int(steps.rounded()) * Self.stepCPM
    }

    /// Converts the former words-per-second setting using six characters per word.
    init(legacyWordsPerSecond wordsPerSecond: Double) {
        let safeRate = wordsPerSecond.isFinite ? min(10, max(0, wordsPerSecond)) : 0
        self.init(charactersPerMinute: Int((safeRate * 60 * Double(Self.charactersPerWord)).rounded()))
    }

    var legacyWordsPerSecond: Double {
        Double(charactersPerMinute) / (60 * Double(Self.charactersPerWord))
    }

    func progress(after elapsed: TimeInterval, in timeline: ReadingTimeline) -> Double {
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        return min(Double(timeline.count), elapsed * Double(charactersPerMinute) / 60)
    }

    func duration(for timeline: ReadingTimeline) -> TimeInterval {
        Double(timeline.count) * 60 / Double(charactersPerMinute)
    }

    func remainingDuration(in timeline: ReadingTimeline, from progress: Double) -> TimeInterval {
        let completed = min(Double(timeline.count), max(0, progress.isNaN ? 0 : progress))
        return (Double(timeline.count) - completed) * 60 / Double(charactersPerMinute)
    }
}

/// A rolling, smoothed estimate derived from forward speech-recognition progress.
/// Shared by the Mac and iOS followers so pauses and quantization behave alike.
struct ReadingPaceMeasurement: Sendable {
    private struct Sample: Sendable {
        let progress: Double
        let time: TimeInterval
    }

    private(set) var pace: ReadingPace?
    private var samples: [Sample] = []

    private let window: TimeInterval = 15
    private let minimumElapsed: TimeInterval = 2
    private let minimumProgress = 6.0

    mutating func reset(progress: Double = 0, at time: TimeInterval) {
        samples = time.isFinite && progress.isFinite ? [Sample(progress: progress, time: time)] : []
        pace = nil
    }

    @discardableResult
    mutating func update(progress: Double, at time: TimeInterval) -> ReadingPace? {
        guard progress.isFinite, time.isFinite,
              let last = samples.last,
              progress > last.progress,
              time > last.time else { return pace }

        samples.append(Sample(progress: progress, time: time))
        let cutoff = time - window
        while samples.count > 2, samples[1].time < cutoff {
            samples.removeFirst()
        }

        guard let first = samples.first,
              time - first.time >= minimumElapsed,
              progress - first.progress >= minimumProgress else { return pace }

        let measured = (progress - first.progress) * 60 / (time - first.time)
        guard measured.isFinite else { return pace }
        pace = ReadingPace(charactersPerMinute: Int(min(3_000, max(100, measured)).rounded()))
        return pace
    }
}

/// Maps the original text's grapheme offsets to a timeline that skips bracketed cues.
/// Build once per script and reuse while advancing the prompt.
struct ReadingTimeline: Sendable {
    let count: Int
    var isEmpty: Bool { offsets.isEmpty }

    private let offsets: [Int]
    private let wordRanges: [Range<Int>]
    private let sourceLength: Int

    /// Source offsets always refer to the displayed script. One normalized
    /// space separates readable runs even when a cue is surrounded by spaces.
    init(_ text: String, words: [Range<Int>]? = nil) {
        let characters = Array(text)
        sourceLength = characters.count
        let cues = SpeechTextAlignment.annotationRanges(in: text)
        var cue = 0
        var starts: [Int] = []
        var ranges: [Range<Int>] = []
        var wordStart: Int?
        var space: Int?
        for (offset, character) in characters.enumerated() {
            if character.isWhitespace {
                if let start = wordStart { ranges.append(start..<offset) }
                wordStart = nil
            } else if wordStart == nil {
                wordStart = offset
            }
            if cue < cues.count && offset >= cues[cue].upperBound { cue += 1 }
            if cue < cues.count && cues[cue].contains(offset) {
                if !starts.isEmpty, space == nil {
                    space = offset
                }
                continue
            }
            if character.isWhitespace {
                if !starts.isEmpty && space == nil { space = offset }
            } else {
                if let space { starts.append(space) }
                space = nil
                starts.append(offset)
            }
        }
        if let start = wordStart { ranges.append(start..<characters.count) }
        wordRanges = words ?? ranges
        offsets = starts
        count = starts.count
    }

    func characterOffset(for progress: Double) -> Int {
        guard !isEmpty else { return sourceLength }
        guard !progress.isNaN, progress >= 0 else { return 0 }
        guard progress < Double(count) else { return sourceLength }
        return offsets[Int(progress)]
    }

    func progress(for characterOffset: Int) -> Double {
        var lower = 0
        var upper = offsets.count
        while lower < upper {
            let mid = (lower + upper) / 2
            if offsets[mid] < characterOffset { lower = mid + 1 } else { upper = mid }
        }
        return Double(lower)
    }

    func wordProgress(for progress: Double) -> Double {
        let offset = characterOffset(for: progress)
        var lower = 0
        var upper = wordRanges.count
        while lower < upper {
            let mid = (lower + upper) / 2
            if wordRanges[mid].upperBound <= offset { lower = mid + 1 } else { upper = mid }
        }
        guard lower < wordRanges.count else { return Double(wordRanges.count) }
        let range = wordRanges[lower]
        let fraction = progress.isFinite ? max(0, progress.truncatingRemainder(dividingBy: 1)) : 0
        return Double(lower) + max(0, Double(offset - range.lowerBound) + fraction) / Double(max(1, range.count))
    }
}
