import AppKit
import CoreText
import XCTest
@testable import Textream

final class FontFamilyPresetTests: XCTestCase {
    func testSystemFontPresetsUseTheirConfiguredDesigns() {
        let size: CGFloat = 18
        let weight = NSFont.Weight.semibold
        let systemFont = NSFont.systemFont(ofSize: size, weight: weight)
        let systemDescriptor = systemFont.fontDescriptor

        XCTAssertEqual(FontFamilyPreset.sans.font(size: size, weight: weight).fontName, systemFont.fontName)

        let serif = systemDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: size) } ?? systemFont
        XCTAssertEqual(FontFamilyPreset.serif.font(size: size, weight: weight).fontName, serif.fontName)

        let monospaced = systemDescriptor.withDesign(.monospaced).flatMap { NSFont(descriptor: $0, size: size) }
            ?? NSFont.monospacedSystemFont(ofSize: size, weight: weight)
        XCTAssertEqual(FontFamilyPreset.mono.font(size: size, weight: weight).fontName, monospaced.fontName)
    }

    func testBundledDyslexiaFontUsesItsPostScriptName() throws {
        let appBundle = Bundle(for: AppDelegate.self)
        let fontURL = try XCTUnwrap(
            appBundle.url(forResource: "OpenDyslexic3-Regular", withExtension: "ttf")
        )
        let descriptors = try XCTUnwrap(
            CTFontManagerCreateFontDescriptorsFromURL(fontURL as CFURL) as? [CTFontDescriptor]
        )
        let descriptor = try XCTUnwrap(descriptors.first)
        let postScriptName = try XCTUnwrap(
            CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String
        )

        XCTAssertEqual(postScriptName, "OpenDyslexicThree-Regular")
        XCTAssertEqual(FontFamilyPreset.dyslexia.font(size: 18).fontName, postScriptName)
    }
}