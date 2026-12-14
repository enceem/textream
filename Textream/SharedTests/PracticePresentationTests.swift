import SwiftUI
import XCTest
#if os(macOS)
import AppKit
@testable import Textream
final class PracticePresentationTests: XCTestCase {}
#else
import UIKit
@testable import TextreamiOS
nonisolated final class PracticePresentationTests: XCTestCase {}
#endif

extension PracticePresentationTests {
    @MainActor
    func testPracticeScreensAndGuidedIntervals() throws {
        let suite = "PracticeScreens.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = PracticeProgressStore(defaults: defaults)
        let session = PracticeSessionModel(script: "[Geheim] Tschüss! Küche Küche Zahl", cpm: 700, progressStore: store)
        store.recordMistake(soundID: "tsch", word: "Tschüss")
        for mode in PracticeMode.allCases {
            session.selectMode(mode)
            XCTAssertFalse(mode.title.isEmpty || mode.symbol.isEmpty || mode.instructions.isEmpty)
            let prompt = try XCTUnwrap(session.currentPrompt)
            if mode == .personalScript { XCTAssertEqual(session.prompts.map(\.text), ["Tschüss", "Küche"]) }
            if mode == .speedChallenge {
                session.handleRecognition(prompt.expectedText)
                session.next()
                XCTAssertEqual(session.targetCPM, 725)
            }
            render(PracticeView(session: session))
            if !prompt.isQuiz {
                session.handleRecognition(nil)
                render(PracticeView(session: session))
            }
        }
        session.selectMode(.personalScript)
        session.selectGroup("absent")
        render(PracticeView(session: session))
        let warmup = PracticeWarmupSession(plan: .make(minutes: 10, weakSoundIDs: ["tsch"]))
        for index in warmup.plan.steps.indices {
            let step = try XCTUnwrap(warmup.currentStep)
            warmup.tick()
            XCTAssertGreaterThan(warmup.progressFraction, 0)
            let preview = PracticeWarmupSession(plan: warmup.plan)
            for _ in 0..<index { preview.skip() }
            if step.id == "presentation" {
                let sample = try XCTUnwrap(step.sample)
                preview.finishPassage()
                XCTAssertNil(preview.passageCPM)
                for _ in 0..<10 { preview.tick() }
                preview.pauseOrResume()
                preview.tick()
                preview.finishPassage()
                XCTAssertNil(preview.passageCPM)
                preview.pauseOrResume()
                preview.finishPassage()
                XCTAssertEqual(preview.passageCPM, sample.count * 6)
                for _ in 0..<5 { preview.tick() }
                preview.finishPassage()
                XCTAssertEqual(preview.passageCPM, sample.count * 12)
            }
            render(PracticeView(session: session, warmup: preview))
            if step.id == "faster" {
                for _ in 0..<30 { warmup.tick() }
                XCTAssertFalse(warmup.guide(text: "Heute üben wir.", cpm: 725).focus.isEmpty)
            }
            for _ in 1..<step.seconds where warmup.currentStep?.id == step.id { warmup.tick() }
        }
        XCTAssertEqual(warmup.progressFraction, 1)
        render(PracticeView(session: session, warmup: warmup))
        XCTAssertEqual(store.progress.completedSessions, 0)
    }

    @MainActor
    private func render(_ view: PracticeView) {
        #if os(macOS)
        let host = NSHostingView(rootView: view.frame(width: 720, height: 800))
        host.frame = NSRect(x: 0, y: 0, width: 720, height: 800)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.fittingSize.width, 720)
        #else
        let host = UIHostingController(rootView: view)
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            XCTFail("No active simulator scene")
            return
        }
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        host.view.layoutIfNeeded()
        XCTAssertGreaterThan(host.view.bounds.width, 0)
        XCTAssertFalse(host.view.subviews.isEmpty)
        #endif
    }
}
