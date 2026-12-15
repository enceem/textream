import Foundation

struct RemotePace {
    let offset: Int
    let cpm: Int?
    let remainingSeconds: Int?

    init(recognizer: SpeechRecognizer?, timeline: ReadingTimeline, mode: ListeningMode,
         pace: ReadingPace, now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        let progress: Double
        if mode == .wordTracking {
            offset = recognizer?.recognizedCharCount ?? 0
            progress = timeline.progress(for: offset)
            cpm = recognizer?.measuredReadingCPM
        } else {
            let running = mode == .classic || (recognizer?.isListening == true && recognizer?.isSpeaking == true)
            let playback = recognizer?.playback
            playback?.advance(timeline: timeline, cpm: Double(pace.charactersPerMinute), now: now, running: running)
            progress = playback?.characterProgress ?? 0
            offset = timeline.characterOffset(for: progress)
            cpm = pace.charactersPerMinute
        }
        remainingSeconds = cpm.map {
            Int(ceil(ReadingPace(charactersPerMinute: $0).remainingDuration(in: timeline, from: progress)))
        }
    }
}
