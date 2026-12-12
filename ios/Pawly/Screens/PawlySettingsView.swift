import SwiftUI
import MapKit
@preconcurrency import CoreLocation
import FirebaseAuth
import FirebaseFirestore
import PhotosUI
import UIKit

struct PawlySettingsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var swatchSize: CGFloat = 38
    @AppStorage("pawly.darkMode") private var darkMode = false
    @AppStorage("pawly.accent") private var accent = "forest"
    @AppStorage("pawly.language") private var language = "es"
    @AppStorage("pawly.notificationsEnabled") private var notificationsEnabled = true
    @StateObject private var reminders = PawlyReminderStore.shared
    @State private var message: String?
    private let accents = [("forest", "Bosque"), ("ocean", "Océano"), ("berry", "Baya"), ("sunset", "Atardecer")]
    var body: some View {
        Form {
            Section("Diseño") {
                Toggle("Modo oscuro", isOn: $darkMode).accessibilityIdentifier("settings.darkMode")
                VStack(alignment: .leading, spacing: 12) {
                    Text("Color principal")
                    let columns = Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 2 : 4)
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(accents.indices, id: \.self) { index in
                            let item = accents[index]
                            Button { accent = item.0 } label: {
                                VStack {
                                    Circle().fill(PawlyColors.accentFill(item.0))
                                        .frame(width: min(swatchSize, 54), height: min(swatchSize, 54))
                                        .overlay {
                                            if accent == item
                                                .0
                                            {
                                                Image(systemName: "checkmark").font(.body.bold())
                                                    .foregroundStyle(.white)
                                            }
                                        }
                                        .overlay(Circle()
                                            .stroke(accent == item.0 ? Color.primary : .clear, lineWidth: 2)
                                            .padding(-3))
                                    if typeSize.isAccessibilitySize {
                                        Text(LocalizedStringKey(item.1)).font(.caption).multilineTextAlignment(.center)
                                    }
                                }.frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                                .accessibilityLabel(LocalizedStringKey(item.1))
                                .accessibilityAddTraits(accent == item.0 ? .isSelected : [])
                                .accessibilityIdentifier("settings.accent." +
                                    (typeSize.isAccessibilitySize ? "large." : "") + item.0)
                        }
                    }
                }.padding(.vertical, 5)
            }
            Section("Idioma") {
                Picker("Idioma preferido", selection: $language) {
                    ForEach(PawlyLanguage.allCases) { option in Text(verbatim: option.nativeName).tag(option.rawValue) }
                }.accessibilityIdentifier("settings.language")
            }
            Section("Avisos") {
                Toggle("Notificaciones de Pawly", isOn: $notificationsEnabled)
                    .onChange(of: notificationsEnabled) { enabled in Task {
                        if enabled {
                            message = await reminders.requestPermission()
                        } else {
                            reminders.cancelAllNotifications()
                            PawlyAppDelegate.disableRemoteNotifications()
                            message = "Notificaciones de Pawly desactivadas en este dispositivo."
                        }
                    }}
                NavigationLink { PawlyRemindersView() } label: { Label(
                    "Gestionar recordatorios",
                    systemImage: "bell.badge"
                ) }
                Button("Activar avisos") {
                    if notificationsEnabled { Task {
                        message = await reminders.requestPermission()
                    } }
                    else { notificationsEnabled = true }
                }
                if let message { Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(.secondary) }
            }
            Section("Privacidad") { PawlyLegalLinks()
                Text(
                    "La apariencia se guarda en este dispositivo. Los avisos locales dependen del permiso de notificaciones de iOS."
                )
                .font(.caption).foregroundStyle(.secondary)
            }
        }.navigationTitle(Text(verbatim: PawlyLanguage.text("Ajustes", language: language)))
            .environment(\.colorScheme, darkMode ? .dark : .light)
            .preferredColorScheme(darkMode ? .dark : .light)
    }
}
