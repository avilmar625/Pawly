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
            if UIDevice.current.userInterfaceIdiom == .pad && bounds.size.width >= 680 &&
                !typeSize.isAccessibilitySize
            {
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
