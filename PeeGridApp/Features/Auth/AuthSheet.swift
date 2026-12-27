import PeeGridSync
import SwiftUI

struct AuthSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Mode = .signIn
    @State private var email = ""
    @State private var password = ""
    @State private var username = ""
    @State private var migrateLocalLogs = false
    @State private var errorText: String?

    enum Mode: String, CaseIterable, Identifiable {
        case signIn = "Giriş Yap"
        case signUp = "Kayıt Ol"
        var id: String { rawValue }
    }

    private var canSubmit: Bool {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, trimmedEmail.contains("@"), password.count >= 6 else {
            return false
        }
        if mode == .signUp {
            let handle = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return handle.count >= 3 && handle.count <= 24
        }
        return true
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
            .navigationTitle("Hesap")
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

    private func submit() async {
        errorText = nil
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
        case .failure(let error):
            errorText = appState.localizedBackendError(error)
        }
    }
}
