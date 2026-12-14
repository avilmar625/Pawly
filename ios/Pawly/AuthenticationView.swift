import SwiftUI
import AuthenticationServices

struct AuthenticationView: View {
    @EnvironmentObject private var session: PawlySession
    @State private var isRegistering = false
    @State private var name = ""
    @State private var username = ""
    @State private var email = ""
    @State private var password = ""
    @State private var resetEmail = ""
    @State private var showResetForm = false
    @State private var resetResult: String?
    @State private var isResetting = false
    @State private var showPassword = false
    @State private var message: String?
    @State private var isError = false
    @State private var isWorking = false
    @State private var isGoogleWorking = false

    private var submitDisabled: Bool {
        isWorking || isResetting || isGoogleWorking || email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || password.isEmpty || (isRegistering && (password.count < 6 ||
                    name.trimmingCharacters(in: .whitespaces).isEmpty || username.isEmpty))
    }

    private var passwordContentType: UITextContentType {
        #if DEBUG && targetEnvironment(simulator)
            // Keep synthetic credentials out of the simulator user's Passwords keychain.
            if PawlyApp.usesLocalEmulators { return .oneTimeCode }
        #endif
        return isRegistering ? .newPassword : .password
    }

    var body: some View {
        ZStack {
            PawlyColors.canvas.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    HStack { Spacer()
                        PawlyLogo()
                        Spacer()
                    }
                    .padding(.top, 42)
                    VStack(alignment: .leading, spacing: 7) {
                        Text(isRegistering ? "Crea tu cuenta" : "Qué alegría verte")
                            .font(.system(size: 31, weight: .bold, design: .rounded))
                            .foregroundStyle(PawlyColors.ink)
                        #if DEBUG
                            Label(
                                isRegistering ? "auth.testing.register" : "auth.testing.account",
                                systemImage: "testtube.2"
                            )
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(PawlyColors.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        #else
                            Text(isRegistering ? "Empieza a cuidar, recordar y compartir cada aventura." :
                                "Entra en tu espacio y sigue las aventuras de tu compañero.")
                                .font(.subheadline).foregroundStyle(PawlyColors.muted)
                        #endif
                    }
                    VStack(spacing: 14) {
                        if isRegistering {
                            field("Tu nombre", text: $name, icon: "person")
                                .textInputAutocapitalization(.words)
                            field("Nombre de usuario", text: $username, icon: "at")
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        field("Correo electrónico", text: $email, icon: "envelope")
                            .keyboardType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        HStack {
                            Image(systemName: "lock").foregroundStyle(PawlyColors.muted)
                            Group {
                                if showPassword {
                                    TextField("Contraseña", text: $password)
                                } else {
                                    SecureField("Contraseña", text: $password)
                                }
                            }
                            .accessibilityIdentifier("auth.password")
                            .textContentType(passwordContentType)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            Button { showPassword.toggle() } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye")
                                    .foregroundStyle(PawlyColors.muted)
                            }.frame(minWidth: 44, minHeight: 44).buttonStyle(.plain)
                                .accessibilityIdentifier("auth.showPassword")
                                .accessibilityLabel(showPassword ? "Ocultar contraseña" : "Mostrar contraseña")
                        }
                        .padding(16)
                        .background(PawlyColors.surface, in: RoundedRectangle(cornerRadius: 15))
                    }
                    if let message {
                        Text(LocalizedStringKey(message)).font(.footnote)
                            .foregroundStyle(isError ? .red : PawlyColors.primary)
                    }
                    Button {
                        Task {
                            await submit()
                        }
                    } label: {
                        HStack {
                            if isWorking { ProgressView().tint(.white) }
                            Text(isRegistering ? "Crear cuenta" : "Iniciar sesión")
                                .fontWeight(.bold)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 17)
                        .background(PawlyColors.accentFill, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.white)
                    }
                    .accessibilityIdentifier("auth.submit")
                    .disabled(submitDisabled)
                    .opacity(isWorking ? 0.7 : 1)
                    if !isRegistering && PawlyAppleSignIn.enabled {
                        PawlyAppleButton {
                            Task {
                                guard !isWorking, !isGoogleWorking else { return }
                                isWorking = true
                                defer { isWorking = false }
                                do {
                                    try await PawlyAppleSignIn.shared.authenticate()
                                    message = nil
                                }
                                catch let failure as ASAuthorizationError where failure.code == .canceled { }
                                catch {
                                    message = PawlyServiceMessage.key(for: error)
                                    isError = true
                                }
                            }
                        }
                        .frame(maxWidth: .infinity).frame(height: 50)
                        .disabled(isWorking || isGoogleWorking || isResetting)
                    }
                    if !isRegistering {
                        Button {
                            Task {
                                isGoogleWorking = true
                                do {
                                    try await PawlyGoogleSignIn.signIn()
                                    message = nil
                                }
                                catch {
                                    message = PawlyServiceMessage.key(for: error)
                                    isError = true
                                }
                                isGoogleWorking = false
                            }
                        } label: {
                            HStack { if isGoogleWorking { ProgressView() }
                                Image(systemName: "g.circle.fill")
                                Text("Continuar con Google")
                            }
                            .fontWeight(.semibold).frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(PawlyColors.surface, in: RoundedRectangle(cornerRadius: 15))
                            .overlay(RoundedRectangle(cornerRadius: 15).stroke(PawlyColors.muted.opacity(0.25)))
                            .foregroundStyle(PawlyColors.ink)
                        }.disabled(isWorking || isGoogleWorking || isResetting)
                    }
                    if !isRegistering {
                        Button {
                            resetEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
                            message = nil
                            showResetForm = true
                        } label: {
                            if isResetting { ProgressView() }
                            else { Text("He olvidado mi contraseña") }
                        }
                        .accessibilityIdentifier("auth.reset")
                        .disabled(isWorking || isGoogleWorking || isResetting)
                        .font(.footnote.weight(.semibold)).foregroundStyle(PawlyColors.primary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .alert("He olvidado mi contraseña", isPresented: $showResetForm) {
                            TextField("Correo electrónico", text: $resetEmail)
                                .keyboardType(.emailAddress).textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            Button("Cancelar", role: .cancel) {}
                            Button("auth.reset.send") {
                                Task {
                                    await resetPassword()
                                }
                            }
                            .disabled(resetEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    HStack {
                        Text(isRegistering ? "¿Ya tienes cuenta?" : "¿Todavía no tienes cuenta?")
                            .foregroundStyle(PawlyColors.muted)
                        Button(isRegistering ? "Inicia sesión" : "Regístrate") {
                            isRegistering.toggle()
                            message = nil
                        }
                        .accessibilityIdentifier("auth.switchMode")
                        .disabled(isWorking || isGoogleWorking || isResetting)
                        .fontWeight(.bold).foregroundStyle(PawlyColors.primary)
                    }
                    .font(.subheadline).frame(maxWidth: .infinity)
                    PawlyLegalLinks().font(.footnote)
                    Text("Al continuar aceptas las condiciones y la política de privacidad de Pawly.")
                        .font(.caption2).foregroundStyle(PawlyColors.muted)
                        .multilineTextAlignment(.center)
                }
                .padding(24)
            }
        }
        .alert("He olvidado mi contraseña", isPresented: Binding(
            get: { resetResult != nil },
            set: { if !$0 { resetResult = nil } }
        )) {
            Button("Aceptar", role: .cancel) {}
        } message: {
            Text(LocalizedStringKey(resetResult ?? ""))
        }
    }

    private func field(_ title: String, text: Binding<String>, icon: String) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(PawlyColors.muted)
            TextField(LocalizedStringKey(title), text: text).accessibilityIdentifier("auth." + icon)
        }
        .padding(16)
        .background(PawlyColors.surface, in: RoundedRectangle(cornerRadius: 15))
    }

    @MainActor private func submit() async {
        isWorking = true
        defer { isWorking = false }
        do {
            if isRegistering {
                try await session.register(email: email, password: password, displayName: name, username: username)
                message = "Cuenta creada. Revisa tu correo para verificarla."
                isError = false
            } else {
                try await session.signIn(email: email, password: password)
            }
        } catch {
            message = PawlyServiceMessage.key(for: error)
            isError = true
        }
    }

    @MainActor private func resetPassword() async {
        guard !isResetting else { return }
        let address = resetEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { return }
        isResetting = true
        defer { isResetting = false }
        do {
            try await session.resetPassword(email: address)
            resetResult = "auth.reset.requested"
        } catch {
            resetResult = PawlyServiceMessage.key(for: error)
        }
    }
}
