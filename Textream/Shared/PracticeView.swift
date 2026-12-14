import SwiftUI

@MainActor
struct PracticeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: PracticeSessionModel
    @State private var selectedWarmupMinutes = 2
    @State private var warmup: PracticeWarmupSession?

    init(
        script: String,
        cpm: Double,
        audio: PracticeAudio? = nil,
        progressStore: PracticeProgressStore? = nil
    ) {
        _session = State(initialValue: PracticeSessionModel(
            script: script,
            cpm: cpm,
            audio: audio,
            progressStore: progressStore
        ))
    }

    init(session: PracticeSessionModel, warmup: PracticeWarmupSession? = nil) {
        _session = State(initialValue: session)
        _warmup = State(initialValue: warmup)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                warmupPicker
                if let warmup {
                    warmupCard(warmup)
                } else {
                    practiceCard
                }
                statisticsCard
            }
            .frame(maxWidth: 760, alignment: .leading)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .accessibilityIdentifier("speakingCoachPracticeView")
        .onChange(of: session.mode) { _, _ in
            warmup = nil
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background || session.audio.isRecording else { return }
            session.stop()
            if let warmup, !warmup.isPaused, !warmup.isComplete, !warmup.isStopped {
                warmup.pauseOrResume()
            }
        }
        .onDisappear {
            session.stop()
            warmup?.stop()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sprechtraining")
                        .font(.largeTitle.bold())
                    Text("Deutsch üben, Schritt für Schritt")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    session.stop()
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Schliessen")
            }
            HStack {
                Picker("Deutsch", selection: Binding(
                    get: { session.audio.localeIdentifier },
                    set: { session.setLocale($0) }
                )) {
                    Text("Schweiz").tag("de-CH")
                    Text("Deutschland").tag("de-DE")
                    Text("Österreich").tag("de-AT")
                }
                .accessibilityIdentifier("practiceGermanRegion")
                .pickerStyle(.menu)
            }

            Picker("Übungsart", selection: Binding(
                get: { session.mode },
                set: { session.selectMode($0) }
            )) {
                ForEach(PracticeMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.symbol).tag(mode)
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("practiceModePicker")
        }
    }

    private var warmupPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Stimme aufwärmen", systemImage: "wind")
                .font(.headline)
            Text("Geführte Übungen bleiben ohne Bewertung und Punkte.")
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach([2, 5, 10], id: \.self) { minutes in
                    Button {
                        selectedWarmupMinutes = minutes
                        warmup = PracticeWarmupSession(plan: .make(
                            minutes: minutes,
                            weakSoundIDs: session.progressStore.progress.weakSoundIDs
                        ))
                        session.stop()
                    } label: {
                        Text("\(minutes) Min")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(minutes == selectedWarmupMinutes ? Color.accentColor : Color.secondary)
                    .accessibilityIdentifier("warmup\(minutes)Minutes")
                }
            }
        }
        .padding(14)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
    }

    private var practiceCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let prompt = session.currentPrompt {
                HStack {
                    Label(prompt.isQuiz && !session.feedbackIsSuccess ? "Quiz" : (PracticeCatalog.group(id: prompt.soundID)?.title ?? prompt.soundID),
                          systemImage: "waveform")
                        .font(.headline)
                    Spacer()
                    Text("Übung \(session.promptIndex + 1) von \(session.prompts.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                ProgressView(value: session.progressFraction)
                    .accessibilityLabel("Fortschritt")

                if [.listenRepeat, .readAloud, .sentences].contains(session.mode) {
                    groupPicker
                }

                if !prompt.isQuiz {
                    Text("Punkte für erkannte Wörter. Einzelne Laute werden nicht bewertet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(prompt.isQuiz && !session.feedbackIsSuccess ? session.mode.instructions : prompt.instruction)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                promptContent(prompt)

                if session.mode == .speedChallenge {
                    speedHint(for: prompt)
                }

                if !session.feedback.isEmpty {
                    Label(session.feedback,
                          systemImage: session.feedbackIsSuccess ? "checkmark.circle.fill" : "arrow.clockwise.circle")
                        .font(.headline)
                        .foregroundStyle(session.feedbackIsSuccess ? .green : .orange)
                        .accessibilityIdentifier("practiceFeedback")
                }
                if let error = session.audio.errorMessage, !error.isEmpty {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.callout)
                }

                actionButtons(prompt)
            } else {
                ContentUnavailableView(
                    "Kein eigener Text",
                    systemImage: "doc.text",
                    description: Text("Wähle einen anderen Modus oder öffne das Training mit einem Skript.")
                )
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var groupPicker: some View {
        Picker("Lautgruppe", selection: Binding<String?>(
            get: { session.selectedGroupID },
            set: { session.selectGroup($0) }
        )) {
            Text("Alle Laute").tag(nil as String?)
            ForEach(PracticeCatalog.groups) { group in
                Text(group.title).tag(Optional(group.id))
            }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("practiceGroupPicker")
    }

    @ViewBuilder
    private func promptContent(_ prompt: PracticePrompt) -> some View {
        if prompt.isQuiz {
            VStack(alignment: .leading, spacing: 12) {
                Text(session.mode == .soundChoice
                     ? "Lies das hervorgehobene Wort und wähle den Laut."
                     : "Höre das Beispiel und wähle das passende Wort.")
                    .font(.title3.weight(.semibold))
                let visibleWord = session.mode == .soundChoice || session.feedbackIsSuccess ? prompt.audioText : "•••"
                Text(highlightedText(visibleWord, focusGraphemes: prompt.focusGraphemes))
                    .font(.title2.bold())
                    .padding(.vertical, 6)
                    .accessibilityIdentifier("practiceHighlightedWord")
                HStack(spacing: 10) {
                    ForEach(prompt.choices, id: \.self) { choice in
                        Button(choice) {
                            session.choose(choice)
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                        .disabled(
                            session.feedbackIsSuccess || session.didCompleteSession
                                || (session.mode == .minimalPairs && !session.heardPrompt)
                        )
                        .accessibilityIdentifier("practiceChoice.\(choice)")
                    }
                }
            }
        } else {
            let visibleText = session.mode.showsTextBeforeRecording || session.heardPrompt || !session.feedback.isEmpty
                ? prompt.text
                : "Höre zuerst das Wort. Danach sprich es nach."
            Text(highlightedText(visibleText, focusGraphemes: prompt.focusGraphemes))
                .font(.title2.bold())
                .lineSpacing(6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
                .accessibilityIdentifier("practicePromptText")
        }
    }

    private func actionButtons(_ prompt: PracticePrompt) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    guard !session.feedbackIsSuccess && !session.didCompleteSession else { return }
                    session.listen()
                } label: {
                    Label("Vorbild hören", systemImage: "speaker.wave.2")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(session.feedbackIsSuccess || session.didCompleteSession)
                .accessibilityIdentifier("practiceListen")

                if !prompt.isQuiz {
                    Button {
                        if session.audio.isRecording {
                            session.audio.finish()
                        } else {
                            session.record()
                        }
                    } label: {
                        Label(session.audio.isRecording ? "Fertig" : "Sprechen",
                              systemImage: session.audio.isRecording ? "checkmark" : "mic")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(session.feedbackIsSuccess || session.didCompleteSession)
                    .accessibilityIdentifier("practiceRecord")
                }

                if session.audio.canReplay {
                    Button {
                        session.replay()
                    } label: {
                        Label("Wiederholen", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("practiceReplay")
                }
            }

            HStack {
                Button("Stoppen") {
                    session.stop()
                    warmup?.stop()
                    dismiss()
                }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("practiceStop")

                Spacer()

                if session.feedbackIsSuccess && !session.didCompleteSession {
                    Button("Weiter") { session.next() }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("practiceNext")
                } else if session.didCompleteSession {
                    Button("Neue Runde") { session.restartSession() }
                        .buttonStyle(.borderedProminent)
                        .accessibilityIdentifier("practiceRestart")
                } else if !session.feedback.isEmpty && !session.feedbackIsSuccess {
                    Button("Erneut versuchen") { session.retry() }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("practiceRetry")
                }
            }
        }
    }

    private func speedHint(for prompt: PracticePrompt) -> some View {
        let targetCPM = session.targetCPM
        let expectedSeconds = targetCPM > 0
            ? Double(prompt.expectedText.count) * 60 / Double(targetCPM)
            : nil
        let measuredCPM = session.audio.lastDuration > 0
            ? Double(prompt.expectedText.count) * 60 / session.audio.lastDuration
            : nil
        return HStack {
            Label("Dein Richtwert", systemImage: "speedometer")
            Spacer()
            if let expectedSeconds {
                Text("ca. \(expectedSeconds, format: .number.precision(.fractionLength(0))) s")
            }
            Text("\(targetCPM) Zeichen/min")
            if let measuredCPM {
                Text("· \(measuredCPM, format: .number.precision(.fractionLength(0))) aktuell")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func warmupCard(_ warmup: PracticeWarmupSession) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Aufwärmen · \(warmup.plan.minutes) Minuten", systemImage: "wind")
                    .font(.headline)
                Spacer()
                Text(timeString(warmup.secondsRemaining))
                    .font(.title3.monospacedDigit().bold())
                    .accessibilityIdentifier("warmupCountdown")
            }
            ProgressView(value: warmup.progressFraction)
            if warmup.isComplete {
                Text("Gut gemacht. Deine Stimme ist bereit.")
                    .font(.title3.weight(.semibold))
                Button("Zur Übung") { self.warmup = nil }
                    .buttonStyle(.borderedProminent)
            } else if warmup.isStopped {
                Text("Aufwärmen beendet.")
                    .foregroundStyle(.secondary)
                Button("Zur Übung") { self.warmup = nil }
                    .buttonStyle(.bordered)
            } else if let step = warmup.currentStep {
                Text("Schritt \(warmup.stepIndex + 1) von \(warmup.plan.steps.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(step.title)
                    .font(.title2.bold())
                Text(step.cue)
                if let sample = step.sample, ["reading", "faster", "presentation"].contains(step.id) {
                    let rate = session.targetCPM + (step.id == "faster" ? (step.seconds - warmup.secondsRemaining) / 30 * 25 : 0)
                    let guide = warmup.guide(text: sample, cpm: min(3000, rate))
                    Text(guide.caption).font(.caption.monospacedDigit())
                    if step.id != "faster" {
                        Button("Passage gelesen") { warmup.finishPassage() }
                            .disabled(warmup.isPaused)
                        if let measured = warmup.passageCPM {
                            Text("Dein letzter Durchgang · \(measured) CPM")
                                .font(.caption.monospacedDigit())
                        }
                    }
                    Text(highlightedText(guide.line, focusGraphemes: [guide.focus]))
                        .font(.title3.weight(.semibold))
                } else if let sample = step.sample {
                    Text(highlightedText(sample, focusGraphemes: []))
                        .font(.title3.weight(.semibold))
                        .padding(.vertical, 4)
                    Button {
                        session.audio.listen(sample)
                    } label: {
                        Label("Beispiel hören", systemImage: "speaker.wave.2")
                    }
                    .buttonStyle(.bordered)
                }
                HStack {
                    Button(warmup.isPaused ? "Fortsetzen" : "Pause") {
                        session.stop()
                        warmup.pauseOrResume()
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("warmupPause")
                    Button("Überspringen") { session.stop(); warmup.skip() }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("warmupSkip")
                    Spacer()
                    Button("Stoppen") {
                        session.stop()
                        warmup.stop()
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("warmupStop")
                }
            }
        }
        .padding(18)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
        .task(id: warmup.stepIndex * 2 + (warmup.isPaused ? 1 : 0)) {
            while !Task.isCancelled && !warmup.isPaused && !warmup.isStopped && !warmup.isComplete {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                warmup.tick()
            }
        }
        .accessibilityIdentifier("speakingCoachWarmup")
    }

    private var statisticsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Dein Fortschritt", systemImage: "chart.bar.xaxis")
                .font(.headline)
            let progress = session.progressStore.progress
            HStack(spacing: 10) {
                statistic("Punkte", value: "\(progress.points)", symbol: "star.fill")
                statistic("Serie", value: "\(progress.currentStreak)", symbol: "flame.fill")
                statistic("Einheiten", value: "\(progress.completedSessions)", symbol: "checkmark.circle")
                statistic("Bestwert", value: "\(Int(progress.personalBestCPM))", symbol: "speedometer")
            }
            if !progress.weakSoundIDs.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Zum Wiederholen")
                        .font(.subheadline.weight(.semibold))
                    ForEach(progress.weakSoundIDs.prefix(3), id: \.self) { soundID in
                        HStack {
                            Text(PracticeCatalog.group(id: soundID)?.title ?? soundID)
                            Spacer()
                            if let accuracy = progress.accuracy(for: soundID) {
                                Text("\(accuracy.formatted(.percent.precision(.fractionLength(0)))) richtig")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .font(.caption)
                    }
                    if !progress.frequentlyMissedWords.isEmpty {
                        Text("Wiederhole auch: " + progress.frequentlyMissedWords.prefix(5).joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(16)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityIdentifier("speakingCoachStatistics")
    }

    private func statistic(_ title: String, value: String, symbol: String) -> some View {
        VStack(spacing: 4) {
            Label(value, systemImage: symbol)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func highlightedText(_ text: String, focusGraphemes: [String]) -> AttributedString {
        let ranges = PracticeGraphemeHighlighter.ranges(in: text, focusGraphemes: focusGraphemes)
        guard !ranges.isEmpty else { return AttributedString(text) }

        var result = AttributedString()
        var cursor = 0
        for range in ranges {
            let lower = String.Index(utf16Offset: range.location, in: text)
            let upper = String.Index(utf16Offset: NSMaxRange(range), in: text)
            if range.location > cursor {
                let prefixRange = String.Index(utf16Offset: cursor, in: text)..<lower
                result.append(AttributedString(text[prefixRange]))
            }
            var highlighted = AttributedString(text[lower..<upper])
            highlighted.backgroundColor = Color.yellow.opacity(0.32)
            highlighted.foregroundColor = Color.primary
            highlighted.inlinePresentationIntent = .stronglyEmphasized
            result.append(highlighted)
            cursor = NSMaxRange(range)
        }
        if cursor < (text as NSString).length {
            let suffix = String.Index(utf16Offset: cursor, in: text)..<text.endIndex
            result.append(AttributedString(text[suffix]))
        }
        return result
    }

    private func timeString(_ seconds: Int) -> String {
        let minutes = max(0, seconds) / 60
        let remainder = max(0, seconds) % 60
        return String(format: "%02d:%02d", minutes, remainder)
    }
}
