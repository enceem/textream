import SwiftUI

enum MarkerColor: String, Codable, CaseIterable {
    case yellow, green, blue, pink, orange, purple

    var color: Color {
        switch self {
        case .yellow: .yellow
        case .green: .green
        case .blue: .blue
        case .pink: .pink
        case .orange: .orange
        case .purple: .purple
        }
    }
}

/// UTF-16 offsets in the unmodified source, matching TextKit and DOM selections.
struct TextMarker: Codable, Equatable {
    let start: Int
    let length: Int
    let color: MarkerColor

    var range: NSRange { NSRange(location: start, length: length) }

    func clipped(to bounds: NSRange, offset: Int = 0) -> TextMarker? {
        let part = NSIntersectionRange(range, bounds)
        guard part.length > 0 else { return nil }
        return TextMarker(start: part.location + offset, length: part.length, color: color)
    }
}

extension Array where Element == TextMarker {
    func validated(in text: String) -> Self {
        guard !isEmpty else { return [] }
        let storage = text as NSString
        let count = storage.length
        var end = 0
        return filter { mark in
            guard mark.start >= end, mark.length > 0, mark.length <= count - mark.start,
                  storage.rangeOfComposedCharacterSequences(for: mark.range) == mark.range else { return false }
            end = NSMaxRange(mark.range)
            return true
        }
    }

    func painting(_ range: NSRange, color: MarkerColor?) -> Self {
        guard range.length > 0, range.location != NSNotFound else { return self }
        let end = NSMaxRange(range)
        var result = compactMap { $0.clipped(to: NSRange(location: 0, length: range.location)) }
        if let color {
            result.append(TextMarker(start: range.location, length: range.length, color: color))
        }
        result += compactMap { $0.clipped(to: NSRange(location: end, length: Int.max - end)) }
        return result
    }

    /// Use the editor's actual replacement range to disambiguate repeated words.
    func editing(from old: String, to new: String, replacing hint: NSRange? = nil) -> Self {
        guard !isEmpty, !old.utf8.elementsEqual(new.utf8) else { return self }
        let delta = new.utf16.count - old.utf16.count
        let changed: NSRange
        if let hint, Range(hint, in: old) != nil, hint.length + delta >= 0,
           let replacement = Range(NSRange(location: hint.location, length: hint.length + delta), in: new),
           (old as NSString).replacingCharacters(in: hint, with: String(new[replacement])) == new {
            changed = hint
        } else {
            let prefix = zip(old, new).prefix { $0.utf8.elementsEqual($1.utf8) }.count
            let left = old.dropFirst(prefix)
            let right = new.dropFirst(prefix)
            let suffix = zip(left.reversed(), right.reversed()).prefix { $0.utf8.elementsEqual($1.utf8) }
                .reduce(0) { $0 + $1.0.utf16.count }
            changed = NSRange(location: old.utf16.count - left.utf16.count, length: left.utf16.count - suffix)
        }
        let end = NSMaxRange(changed)
        var result: Self = []
        for mark in self {
            let upper = NSMaxRange(mark.range)
            if upper <= changed.location {
                result.append(mark)
            } else if mark.start >= end {
                result.append(TextMarker(start: mark.start + delta, length: mark.length, color: mark.color))
            } else if mark.start < changed.location || upper > end {
                let start = Swift.min(mark.start, changed.location)
                let stop = Swift.max(upper, end) + delta
                result.append(TextMarker(start: start, length: stop - start, color: mark.color))
            }
        }
        return result.validated(in: new)
    }

    /// Map source selections through whitespace normalization and CJK token splitting.
    func byWord(in source: String, words: [String]) -> [Int: Self] {
        guard !isEmpty else { return [:] }
        var result: [Int: Self] = [:]
        var cursor = source.startIndex
        var index = 0
        for (id, word) in words.enumerated() {
            guard let match = source.range(of: word, options: .literal, range: cursor..<source.endIndex) else { break }
            let bounds = NSRange(match, in: source)
            cursor = match.upperBound
            while index < count && NSMaxRange(self[index].range) <= bounds.location { index += 1 }
            for mark in self[index...] {
                if mark.start >= NSMaxRange(bounds) { break }
                if let part = mark.clipped(to: bounds, offset: -bounds.location) {
                    result[id, default: []].append(part)
                }
            }
        }
        return result
    }

    func normalized(in source: String, words: [String]) -> Self {
        guard !isEmpty else { return [] }
        let parts = byWord(in: source, words: words)
        var offset = 0
        var result: Self = []
        for (id, word) in words.enumerated() {
            for part in parts[id] ?? [] {
                result.append(TextMarker(start: offset + part.start, length: part.length, color: part.color))
            }
            offset += word.utf16.count + 1
        }
        return result
    }
}

/// TextKit undoes text separately from custom attributes. Remember the ranges
/// on either side of an edit so undoing a deletion restores its exact colors.
struct MarkerEditHistory {
    private typealias Snapshot = (text: String, markers: [TextMarker])
    private var past: [Snapshot] = []
    private var future: [Snapshot] = []

    mutating func update(_ markers: [TextMarker], from old: String, to new: String,
                         replacing range: NSRange?, undoing: Bool, redoing: Bool) -> [TextMarker] {
        if undoing, let index = past.lastIndex(where: { $0.text.utf8.elementsEqual(new.utf8) }) {
            future.append((old, markers))
            defer { past.removeSubrange(index...) }
            return past[index].markers
        }
        if redoing, let index = future.lastIndex(where: { $0.text.utf8.elementsEqual(new.utf8) }) {
            past.append((old, markers))
            defer { future.removeSubrange(index...) }
            return future[index].markers
        }
        if !undoing && !redoing {
            future.removeAll()
            if !markers.isEmpty {
                past.append((old, markers))
                if past.count > 100 { past.removeFirst() }
            }
        }
        return markers.editing(from: old, to: new, replacing: range)
    }
}

@MainActor
final class MarkerActions {
    var apply: ((MarkerColor?) -> Void)?

    func paint(_ range: NSRange, color: MarkerColor?, marks: Binding<[TextMarker]>, undo: UndoManager?) {
        let previous = marks.wrappedValue
        let next = previous.painting(range, color: color)
        guard previous != next else { return }
        replace(next, marks: marks, undo: undo)
    }

    private func replace(_ next: [TextMarker], marks: Binding<[TextMarker]>, undo: UndoManager?) {
        let previous = marks.wrappedValue
        undo?.registerUndo(withTarget: self) { [weak undo] actions in
            actions.replace(previous, marks: marks, undo: undo)
        }
        marks.wrappedValue = next
    }
}

struct MarkerMenu: View {
    let actions: MarkerActions
    @AppStorage("lastMarkerColor") private var lastColor = MarkerColor.yellow

    var body: some View {
        Menu {
            ForEach(MarkerColor.allCases, id: \.self) { color in
                Button {
                    lastColor = color
                    actions.apply?(color)
                } label: {
                    Label(color.rawValue.capitalized, systemImage: "circle.fill")
                        .foregroundStyle(color.color)
                }
            }
            Divider()
            Button("Remove Highlight", systemImage: "eraser") { actions.apply?(nil) }
        } label: {
            Label("Highlight", systemImage: "highlighter").labelStyle(.iconOnly)
        }
        .help("Highlight selected text")
        #if os(macOS)
        .background {
            Button("Highlight Selection") { actions.apply?(lastColor) }
                .keyboardShortcut("h", modifiers: [.command, .shift])
                .opacity(0)
        }
        #endif
    }
}
