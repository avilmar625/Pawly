import SwiftUI
import UIKit

enum PawlyColors {
    static var isDarkMode: Bool {
        UserDefaults.standard.bool(forKey: "pawly.darkMode")
    }

    static var primary: Color {
        accentColor(UserDefaults.standard.string(forKey: "pawly.accent") ?? "forest")
    }

    static var accentFill: Color {
        accentFill(UserDefaults.standard.string(forKey: "pawly.accent") ?? "forest")
    }

    static func accentFill(_ accent: String) -> Color {
        switch accent {
        case "ocean": return Color(red: 0.10, green: 0.39, blue: 0.57)
        case "berry": return Color(red: 0.48, green: 0.29, blue: 0.50)
        case "sunset": return Color(red: 159 / 255, green: 74 / 255, blue: 45 / 255)
        default: return Color(red: 0.13, green: 0.40, blue: 0.31)
        }
    }

    static func accentColor(_ accent: String) -> Color {
        let light = UIColor(accentFill(accent))
        let dark: UIColor
        switch accent {
        case "ocean": dark = UIColor(red: 0.48, green: 0.82, blue: 1, alpha: 1)
        case "berry": dark = UIColor(red: 0.91, green: 0.68, blue: 0.94, alpha: 1)
        case "sunset": dark = UIColor(red: 1, green: 0.72, blue: 0.58, alpha: 1)
        default: dark = UIColor(red: 0.56, green: 0.85, blue: 0.69, alpha: 1)
        }
        return adaptive(light: light, dark: dark)
    }

    /// Dynamic UIKit colors automatically update when the app appearance changes.
    private static func adaptive(light: UIColor, dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in traits.userInterfaceStyle == .dark ? dark : light })
    }
    static var surface: Color { adaptive(light: .white, dark: UIColor(red: 0.12, green: 0.15, blue: 0.13, alpha: 1)) }
    static var raisedSurface: Color { adaptive(
        light: .white,
        dark: UIColor(red: 0.16, green: 0.19, blue: 0.17, alpha: 1)
    ) }
    static var mint: Color { adaptive(
        light: UIColor(red: 0.88, green: 0.95, blue: 0.90, alpha: 1),
        dark: UIColor(red: 0.13, green: 0.22, blue: 0.19, alpha: 1)
    ) }
    static var canvas: Color { adaptive(
        light: UIColor(red: 0.96, green: 0.97, blue: 0.94, alpha: 1),
        dark: UIColor(red: 0.07, green: 0.09, blue: 0.08, alpha: 1)
    ) }
    static var ink: Color { adaptive(light: UIColor(red: 0.13, green: 0.20, blue: 0.17, alpha: 1), dark: .white) }
    static var muted: Color { adaptive(
        light: UIColor(red: 107 / 255, green: 102 / 255, blue: 92 / 255, alpha: 1),
        dark: UIColor(red: 0.68, green: 0.73, blue: 0.69, alpha: 1)
    ) }
    static var peach: Color { adaptive(
        light: UIColor(red: 0.99, green: 0.90, blue: 0.82, alpha: 1),
        dark: UIColor(red: 0.25, green: 0.19, blue: 0.14, alpha: 1)
    ) }
}

struct PawlyLogo: View {
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "pawprint.fill")
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(PawlyColors.primary)
            Text("pawly")
                .font(.system(size: 30, weight: .heavy, design: .rounded))
                .tracking(-1.2)
                .foregroundStyle(PawlyColors.ink)
        }
    }
}

extension View {
    func pawlyCard() -> some View {
        padding(18)
            .background(PawlyColors.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(PawlyColors.ink.opacity(0.045), lineWidth: 1)
            )
            .shadow(color: PawlyColors.ink.opacity(0.045), radius: 18, x: 0, y: 8)
    }
}
