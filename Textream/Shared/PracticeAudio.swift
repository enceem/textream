@preconcurrency import AVFoundation
@preconcurrency import Speech
import Observation

@MainActor
protocol PracticeAudioRecorder: AnyObject {
    var currentTime: TimeInterval { get }
    func record() -> Bool
    func stop()
}

@MainActor
protocol PracticeAudioPlayback: AnyObject {
    func play() -> Bool
    func stop()
}

@MainActor
protocol PracticeAudioRecognition: AnyObject {
    func cancel()
}

@MainActor
protocol PracticeAudioTimer: AnyObject {
    func cancel()
}

struct PracticeAudioTranscription: Sendable {
    var text: String?
    var confidences: [Float]
    var failed: Bool
}

@MainActor
protocol PracticeAudioHardware: AnyObject {
    func requestSpeechAuthorization() async -> Bool
    func supportsOnDeviceRecognition(localeIdentifier: String) -> Bool
    func requestMicrophoneAccess() async -> Bool
    func prepareRecordingSession() throws
    func makeRecorder(at url: URL) throws -> any PracticeAudioRecorder
    func startRecognition(
        at url: URL,
        localeIdentifier: String,
        completion: @escaping @Sendable (PracticeAudioTranscription) -> Void
    ) -> (any PracticeAudioRecognition)?
    func makePlayback(at url: URL) throws -> any PracticeAudioPlayback
    func schedule(
        after seconds: TimeInterval,
        action: @escaping @MainActor () -> Void
    ) -> any PracticeAudioTimer
    func releaseRecordingSession()
}

@MainActor
private final class SystemPracticeAudioRecorder: PracticeAudioRecorder {
    private let recorder: AVAudioRecorder

    init(_ recorder: AVAudioRecorder) {
        self.recorder = recorder
    }

    var currentTime: TimeInterval { recorder.currentTime }
    func record() -> Bool { recorder.record() }
    func stop() { recorder.stop() }
}

@MainActor
private final class SystemPracticeAudioPlayback: PracticeAudioPlayback {
    private let player: AVAudioPlayer

    init(_ player: AVAudioPlayer) {
        self.player = player
    }

    func play() -> Bool { player.play() }
    func stop() { player.stop() }
}

@MainActor
private final class SystemPracticeAudioRecognition: PracticeAudioRecognition {
    private let task: SFSpeechRecognitionTask

    init(_ task: SFSpeechRecognitionTask) {
        self.task = task
    }

    func cancel() { task.cancel() }
}

@MainActor
private final class SystemPracticeAudioTimer: PracticeAudioTimer {
    private var task: Task<Void, Never>?

    init(after seconds: TimeInterval, action: @escaping @MainActor () -> Void) {
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            action()
            self?.task = nil
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
    }
}

@MainActor
private final class SystemPracticeAudioHardware: PracticeAudioHardware {
    private var recognizer: SFSpeechRecognizer?

    func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    func supportsOnDeviceRecognition(localeIdentifier: String) -> Bool {
        let candidate = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier))
        recognizer = candidate
        return candidate?.supportsOnDeviceRecognition == true && candidate?.isAvailable == true
    }

    func requestMicrophoneAccess() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    func prepareRecordingSession() throws {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        try session.setActive(true)
        #endif
    }

    func makeRecorder(at url: URL) throws -> any PracticeAudioRecorder {
        let recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16
        ])
        return SystemPracticeAudioRecorder(recorder)
    }

    func startRecognition(
        at url: URL,
        localeIdentifier: String,
        completion: @escaping @Sendable (PracticeAudioTranscription) -> Void
    ) -> (any PracticeAudioRecognition)? {
        guard let recognizer,
              recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition else {
            return nil
        }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        let task = recognizer.recognitionTask(with: request) { result, error in
            guard result?.isFinal == true || error != nil else { return }
            let transcription = result?.bestTranscription
            let value = PracticeAudioTranscription(
                text: transcription?.formattedString,
                confidences: transcription?.segments.map(\.confidence) ?? [],
                failed: error != nil
            )
            Task { @MainActor in completion(value) }
        }
        return SystemPracticeAudioRecognition(task)
    }

    func makePlayback(at url: URL) throws -> any PracticeAudioPlayback {
        SystemPracticeAudioPlayback(try AVAudioPlayer(contentsOf: url))
    }

    func schedule(
        after seconds: TimeInterval,
        action: @escaping @MainActor () -> Void
    ) -> any PracticeAudioTimer {
        SystemPracticeAudioTimer(after: seconds, action: action)
    }

    func releaseRecordingSession() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}

/// Only the latest attempt is available for replay. Never send recordings to a remote recognizer.
@MainActor
@Observable
class PracticeAudio: NSObject {
    var localeIdentifier = "de-CH"
    var isRecording = false
    var errorMessage: String?
    var canReplay = false
    private(set) var lastDuration: Double = 0

