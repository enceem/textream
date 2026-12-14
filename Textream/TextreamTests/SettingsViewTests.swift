import AppKit
import SwiftUI
import XCTest
@testable import Textream

@MainActor
final class SettingsViewTests: XCTestCase {
    func testGuidanceAndExternalSettingsTabsFitHostedViews() {
        let defaults = UserDefaults.standard
        let keys = ["overlayMode", "listeningMode", "externalDisplayMode", "mirrorAxis"]
        let savedValues = keys.map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in savedValues {
                if let value {
                    defaults.set(value, forKey: key)
                } else {
                    defaults.removeObject(forKey: key)
                }
            }
        }

        let settings = NotchSettings()
        settings.overlayMode = .fullscreen
        settings.listeningMode = .wordTracking
        let wordTrackingGuidance = host(SettingsView(
            settings: settings,
            initialTab: .guidance,
            inputDevicesProvider: { [] }
        ))

        settings.listeningMode = .classic
        let classicGuidance = host(SettingsView(
            settings: settings,
            initialTab: .guidance,
            inputDevicesProvider: { [] }
        ))

        settings.externalDisplayMode = .mirror
        let mirroredExternalDisplay = host(SettingsView(
            settings: settings,
            initialTab: .external,
            inputDevicesProvider: { [] }
        ))

        settings.externalDisplayMode = .off
        let disabledExternalDisplay = host(SettingsView(
            settings: settings,
            initialTab: .external,
            inputDevicesProvider: { [] }
        ))

        for hostedView in [
            wordTrackingGuidance,
            classicGuidance,
            mirroredExternalDisplay,
            disabledExternalDisplay
        ] {
            let size = hostedView.fittingSize
            XCTAssertGreaterThan(size.width, 0)
            XCTAssertGreaterThan(size.height, 0)
        }
    }

    func testSettingsSheetContentUsesMinimumPresentationSize() {
        let hostedView = NSHostingView(rootView: settingsSheetContent(settings: NotchSettings()))
        let size = hostedView.fittingSize

        XCTAssertGreaterThanOrEqual(size.width, 700)
        XCTAssertGreaterThanOrEqual(size.height, 500)
    }

    private func host(_ view: SettingsView) -> NSHostingView<SettingsView> {
        let hostedView = NSHostingView(rootView: view)
        hostedView.frame = NSRect(x: 0, y: 0, width: 700, height: 500)
        hostedView.layoutSubtreeIfNeeded()
        return hostedView
    }
}
