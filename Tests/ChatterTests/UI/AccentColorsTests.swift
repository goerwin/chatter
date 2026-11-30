import AppKit
import XCTest
@testable import Chatter

final class AccentColorsTests: XCTestCase {
    private func resolved(_ color: NSColor, _ appearance: NSAppearance.Name) -> NSColor {
        var result = color
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance { result = color.usingColorSpace(.sRGB)! }
        return result
    }

    func testAnyAccentStaysReadableInBothModes() {
        let accents: [NSColor] = [
            NSColor(srgbRed: 1, green: 0.84, blue: 0.04, alpha: 1),  // bright yellow
            NSColor(srgbRed: 0.39, green: 0.82, blue: 1, alpha: 1),  // light cyan
            NSColor(srgbRed: 0.85, green: 0.28, blue: 0.56, alpha: 1), // pink
            NSColor(srgbRed: 0.1, green: 0.14, blue: 0.49, alpha: 1), // deep navy
            .white, .controlAccentColor,
        ]
        let backgrounds: [NSAppearance.Name: NSColor] = [
            .darkAqua: NSColor(srgbRed: 0.118, green: 0.118, blue: 0.118, alpha: 1), .aqua: .white,
        ]
        for accent in accents {
            for (appearance, background) in backgrounds {
                let soft = resolved(AccentColors.soft(accent), appearance)
                let fill = resolved(AccentColors.fill(accent), appearance)
                XCTAssertGreaterThanOrEqual(AccentColors.contrast(soft, background), 3, "\(accent) icons in \(appearance.rawValue)")
                XCTAssertGreaterThanOrEqual(AccentColors.contrast(.white, fill), 4.5, "\(accent) button text in \(appearance.rawValue)")
                XCTAssertLessThanOrEqual(soft.saturationComponent, resolved(accent, appearance).saturationComponent + 0.01, "Softer, never brighter")
            }
        }
    }
}
