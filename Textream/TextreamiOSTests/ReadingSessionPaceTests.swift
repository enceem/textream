import Foundation
import Testing
@testable import TextreamiOS

@MainActor
struct ReadingSessionPaceTests {
    @Test func attachedCueTimelineMatchesCanonicalCharacterCount() {
        let prompt = PromptScript("Hi[laughs]!")
        let timeline = ReadingTimeline(prompt.text, words: prompt.words.map(\.characterRange))
        #expect(timeline.count == 4)
    }

    @Test func migratesOnceAndTimesCharacters() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(2.5, forKey: "ios.scrollSpeed")
        let settings = AppModel(defaults: defaults)
        #expect(settings.scrollSpeed == 900)
        defaults.set(1, forKey: "ios.scrollSpeed")
        #expect(AppModel(defaults: defaults).scrollSpeed == 900)
        settings.followMode = .classic
        settings.cameraEnabled = false
        settings.script = "A [pause] B 👩🏽‍💻"
        let session = PromptSessionController(configuration: settings.configuration())
        #expect(session.timeline.count == 5)
        #expect(session.remainingLabel == "00:01")
        #expect(session.paceLabel == "900 CPM")
        session.advance(elapsed: 1.0 / 30, voiceActive: false, recognized: 0)
        #expect(session.continuousWordProgress == 0.5)
        session.advance(elapsed: 0.1, voiceActive: false, recognized: 0)
        #expect(session.effectiveCharacterCount == "A [pause] ".count)
        session.advance(elapsed: 30, voiceActive: false, recognized: 0)
        #expect(session.isFinished)
        #expect(session.remainingLabel == "00:00")
        session.jump(to: 0)
        #expect(session.readingPosition == 0)
        session.setScrollSpeed(.nan)
        #expect(session.scrollSpeed == 900)
    }

    @Test func voicePausesAndTrackingExcludesSeeks() throws {
        let name = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppModel(defaults: defaults)
        settings.script = "0123456789 abcdef"
        settings.followMode = .voiceActivated
        settings.scrollSpeed = 600
        let voice = PromptSessionController(configuration: settings.configuration())
        voice.advance(elapsed: 4, voiceActive: false, recognized: 0)
        #expect(voice.readingPosition == 0)
        voice.advance(elapsed: 0.5, voiceActive: true, recognized: 0)
        #expect(voice.readingPosition == 5)
        settings.script = String(repeating: "0", count: 100)
        settings.followMode = .wordTracking
        let tracking = PromptSessionController(configuration: settings.configuration())
        #expect(tracking.remainingLabel == "—:—")
        tracking.advance(elapsed: 1, voiceActive: true, recognized: 0)
        tracking.advance(elapsed: 1, voiceActive: true, recognized: 20)
        #expect(tracking.paceLabel == "600 CPM")
        tracking.advance(elapsed: 5, voiceActive: false, recognized: 20)
        #expect(tracking.paceLabel == "600 CPM")
        tracking.jump(to: 5)
        #expect(tracking.paceLabel == "— CPM")
    }
}
