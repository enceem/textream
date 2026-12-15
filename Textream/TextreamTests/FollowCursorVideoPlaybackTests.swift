import AVFoundation
import AppKit
import XCTest
@testable import Textream

@MainActor
final class FollowCursorVideoPlaybackTests: XCTestCase {
    func testFollowCursorPanelUsesBothScreenSharingModes() {
        let panel = makePanel()

        configureFollowCursorPanel(panel, hideFromScreenShare: false)
        XCTAssertEqual(panel.sharingType, .readOnly)

        configureFollowCursorPanel(panel, hideFromScreenShare: true)
        XCTAssertEqual(panel.sharingType, .none)
    }

    func testPanelFrameChangesOnlyWhenItsOriginChanges() {
        let initialFrame = NSRect(x: 10, y: 20, width: 100, height: 40)
        let panel = makePanel(frame: initialFrame)

        XCTAssertFalse(
            setPanelFrameIfNeeded(panel, to: NSRect(x: 10, y: 20, width: 200, height: 80))
        )
        XCTAssertEqual(panel.frame, initialFrame)

        let movedFrame = NSRect(x: 30, y: 40, width: 200, height: 80)
        XCTAssertTrue(setPanelFrameIfNeeded(panel, to: movedFrame))
        XCTAssertEqual(panel.frame, movedFrame)
    }

    func testVideoPlaybackAdvancesBeneathFollowCursorPanel() throws {
        let videoURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("docs")
            .appendingPathComponent("video.mp4")
        let player = AVPlayer(url: videoURL)
        player.isMuted = true
        let screenFrame = try XCTUnwrap(NSScreen.main).frame
        let videoView = NSView(frame: NSRect(origin: .zero, size: screenFrame.size))
        videoView.wantsLayer = true
        let videoLayer = AVPlayerLayer(player: player)
        videoLayer.videoGravity = .resizeAspect
        videoLayer.frame = videoView.bounds
        try XCTUnwrap(videoView.layer).addSublayer(videoLayer)
        let videoWindow = NSWindow(
            contentRect: screenFrame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        videoWindow.level = .normal
        videoWindow.contentView = videoView
        videoWindow.orderFrontRegardless()

        let panelFrame = NSRect(
            x: screenFrame.midX - 200,
            y: screenFrame.midY - 80,
            width: 400,
            height: 160
        )
        let panel = PrompterPanel(
            contentRect: panelFrame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        configureFollowCursorPanel(panel, hideFromScreenShare: false)
        panel.contentView = NSView(frame: NSRect(origin: .zero, size: panelFrame.size))
        panel.orderFrontRegardless()

        let targetFrame = panel.frame
        var frameUpdateCount = 0
        let cursorUpdateTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { _ in
            if setPanelFrameIfNeeded(panel, to: targetFrame) {
                frameUpdateCount += 1
            }
        }
        defer {
            cursorUpdateTimer.invalidate()
            player.pause()
            videoLayer.player = nil
            player.replaceCurrentItem(with: nil)
            panel.orderOut(nil)
            videoWindow.orderOut(nil)
        }

        player.play()
        XCTAssertEqual(panel.level, .floating)
        XCTAssertTrue(panel.ignoresMouseEvents)
        XCTAssertTrue(panel.frame.intersects(videoWindow.frame))

        let playbackAdvanced = expectation(description: "video playback advances beneath the overlay")
        let timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
            queue: .main
        ) { time in
            if time.seconds >= 0.6 {
                playbackAdvanced.fulfill()
            }
        }
        defer { player.removeTimeObserver(timeObserver) }

        wait(for: [playbackAdvanced], timeout: 5)
        XCTAssertGreaterThanOrEqual(player.currentTime().seconds, 0.6)
        XCTAssertEqual(frameUpdateCount, 0)
    }

    private func makePanel(frame: NSRect = NSRect(x: 0, y: 0, width: 100, height: 40)) -> NSPanel {
        NSPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
    }
}