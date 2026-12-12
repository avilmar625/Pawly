import XCTest
import SwiftUI
import UIKit
@testable import Pawly

final class PawlyPaletteContrastTests: XCTestCase {
    @MainActor private func luminance(_ color: Color, style: UIUserInterfaceStyle) throws -> Double {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let rgb = try XCTUnwrap(UIColor(color).resolvedColor(with: traits).cgColor.converted(
            to: try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), intent: .relativeColorimetric, options: nil
        )?.components)
        let components = rgb.prefix(3).map { component -> Double in
            let value = Double(component)
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        XCTAssertEqual(components.count, 3)
        return components[0] * 0.2126 + components[1] * 0.7152 + components[2] * 0.0722
    }

    @MainActor func testSmallTextContrastInEveryPalette() throws {
        for style in [UIUserInterfaceStyle.light, .dark] {
            func check(_ ink: Color, on background: Color, _ description: String) throws {
                let left = try luminance(ink, style: style)
                let right = try luminance(background, style: style)
                let ratio = (max(left, right) + 0.05) / (min(left, right) + 0.05)
                XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(description) in appearance \(style.rawValue)")
            }
            for background in [
                PawlyColors.canvas,
                PawlyColors.surface,
                PawlyColors.raisedSurface,
                PawlyColors.mint,
                PawlyColors.peach
            ] {
                try check(PawlyColors.ink, on: background, "Body")
                try check(PawlyColors.muted, on: background, "Secondary text")
                for accent in ["forest", "ocean", "berry", "sunset"] {
                    try check(PawlyColors.accentColor(accent), on: background, accent)
                }
            }
            for accent in ["forest", "ocean", "berry", "sunset"] {
                try check(.white, on: PawlyColors.accentFill(accent), "Filled control " + accent)
            }
        }
    }
}
