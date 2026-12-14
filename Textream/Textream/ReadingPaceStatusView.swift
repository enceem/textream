import SwiftUI

struct ReadingPaceStatusView: View {
    let cpm: Int?
    let isMeasured: Bool
    let timeline: ReadingTimeline
    let progress: Double
    var fontSize: CGFloat = 11

    var body: some View {
        let label = Self.label(cpm: cpm, timeline: timeline, progress: progress)
        Text(label)
            .font(.system(size: fontSize, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.55))
            .lineLimit(1)
            .help(isMeasured ? "Measured Word Tracking pace" : "Configured reading pace")
            .accessibilityLabel(isMeasured ? "Measured pace. \(label)" : label)
    }

    static func label(cpm: Int?, timeline: ReadingTimeline, progress: Double) -> String {
        guard let cpm, !timeline.isEmpty else { return "Measuring pace…" }
        let pace = ReadingPace(charactersPerMinute: cpm)
        let total = pace.duration(for: timeline)
        let remaining = pace.remainingDuration(in: timeline, from: progress)
        return "\(pace.charactersPerMinute) CPM · \(format(remaining)) left · \(format(total)) total"
    }

    static func format(_ duration: TimeInterval) -> String {
        let safeDuration = duration.isFinite ? max(0, duration) : 0
        let seconds = Int(safeDuration.rounded(.up))
        let hours = seconds / 3_600
        let minutes = (seconds % 3_600) / 60
        let remainder = seconds % 60
        if hours > 0 { return String(format: "%d:%02d:%02d", hours, minutes, remainder) }
        return String(format: "%02d:%02d", minutes, remainder)
    }
}
