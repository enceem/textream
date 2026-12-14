import SwiftUI
import XCTest
@testable import Textream

@MainActor
final class MarkerIntegrationTests: XCTestCase {
    private let mark = TextMarker(start: 0, length: 3, color: .pink)

    func testUpdatesStayDisabled() {
        XCTAssertNil(UpdateChecker.repository)
        UpdateChecker.shared.checkForUpdates()
    }

    func testDocumentRoundTripAndPageRemoval() throws {
        struct NoRecentDocuments: RecentDocumentRegistering {
            func register(_ url: URL) {}
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".textream")
        let previous = UserDefaults.standard.object(forKey: "lastDocumentURL")
        defer {
            try? FileManager.default.removeItem(at: url)
            UserDefaults.standard.set(previous, forKey: "lastDocumentURL")
        }
        let service = TextreamService(recentDocumentRegisterer: NoRecentDocuments())
        service.currentFileURL = url
        let pages = ["One", "Two", "Two"]
        service.loadPages(pages)
        service.pageMarkers[2] = [mark]
        XCTAssertTrue(service.hasUnsavedChanges)
        service.saveFile()
        service.loadPages([""])
        service.openFileAtURL(url)
        XCTAssertEqual(service.pages, pages)
        XCTAssertEqual(service.pageMarkers, [2: [mark]])
        XCTAssertFalse(service.hasUnsavedChanges)
        service.removePage(at: 1)
        XCTAssertEqual(service.pageMarkers, [1: [mark]])
        service.pageMarkers[1] = []
        service.saveFile()
        XCTAssertEqual(try JSONDecoder().decode([String].self, from: Data(contentsOf: url)), ["One", "Two"])
        XCTAssertThrowsError(try ScriptDocument.decode(Data(#"{"version":9,"pages":[]}"#.utf8)))
    }

    func testDirectorLocksReadPrefixAndPublishesOnlyUnreadChanges() throws {
        let service = TextreamService()
        service.directorIsReading = true
        let director = service.directorServer
        let text = "One  👋🏽 中日"
        director.setSource(text, markers: [mark])
        XCTAssertEqual(director.boundary(5), 9)
        XCTAssertEqual(director.boundary(8), 11)
        XCTAssertNil(director.editedMarkers(text: "Six", incoming: [], locked: 3))
        XCTAssertEqual(director.editedMarkers(text: text, incoming: [], locked: 3), [mark])
        let recognizer = service.overlayController.speechRecognizer
        recognizer.updateText(text, preservingCharCount: 3)
        let green = TextMarker(start: 5, length: 4, color: .green)
        service.updateTextFromDirector(text, readCharCount: 0, markers: [green])
        XCTAssertEqual(recognizer.recognizedCharCount, 3)
        XCTAssertEqual(service.pageMarkers[0], [mark, green])
        service.updateTextFromDirector(text + " again", readCharCount: 3)
        XCTAssertEqual(service.browserServer.markers[1]?.first?.color, .green)
        XCTAssertEqual(service.externalDisplayController.overlayContent.markers, service.browserServer.markers)
        XCTAssertEqual(service.overlayController.overlayContent.markers, service.browserServer.markers)
        let legacy = try JSONDecoder().decode(DirectorCommand.self, from: Data(#"{"type":"setText","text":"One"}"#.utf8))
        XCTAssertNil(legacy.markers)
        let browser = BrowserServer.generateHTML(wsPort: 0)
        XCTAssertTrue(browser.contains("JSON.stringify([words,s.markers])"))
        let html = DirectorServer.generateHTML(wsPort: 0, authToken: "")
        XCTAssertTrue(html.contains("markers:marks"))
        XCTAssertTrue(html.contains("readUTF16"))
    }

    func testEditorPreservesTextAndCueStyling() throws {
        var text = "One [cue]"
        var marks = [mark]
        let editor = HighlightingTextEditor(
            text: Binding(get: { text }, set: { text = $0 }),
            markers: Binding(get: { marks }, set: { marks = $0 }),
            actions: MarkerActions(), caretPosition: .constant(nil), editorCaretPosition: .constant(0)
        )
        let view = NSTextView()
        view.isRichText = false
        view.string = text
        let coordinator = editor.makeCoordinator()
        coordinator.applyHighlighting(view)
        let storage = try XCTUnwrap(view.textStorage)
        XCTAssertNotNil(storage.attribute(.backgroundColor, at: 1, effectiveRange: nil))
        XCTAssertNotNil(storage.attribute(.backgroundColor, at: 4, effectiveRange: nil))
        XCTAssertTrue(coordinator.textView(view, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementString: "😀"))
        view.string = "😀" + text
        coordinator.textDidChange(Notification(name: NSText.didChangeNotification, object: view))
        XCTAssertEqual(marks.first?.start, 2)
        XCTAssertEqual(text, "😀One [cue]")
        XCTAssertEqual(storage.string, text)
        view.setSelectedRange(NSRange(location: 2, length: 3))
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        XCTAssertEqual(view.selectedRange(), NSRange(location: 2, length: 3))
        XCTAssertTrue(view.writeSelection(to: pasteboard, types: view.writablePasteboardTypes),
                      "Available types: \(view.writablePasteboardTypes)")
        XCTAssertEqual(pasteboard.string(forType: .string), "One")
    }

    func testHighlighterUsesNativeSelection() throws {
        var marks: [TextMarker] = []
        let actions = MarkerActions()
        let editor = HighlightingTextEditor(
            text: .constant("One Two"),
            markers: Binding(get: { marks }, set: { marks = $0 }),
            actions: actions, caretPosition: .constant(nil), editorCaretPosition: .constant(0)
        )
        let host = NSHostingView(rootView: editor.frame(width: 320, height: 120))
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 120)
        host.layoutSubtreeIfNeeded()
        func findEditor(_ view: NSView) -> NSTextView? {
            if let editor = view as? NSTextView { return editor }
            return view.subviews.compactMap(findEditor).first
        }
        let field = try XCTUnwrap(findEditor(host))
        field.setSelectedRange(mark.range)
        actions.apply?(.pink)
        XCTAssertEqual(marks, [mark])
        actions.apply?(.green)
        XCTAssertEqual(marks.first?.color, .green)
        actions.apply?(nil)
        XCTAssertTrue(marks.isEmpty)
        XCTAssertEqual(field.string, "One Two")
    }

    func testMirroredDisplayPreservesMarkerAndReadingPosition() throws {
        let content = OverlayContent()
        content.words = ["One", "Two"]
        content.totalCharCount = 7
        content.markers = [0: [mark]]
        let recognizer = SpeechRecognizer()
        recognizer.updateText("One Two", preservingCharCount: 1)
        for axis in MirrorAxis.allCases {
            let external = ExternalDisplayView(content: content, speechRecognizer: recognizer,
                                               mirrorAxis: axis, handlesAutoNextPage: false)
            let host = NSHostingView(rootView: external.frame(width: 820, height: 420))
            host.frame = NSRect(x: 0, y: 0, width: 820, height: 420)
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(host.fittingSize.width, 820)
            XCTAssertEqual(content.markers[0], [mark])
            XCTAssertEqual(recognizer.recognizedCharCount, 1)
        }
    }

    func testPromptLayoutInBothProgressModes() {
        for tracking in [true, false] {
            let flow = WordFlowLayout(words: ["One", "[cue]", "Two"], markers: [0: [mark]],
                                      completedWords: 1, highlightedCharCount: 3, font: .systemFont(ofSize: 20),
                                      highlightWords: tracking, containerWidth: 500)
            let item = WordItem(id: 0, word: "One", charOffset: 0, isAnnotation: false)
            XCTAssertNotEqual(flow.markedWord(item, read: true), flow.markedWord(item, read: false))
            let host = NSHostingView(rootView: flow.frame(width: 500, height: 150))
            XCTAssertEqual(host.fittingSize.width, 500)
            let prompt = SpeechScrollView(words: ["One"], highlightedCharCount: 0)
            let scroll = NSHostingView(rootView: prompt.frame(width: 500, height: 150))
            scroll.frame = NSRect(x: 0, y: 0, width: 500, height: 150)
            scroll.layoutSubtreeIfNeeded()
            XCTAssertEqual(scroll.fittingSize.height, 150)
        }
    }

    func testMicrophoneTransitionsIgnoreLateSamples() {
        let recognizer = SpeechRecognizer()
        recognizer.didStartListening(at: 0)
        XCTAssertEqual(recognizer.microphoneHealthStatus, .starting)
        recognizer.recordAudioLevel(0, at: 4)
        XCTAssertEqual(recognizer.microphoneHealthStatus, .silent)
        recognizer.lastSpokenText = "one"
        recognizer.recordAudioLevel(0.2, at: 6)
        XCTAssertEqual(recognizer.microphoneHealthStatus, .receivingAudio)
        recognizer.refreshMicrophoneHealth(at: 8)
        XCTAssertEqual(recognizer.microphoneHealthStatus, .unavailable)
        recognizer.failListening("denied", microphoneFailure: .permissionDenied)
        XCTAssertEqual(recognizer.microphoneHealthStatus, .permissionDenied)
        recognizer.stop()
        recognizer.recordAudioLevel(0.5, at: 9)
        recognizer.refreshMicrophoneHealth()
        XCTAssertEqual(recognizer.microphoneHealthStatus, .inactive)
        recognizer.forceStop()
    }
}