    private let hardware: any PracticeAudioHardware
    private var generation = 0
    private var recorder: (any PracticeAudioRecorder)?
    private var playback: (any PracticeAudioPlayback)?
    private var speech: AVSpeechSynthesizer?
    private var recognition: (any PracticeAudioRecognition)?
    private var completion: ((String?) -> Void)?
    private var timeout: (any PracticeAudioTimer)?
    private var recording: URL?
    private var requesting = false

    init(hardware: (any PracticeAudioHardware)? = nil) {
        self.hardware = hardware ?? SystemPracticeAudioHardware()
        super.init()
    }

    func listen(_ text: String) {
        guard !isRecording, !requesting, completion == nil else { return }
        silence()
        let voice = AVSpeechSynthesisVoice(language: localeIdentifier) ?? AVSpeechSynthesisVoice(language: "de-DE")
        guard let voice else {
            errorMessage = "Install a German system voice to listen to examples."
            return
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85
        let synth = AVSpeechSynthesizer()
        speech = synth
        synth.speak(utterance)
    }

    func record(onResult: @escaping (String?) -> Void) {
        guard !requesting, !isRecording, completion == nil else { return }
        stop()
        lastDuration = 0
        requesting = true
        errorMessage = nil
        completion = onResult
        let token = generation
        Task { @MainActor [weak self] in
            guard let self else { return }
            let permission = await hardware.requestSpeechAuthorization()
            guard token == generation else { return }
            guard permission else {
                complete(nil, message: "Allow Speech Recognition in Settings, or use a listening quiz.")
                return
            }
            guard hardware.supportsOnDeviceRecognition(localeIdentifier: localeIdentifier) else {
                complete(nil, message: "On-device speech is unavailable for this German voice. Try a listening quiz.")
                return
            }
            let allowed = await hardware.requestMicrophoneAccess()
            guard token == generation else { return }
            guard allowed else {
                complete(nil, message: "Allow microphone access in Settings to practice aloud.")
                return
            }
            beginRecording(token: token)
        }
    }

    private func beginRecording(token: Int) {
        requesting = false
        do {
            try hardware.prepareRecordingSession()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("practice-\(UUID()).caf")
            recording = url
            let capture = try hardware.makeRecorder(at: url)
            recorder = capture
            guard capture.record() else { throw CocoaError(.fileWriteUnknown) }
            isRecording = true
            timeout = hardware.schedule(after: 30) { [weak self] in
                guard let self, self.generation == token else { return }
                self.finish()
            }
        } catch {
            releaseMicrophone()
            if let recording { try? FileManager.default.removeItem(at: recording) }
            recording = nil
            complete(nil, message: "Recording failed. Check your microphone and try again.")
        }
    }

    func finish() {
        guard isRecording, let url = recording else { return }
        timeout?.cancel()
        timeout = nil
        releaseMicrophone()
        canReplay = true
        let token = generation
        recognition = hardware.startRecognition(at: url, localeIdentifier: localeIdentifier) { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self, token == self.generation, completion != nil else { return }
                let text = result.text ?? ""
                let accepted = !result.failed && Self.isClear(text, confidences: result.confidences)
                complete(accepted ? text : nil, message: accepted ? nil : "Unclear recording. Please try again.")
            }
        }
        guard recognition != nil else {
            complete(nil, message: "On-device speech is unavailable for this German voice. Try a listening quiz.")
            return
        }
        timeout = hardware.schedule(after: 15) { [weak self] in
            guard let self, self.generation == token else { return }
            self.complete(nil, message: "Recognition timed out. Please try again.")
        }
    }

    static func isClear(_ text: String, confidences: [Float]) -> Bool {
        text.contains { $0.isLetter || $0.isNumber } && !confidences.isEmpty
            && confidences.allSatisfy { $0.isFinite && $0 >= 0.5 }
    }

    func replay() {
        guard canReplay, let recording, !isRecording else { return }
        silence()
        do {
            let player = try hardware.makePlayback(at: recording)
            playback = player
            guard player.play() else { throw CocoaError(.fileReadUnknown) }
        } catch {
            errorMessage = "Playback unavailable."
        }
    }

    private func silence() {
        speech?.stopSpeaking(at: .immediate)
        playback?.stop()
        playback = nil
        speech = nil
    }

    private func releaseMicrophone() {
        if let duration = recorder?.currentTime {
            lastDuration = duration.isFinite ? max(0, duration) : 0
        }
        recorder?.stop()
        recorder = nil
        isRecording = false
        hardware.releaseRecordingSession()
    }

    private func complete(_ text: String?, message: String?) {
        timeout?.cancel()
        timeout = nil
        requesting = false
        errorMessage = message
        recognition?.cancel()
        recognition = nil
        let callback = completion
        completion = nil
        callback?(text)
    }

    func stop() {
        generation &+= 1
        silence()
        if isRecording { releaseMicrophone() }
        completion = nil
        complete(nil, message: nil)
        if let recording { try? FileManager.default.removeItem(at: recording) }
        recording = nil
        canReplay = false
    }
}
