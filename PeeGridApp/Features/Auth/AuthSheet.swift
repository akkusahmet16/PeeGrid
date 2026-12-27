import PeeGridSync
import SwiftUI

struct AuthSheet: View {
    private static let minOTPLength = 6
    private static let maxOTPLength = 10

    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var username = ""
    @State private var migrateLocalLogs = false
    @State private var awaitingOTPVerification = false
    @State private var otpCode = ""
    @State private var infoText: String?
    @State private var errorText: String?

    enum Mode: String, CaseIterable, Identifiable {
        case signIn = "Giriş Yap"
        case signUp = "Kayıt Ol"
        var id: String { rawValue }
    }

    private var isSignUpUsernameValid: Bool {
        let handle = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return handle.wholeMatch(of: /^[a-z0-9_]{3,24}$/) != nil
    }

    private var canSubmit: Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, trimmedEmail.contains("@"), password.count >= 6 else {
            return false
        }
        if mode == .signUp {
            return isSignUpUsernameValid
        }
        return true
    }

    private var normalizedOTP: String {
        otpCode.filter(\.isNumber)
    }

    var body: some View {
        NavigationStack {
            Form {
                if !appState.isSupabaseConfigured {
                    Section {
                        Label {
                            Text("Supabase bağlantısı henüz yapılandırılmadı. `Config/Supabase.local.xcconfig` içine proje URL ve publishable anahtarını ekledikten sonra giriş aktif olur.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "info.circle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                }

                if awaitingOTPVerification {
                    otpVerificationSections
                } else {
                    credentialsSections
                }
            }
            .navigationTitle(awaitingOTPVerification ? "E-posta Doğrulama" : "Hesap")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") {
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var credentialsSections: some View {
        Section {
            Picker("İşlem", selection: $mode) {
                ForEach(Mode.allCases) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .pickerStyle(.segmented)
        }

        Section("Hesap bilgileri") {
            TextField("E-posta", text: $email)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()

            SecureField("Şifre (en az 6 karakter)", text: $password)
                .textContentType(mode == .signUp ? .newPassword : .password)

            if mode == .signUp {
                TextField("Kullanıcı adı (örn. ahmet_16)", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !username.isEmpty && !isSignUpUsernameValid {
                    Text("Kullanıcı adı 3–24 karakter olmalı: yalnızca a–z, 0–9 ve _.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }

        if appState.anonymousLogCount > 0 {
            Section {
                Toggle(isOn: $migrateLocalLogs) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mevcut \(appState.anonymousLogCount) yerel kaydı taşı")
                            .font(.subheadline.weight(.medium))
                        Text("Kayıtlar yalnızca kişisel tablona aktarılır, eski gruplara gönderilmez.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .tint(PeeGridTheme.accent)
            }
        }

        if let errorText {
            Section {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.red)
            }
        }

        Section {
            Button {
                Task {
                    await submit()
                }
            } label: {
                HStack {
                    Spacer()
                    if appState.isAuthBusy {
                        ProgressView()
                    } else {
                        Text(mode.rawValue)
                            .fontWeight(.semibold)
                    }
                    Spacer()
                }
            }
            .disabled(!canSubmit || appState.isAuthBusy || !appState.isSupabaseConfigured)
        }

        Section {
            Text("Apple ile giriş, Apple Developer hesabı hazır olduğunda eklenecek. Şu an Supabase e-posta/şifre girişi kullanılıyor.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var otpVerificationSections: some View {
        Section {
            Text("\(email.trimmingCharacters(in: .whitespacesAndNewlines)) adresine gönderilen doğrulama kodunu gir.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            TextField("Doğrulama kodu", text: $otpCode)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .monospacedDigit()
                .onChange(of: otpCode) { _, newValue in
                    let digits = String(newValue.filter(\.isNumber).prefix(Self.maxOTPLength))
                    if digits != newValue {
                        otpCode = digits
                    }
                }
        }

        if let infoText {
            Section {
                Label(infoText, systemImage: "checkmark.circle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.green)
            }
        }

        if let errorText {
            Section {
                Label(errorText, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.red)
            }
        }

        Section {
            Button {
                Task {
                    await verifyOTP()
                }
            } label: {
                HStack {
                    Spacer()
                    if appState.isAuthBusy {
                        ProgressView()
                    } else {
                        Text("Doğrula")
                            .fontWeight(.semibold)
                    }
                    Spacer()
                }
            }
            .disabled(!(Self.minOTPLength...Self.maxOTPLength).contains(normalizedOTP.count) || appState.isAuthBusy)

            Button("Kodu tekrar gönder") {
                Task {
                    await resendOTP()
                }
            }
            .disabled(appState.isAuthBusy)

            Button("Geri dön", role: .cancel) {
                awaitingOTPVerification = false
                otpCode = ""
                infoText = nil
                errorText = nil
            }
            .disabled(appState.isAuthBusy)
        }
    }

    private func submit() async {
        errorText = nil
        infoText = nil
        let result: Result<Void, BackendError>
        switch mode {
        case .signIn:
            result = await appState.signIn(
                email: email,
                password: password,
                migrateLocalLogs: migrateLocalLogs && appState.anonymousLogCount > 0
            )
        case .signUp:
            result = await appState.signUp(
                email: email,
                password: password,
                username: username,
                migrateLocalLogs: migrateLocalLogs && appState.anonymousLogCount > 0
            )
        }

        switch result {
        case .success:
            dismiss()
        case .failure(.emailVerificationRequired):
            otpCode = ""
            awaitingOTPVerification = true
            infoText = "Doğrulama kodu gönderildi."
        case .failure(let error):
            errorText = appState.localizedBackendError(error)
        }
    }

    private func verifyOTP() async {
        errorText = nil
        infoText = nil
        let result = await appState.verifySignUpOTP(
            email: email,
            code: normalizedOTP,
            username: username,
            migrateLocalLogs: migrateLocalLogs && appState.anonymousLogCount > 0
        )
        switch result {
        case .success:
            dismiss()
        case .failure(let error):
            errorText = appState.localizedBackendError(error)
        }
    }

    private func resendOTP() async {
        errorText = nil
        infoText = nil
        let result = await appState.resendSignUpOTP(email: email)
        switch result {
        case .success:
            infoText = "Yeni doğrulama kodu gönderildi."
        case .failure(let error):
            errorText = appState.localizedBackendError(error)
        }
    }
}
