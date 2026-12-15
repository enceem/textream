import SwiftUI
import XCTest
#if os(macOS)
@testable import Textream
#else
@testable import TextreamiOS
#endif

#if os(iOS)
nonisolated final class TextMarkerTests: XCTestCase {}
#else
final class TextMarkerTests: XCTestCase {}
#endif

extension TextMarkerTests {
    @MainActor private var mark: TextMarker { TextMarker(start: 4, length: 3, color: .blue) }

    @MainActor
    func testPartialRecolorAndClear() {
        let middle = NSRange(location: 5, length: 1)
        let split = [mark].painting(middle, color: .green)
        XCTAssertEqual(split.map(\.color), [.blue, .green, .blue])
        XCTAssertEqual(split.map(\.start), [4, 5, 6])
        XCTAssertEqual(split.painting(middle, color: nil).map(\.length), [1, 1])
        XCTAssertEqual([mark].painting(NSRange(location: 0, length: 0), color: .pink), [mark])
        XCTAssertEqual(Set(MarkerColor.allCases.map(\.color)).count, 6)
    }

    @MainActor
    func testRepeatedWordsAndEdits() {
        let source = "one one one"
        let first = NSRange(location: 0, length: 4)
        let second = NSRange(location: 4, length: 4)
        XCTAssertEqual([mark].editing(from: source, to: "one one", replacing: first).first?.start, 0)
        XCTAssertTrue([mark].editing(from: source, to: "one one", replacing: second).isEmpty)
        XCTAssertEqual([mark].editing(from: source, to: "one o!ne one").first?.length, 4)
        XCTAssertEqual([mark].editing(from: source, to: "one one two"), [mark])
        XCTAssertEqual([mark].editing(from: source, to: "🤓 " + source).first?.start, 7)
        XCTAssertEqual([mark].editing(from: source, to: source), [mark])
        XCTAssertTrue([mark].editing(from: source, to: "").isEmpty)
    }

    @MainActor
    func testProjectionThroughWhitespaceCJKAndGraphemes() {
        let source = "  👩🏽‍💻  e\u{301} \n 中文"
        let words = ["👩🏽‍💻", "e\u{301}", "中", "文"]
        let start = (source as NSString).range(of: words[1]).location
        let all = [TextMarker(start: start, length: source.utf16.count - start, color: .orange)]
        let parts = all.byWord(in: source, words: words)
        XCTAssertNil(parts[0])
        XCTAssertEqual(parts[1]?.first?.length, 2)
        XCTAssertEqual(parts[2]?.first?.start, 0)
        let text = words.joined(separator: " ")
        XCTAssertEqual(all.normalized(in: source, words: words).map {
            (text as NSString).substring(with: $0.range)
        }, Array(words.dropFirst()))
        let invalid = [TextMarker(start: 3, length: 1, color: .yellow),
                       TextMarker(start: Int.max, length: Int.max, color: .pink)]
        XCTAssertEqual((invalid + all + all).validated(in: source), all)
    }

    @MainActor
    func testUndoDeletionRecoversAllColorsAndRedoRemovesThem() {
        let original = [mark, TextMarker(start: 8, length: 3, color: .yellow)]
        let source = "one two end"
        var history = MarkerEditHistory()
        let deleted = history.update(original, from: source, to: "one", replacing: nil, undoing: false, redoing: false)
        XCTAssertTrue(deleted.isEmpty)
        let restored = history.update(deleted, from: "one", to: source, replacing: nil, undoing: true, redoing: false)
        XCTAssertEqual(restored, original)
        XCTAssertEqual(history.update(restored, from: source, to: "one", replacing: nil, undoing: false, redoing: true), [])
    }

    @MainActor
    func testUndoRedoMarkerWithoutEditingText() {
        let actions = MarkerActions()
        let undo = UndoManager()
        undo.groupsByEvent = false
        var value: [TextMarker] = []
        let binding = Binding(get: { value }, set: { value = $0 })
        undo.beginUndoGrouping()
        actions.paint(mark.range, color: mark.color, marks: binding, undo: undo)
        undo.endUndoGrouping()
        XCTAssertEqual(value, [mark])
        undo.undo()
        XCTAssertTrue(value.isEmpty)
        undo.redo()
        XCTAssertEqual(value, [mark])
        actions.paint(mark.range, color: mark.color, marks: binding, undo: undo)
    }
}
