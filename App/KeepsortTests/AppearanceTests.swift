import AppKit
import XCTest
@testable import Keepsort

/// Contrast of the brand colors in both appearances, resolved from the asset catalog.
final class AppearanceTests: XCTestCase {
    private func rgb(_ color: NSColor, _ appearance: NSAppearance.Name) -> (Double, Double, Double) {
        var out = (0.0, 0.0, 0.0)
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
            let c = color.usingColorSpace(.sRGB)!
            out = (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
        }
        return out
    }

    private func luminance(_ c: (Double, Double, Double)) -> Double {
        func f(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * f(c.0) + 0.7152 * f(c.1) + 0.0722 * f(c.2)
    }

    private func contrast(_ a: NSColor, _ b: NSColor, _ appearance: NSAppearance.Name) -> Double {
        let la = luminance(rgb(a, appearance)), lb = luminance(rgb(b, appearance))
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    func testAccentIsReadableOnTheWindowInBothAppearances() throws {
        let accent = try XCTUnwrap(NSColor(named: "AccentColor", bundle: Bundle(for: SessionModel.self)))
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            XCTAssertGreaterThanOrEqual(contrast(accent, .windowBackgroundColor, appearance), 4.5, "\(appearance.rawValue)")
        }
    }

    func testProminentButtonLabelIsReadableInBothAppearances() throws {
        let fill = try XCTUnwrap(NSColor(named: "ButtonFill", bundle: Bundle(for: SessionModel.self)))
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            XCTAssertGreaterThanOrEqual(contrast(.white, fill, appearance), 4.5, "label on fill, \(appearance.rawValue)")
            XCTAssertGreaterThanOrEqual(contrast(fill, .windowBackgroundColor, appearance), 3.0, "fill edge, \(appearance.rawValue)")
        }
    }
}
