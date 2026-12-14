import SwiftUI

/// Native DisclosureGroup with a per-section expansion preference.
struct PawlyPersistentDisclosureGroup<Content: View>: View {
    let indent: CGFloat
    let title: String
    let subtitle: LocalizedStringKey?
    let icon: String?
    let headerIdentifier: String
    let storageKey: String
    let highlighted: Bool
    let onAdd: (() -> Void)?
    let tint: Color
    private let content: Content
    @State private var isExpanded: Bool

    init(
        title: String,
        subtitle: LocalizedStringKey? = nil,
        icon: String? = nil,
        indent: CGFloat = 0,
        storageKey: String,
        headerIdentifier: String? = nil,
        defaultExpanded: Bool = true,
        highlighted: Bool = false,
        tint: Color = PawlyColors.primary,
        onAdd: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.indent = indent
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.headerIdentifier = headerIdentifier ?? storageKey
        self.storageKey = storageKey
        self.highlighted = highlighted
        self.onAdd = onAdd
        self.tint = tint
        self.content = content()
        _isExpanded = State(
            initialValue: UserDefaults.standard.object(forKey: storageKey) as? Bool ?? defaultExpanded
        )
    }

    var body: some View {
        Group {
            HStack(spacing: 4) {
                Button { isExpanded.toggle() } label: {
                    header
                }.buttonStyle(.borderless)
                    .accessibilityIdentifier(headerIdentifier)
                    .accessibilityValue(Text(isExpanded ? "Contraer" : "Expandir"))
                if let onAdd {
                    Button(action: onAdd) {
                        Image(systemName: "plus.circle.fill").font(.title3).frame(width: 44, height: 44)
                    }.buttonStyle(.borderless).accessibilityLabel("Añadir registro")
                        .accessibilityHint(Text(LocalizedStringKey(title)))
                        .accessibilityIdentifier(headerIdentifier + ".add")
                }
            }
            .padding(.top, indent > 0 ? 5 : 0)
            if isExpanded { if indent > 0 { content.padding(.leading, indent) } else { content } }
        }.tint(tint)
            .onChange(of: isExpanded) { UserDefaults.standard.set($0, forKey: storageKey) }
    }

    private var header: some View {
        HStack(spacing: 11) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 11))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(title)).font(.headline).foregroundStyle(PawlyColors.ink)
                if let subtitle {
                    Text(subtitle).font(.caption).foregroundStyle(PawlyColors.muted)
                }
            }
            Spacer(minLength: 4)
            Image(systemName: isExpanded ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(tint)
        }
        .padding(highlighted ? 12 : 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if highlighted {
                RoundedRectangle(cornerRadius: 15, style: .continuous).fill(PawlyColors.mint)
            }
        }
        .contentShape(Rectangle())
    }
}
