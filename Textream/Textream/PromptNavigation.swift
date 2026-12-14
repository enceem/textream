import Foundation
import Observation

enum PromptNavigationCommand {
    case beginning
    case backSentence
    case forwardSentence
    case forwardOneScreen
    case backOneScreen
    case backWord
    case forwardWord
}

extension Notification.Name {
    static let navigatePrompter = Notification.Name("navigatePrompter")
}

enum PromptNavigation {
    /// Uses the complete wrapped layout, including rows outside the viewport.
    static func targetWord(for command: PromptNavigationCommand, currentWord: Int,
                           viewportHeight: CGFloat, wordPositions: [Int: CGFloat], words: [String] = []) -> Int {
        if command == .beginning { return 0 }
        if command == .backWord { return max(0, currentWord - 1) }
        if command == .forwardWord {
            // Stay on the last word instead of finishing the page.
            guard !words.isEmpty else { return currentWord }
            return max(currentWord, min(currentWord + 1, words.count - 1))
        }
        if command == .backSentence || command == .forwardSentence {
            guard !words.isEmpty else { return 0 }
            let current = max(0, min(currentWord, words.count))
            let text = words.joined(separator: " ")
            var offset = 0
            let wordStarts = words.map { word -> Int in
                defer { offset += word.count + 1 }
                return offset
            }
            var sentenceStarts: [Int] = []
            text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .bySentences) { _, range, _, _ in
                guard let firstCharacter = text[range].firstIndex(where: { !$0.isWhitespace }) else { return }
                let sentenceStart = text.distance(from: text.startIndex, to: firstCharacter)
                guard let startWord = wordStarts.firstIndex(where: { $0 >= sentenceStart }) else { return }
                sentenceStarts.append(startWord)
            }
            if command == .forwardSentence {
                return sentenceStarts.first(where: { $0 > current }) ?? min(current, words.count - 1)
            }
            return sentenceStarts.last(where: { $0 < current }) ?? 0
        }
        guard let currentY = wordPositions[currentWord], viewportHeight > 0 else {
            return currentWord
        }
        if command == .forwardOneScreen {
            let targetY = currentY + viewportHeight
            let following = wordPositions.filter { $0.value >= targetY }
            guard let lineY = following.values.min() ?? wordPositions.values.max() else { return currentWord }
            let firstWord = wordPositions.filter { abs($0.value - lineY) < 0.5 }.keys.min() ?? currentWord
            return max(currentWord, firstWord)
        }
        let targetY = currentY - viewportHeight
        let preceding = wordPositions.filter { $0.value <= targetY }
        guard let lineY = preceding.values.max() else { return 0 }
        return preceding.filter { abs($0.value - lineY) < 0.5 }.keys.min() ?? 0
    }

    static func positionsForTracking(layout: [Int: CGFloat], measured: [Int: CGFloat]) -> [Int: CGFloat] {
        measured.merging(layout, uniquingKeysWith: { _, layout in layout })
    }

    static func centeredOffset(wordY: CGFloat, viewportHeight: CGFloat) -> CGFloat {
        viewportHeight * 0.5 - wordY
    }
}

/// All local prompter windows share the same position and pause state.
@Observable final class PrompterPlayback {
    var wordProgress: Double = 0
    var characterProgress: Double = 0
    var isPaused = false
    var isUserScrolling = false
    var positionRevision = 0

    @ObservationIgnored private var lastAdvanceTimestamp: TimeInterval?

    func seek(to progress: Double, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        wordProgress = max(0, progress.isFinite ? progress : 0)
        if progress == 0 { characterProgress = 0 }
        isUserScrolling = false
        lastAdvanceTimestamp = now.isFinite ? now : nil
        positionRevision &+= 1
    }

    func seek(
        characterProgress progress: Double,
        timeline: ReadingTimeline,
        at now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) {
        characterProgress = min(Double(timeline.count), max(0, progress.isFinite ? progress : 0))
        wordProgress = timeline.wordProgress(for: characterProgress)
        isUserScrolling = false
        lastAdvanceTimestamp = now.isFinite ? now : nil
        positionRevision &+= 1
    }

    /// Shared monotonic clock for overlay, external display, and browser ticks.
    /// Every surface can call this safely. Interleaved callbacks divide elapsed
    /// time between them instead of advancing the prompt twice.
    func advance(
        timeline: ReadingTimeline,
        cpm: Double,
        now: TimeInterval,
        running: Bool
    ) {
        guard now.isFinite else { return }
        defer { lastAdvanceTimestamp = now }
        guard let previous = lastAdvanceTimestamp,
              running,
              !isPaused,
              !isUserScrolling,
              cpm.isFinite,
              cpm > 0,
              !timeline.isEmpty else { return }

        let elapsed = max(0, now - previous)
        characterProgress = min(
            Double(timeline.count),
            max(0, characterProgress) + elapsed * cpm / 60
        )
        wordProgress = timeline.wordProgress(for: characterProgress)
    }
}
