import SwiftUI

/// The available width is the detail area after the system sidebar and window insets.
struct PawlyDayColumns<Primary: View, Detail: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let identifier: String
    let spacing: CGFloat
    @ViewBuilder let primary: (Bool) -> Primary
    @ViewBuilder let detail: (Bool) -> Detail

    var body: some View {
        GeometryReader { bounds in
            if PawlyColumnLayout.isWide(bounds.size.width, typeSize) {
                HStack(alignment: .top, spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: spacing) { primary(true) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                    .frame(width: bounds.size.width * 0.49)
                    .accessibilityIdentifier(identifier + ".list")
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: spacing) { detail(true) }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                    .accessibilityIdentifier(identifier + ".detail")
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: spacing) {
                        primary(false)
                        detail(false)
                    }
                    .padding(.horizontal, identifier == "home" ? 18 : 16)
                    .padding(.vertical, identifier == "home" ? 18 : 8)
                    .frame(maxWidth: 760)
                    .frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier(identifier + ".scroll")
            }
        }
    }
}

@MainActor private enum PawlyColumnLayout {
    static func isWide(_ width: CGFloat, _ typeSize: DynamicTypeSize) -> Bool {
        UIDevice.current.userInterfaceIdiom == .pad && width >= 680 && !typeSize.isAccessibilitySize
    }
}

/// Keep native List sections, editing and swipe actions in the primary pane.
struct PawlyListDetail<Primary: View, Detail: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let identifier: String
    @ViewBuilder let primary: (Bool) -> Primary
    @ViewBuilder let detail: () -> Detail

    var body: some View {
        GeometryReader { bounds in
            if PawlyColumnLayout.isWide(bounds.size.width, typeSize) {
                HStack(alignment: .top, spacing: 0) {
                    primary(true).frame(width: bounds.size.width * 0.49)
                    Divider()
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) { detail() }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(18)
                    }
                    .accessibilityIdentifier(identifier + ".detail")
                }
            } else {
                primary(false)
            }
        }
    }
}
