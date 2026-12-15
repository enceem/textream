import Foundation

/// A rolling, smoothed estimate derived from forward speech-recognition progress.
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
