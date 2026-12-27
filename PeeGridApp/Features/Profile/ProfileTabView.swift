import PeeGridCore
import PeeGridSync
import SwiftUI

struct ProfileTabView: View {
    @Bindable var appState: AppState
    @Environment(\.colorScheme) private var colorScheme

    @State private var showAuthSheet = false
    @State private var pendingSignOutCount: Int?
    @State private var showDeleteAccountConfirm = false
    @State private var deleteAccountError: String?
    @State private var missingUsernameInput = ""
    @State private var missingUsernameError: String?
    @State private var isSavingUsername = false

    var body: some View {
        NavigationStack {
            List {
                Section("Hesap") {
                    if let session = appState.authSession {
                        VStack(alignment: .leading, spacing: 4) {
                            if let username = session.username {
                                Text("@\(username)")
                                    .font(.headline.weight(.semibold))
                            } else {
                                Text("Kullanıcı adı eksik")
                                    .font(.headline.weight(.semibold))
                                Text("Arkadaş eklemek için kullanıcı adını belirle.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: PeeGridSpacing.s) {
                                    TextField("örn. ahmet_16", text: $missingUsernameInput)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                    Button("Kullanıcı adını kaydet") {
                                        Task {
                                            let handle = missingUsernameInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                                            isSavingUsername = true
                                            missingUsernameError = nil
                                            let result = await appState.updateUsername(handle)
                                            isSavingUsername = false
                                            switch result {
                                            case .success:
                                                missingUsernameInput = ""
                                            case .failure(let error):
                                                missingUsernameError = appState.localizedBackendError(error)
                                            }
                                        }
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(PeeGridTheme.accent)
                                    .foregroundStyle(PeeGridTheme.inkOnAccent)
                                    .disabled(isSavingUsername || missingUsernameInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().wholeMatch(of: /^[a-z0-9_]{3,24}$/) == nil)
                                }
                                .padding(.top, PeeGridSpacing.xs)
                                if let missingUsernameError {
                                    Text(missingUsernameError)
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                }
                            }
                            Text(session.email)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .listRowBackground(PeeGridTheme.surface(for: colorScheme))

                        NavigationLink {
                            FriendsView(appState: appState)
                        } label: {
                            HStack {
                                Label("Arkadaşlar ve istekler", systemImage: "person.2")
                                Spacer()
                                let incoming = appState.friendships.filter { $0.status == .pendingIncoming }.count
                                if incoming > 0 {
                                    Text("\(incoming)")
                                        .font(.caption.bold())
                                        .monospacedDigit()
                                        .foregroundStyle(PeeGridTheme.inkOnAccent)
                                        .padding(.horizontal, PeeGridSpacing.s)
                                        .padding(.vertical, PeeGridSpacing.xxs)
                                        .background(Capsule().fill(PeeGridTheme.accent))
                                }
                            }
                        }
                        .listRowBackground(PeeGridTheme.surface(for: colorScheme))

                        if appState.pendingOutboxCount > 0 {
                            Button {
                                Task { await appState.syncOutbox() }
                            } label: {
                                HStack {
                                    Label("\(appState.pendingOutboxCount) kayıt eşitlenmeyi bekliyor", systemImage: "arrow.triangle.2.circlepath")
                                        .font(.subheadline)
                                    Spacer()
                                    if appState.isSyncing {
                                        ProgressView()
                                    } else {
                                        Text("Eşitle")
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                                    }
                                }
                            }
                            .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                        }

                        Button("Çıkış yap", role: .destructive) {
                            Task {
                                let outcome = await appState.signOut(discardPending: false)
                                if case .blockedByPendingSync(let count) = outcome {
                                    pendingSignOutCount = count
                                } else if case .failed(let message) = outcome {
                                    appState.errorMessage = message
                                }
                            }
                        }
                        .listRowBackground(PeeGridTheme.surface(for: colorScheme))

                        Button("Hesabı sil", role: .destructive) {
                            showDeleteAccountConfirm = true
                        }
                        .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                    } else {
                        VStack(alignment: .leading, spacing: PeeGridSpacing.s) {
                            Text("Yerel kişisel mod")
                                .font(.subheadline.bold())
                            Text("Kayıtların yalnızca bu cihazda saklanır. Arkadaş eklemek ve ortak tablo açmak için Supabase e-posta/şifre ile giriş yapabilirsin.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button {
                                showAuthSheet = true
                            } label: {
                                Text("Giriş yap / Kayıt ol")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(PeeGridTheme.inkOnAccent)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(
                                        RoundedRectangle(cornerRadius: PeeGridRadius.inner, style: .continuous)
                                            .fill(PeeGridTheme.accent)
                                    )
                            }
                            .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.97))
                            .padding(.top, PeeGridSpacing.xs)
                        }
                        .padding(.vertical, PeeGridSpacing.xs)
                        .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                    }
                }

                if let deleteAccountError {
                    Section {
                        Text(deleteAccountError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                    }
                }

                Section("Başarımlar") {
                    achievementRow(
                        code: .a01,
                        status: appState.snapshot.dailyAchievement,
                        filled: appState.snapshot.dailyFilledCount,
                        target: GridConstants.dailyCellCount,
                        percent: appState.snapshot.dailyProgressPercent
                    )
                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))

                    achievementRow(
                        code: .a02,
                        status: appState.snapshot.weeklyAchievement,
                        filled: appState.snapshot.weeklyFilledCount,
                        target: GridConstants.weeklyCellCount,
                        percent: appState.snapshot.weeklyProgressPercent
                    )
                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                }

                if appState.pendingDeleteCount > 0 {
                    Section {
                        Label("\(appState.pendingDeleteCount) silme işlemi bağlantı bekliyor", systemImage: "trash.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                    }
                }

                Section {
                    if appState.recentActiveEvents.isEmpty {
                        Text("Henüz kayıt yok.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                    } else {
                        ForEach(appState.recentActiveEvents) { event in
                            historyRow(event)
                                .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                        }
                        .onDelete { offsets in
                            let ids = offsets.map { appState.recentActiveEvents[$0].id }
                            appState.deleteLogs(ids: ids)
                        }
                    }
                } header: {
                    HStack {
                        Text("Kayıt geçmişi")
                        Spacer()
                        Text("\(PeeGridFormatting.integer(appState.snapshot.totalValidCount)) kayıt")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Gizlilik") {
                    Text("PeeGrid konum izni istemez. Bir arkadaşın kişisel geçmişi veya başka grup üyelikleri gösterilmez.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Profil")
            .refreshable {
                await appState.refreshSocialState()
            }
            .task(id: appState.authSession?.userID) {
                if appState.isSignedIn {
                    await appState.refreshSocialState()
                }
            }
            .sheet(isPresented: $showAuthSheet) {
                AuthSheet(appState: appState)
            }
            .confirmationDialog(
                "Eşitlenmemiş kayıtlar var",
                isPresented: Binding(
                    get: { pendingSignOutCount != nil },
                    set: { if !$0 { pendingSignOutCount = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Önce eşitle ve çık") {
                    Task {
                        await appState.syncOutbox()
                        let outcome = await appState.signOut(discardPending: false)
                        switch outcome {
                        case .blockedByPendingSync(let remaining):
                            pendingSignOutCount = remaining
                        case .failed(let message):
                            pendingSignOutCount = nil
                            appState.errorMessage = message
                        case .signedOut:
                            pendingSignOutCount = nil
                        }
                    }
                }
                Button("Vazgeç ve yine de çık", role: .destructive) {
                    Task {
                        let outcome = await appState.signOut(discardPending: true)
                        pendingSignOutCount = nil
                        if case .failed(let message) = outcome {
                            appState.errorMessage = message
                        }
                    }
                }
                Button("İptal", role: .cancel) {
                    pendingSignOutCount = nil
                }
            } message: {
                if let count = pendingSignOutCount {
                    Text("\(count) kayıt henüz sunucuya gönderilmedi. Çıkarsan bu cihazdaki yerel kopyalar temizlenir.")
                }
            }
            .confirmationDialog("Hesabı kalıcı olarak sil", isPresented: $showDeleteAccountConfirm, titleVisibility: .visible) {
                Button("Hesabımı sil", role: .destructive) {
                    Task {
                        deleteAccountError = nil
                        let result = await appState.deleteMyAccount()
                        if case .failure(let error) = result {
                            deleteAccountError = appState.localizedBackendError(error)
                        }
                    }
                }
                Button("Vazgeç", role: .cancel) {}
            } message: {
                Text("Kişisel kayıtların ve adın silinecek. Üyesi olduğun ortak tablolarda doldurduğun dakikalar isimsiz sayı olarak kalacak. Sahip olduğun çok üyeli tablolar varsa önce sahipliği devretmelisin.")
            }
        }
    }

    private func achievementRow(
        code: AchievementCode,
        status: AchievementStatus,
        filled: Int,
        target: Int,
        percent: Double
    ) -> some View {
        HStack(spacing: PeeGridSpacing.sm) {
            ZStack {
                Circle()
                    .fill(
                        status.isActive
                            ? AnyShapeStyle(
                                LinearGradient(
                                    colors: [PeeGridTheme.accentHighlight, PeeGridTheme.accent, PeeGridTheme.accentDeep],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            : AnyShapeStyle(PeeGridTheme.elevatedSurface(for: colorScheme))
                    )
                    .frame(width: 44, height: 44)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                status.isActive
                                    ? LinearGradient(colors: [Color.white.opacity(0.6), Color.black.opacity(0.14)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                    : PeeGridTheme.specularRimGradient(for: colorScheme),
                                lineWidth: 1
                            )
                    )

                Image(systemName: code == .a01 ? "clock.fill" : "calendar")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(status.isActive ? PeeGridTheme.inkOnAccent : .secondary)
            }
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: PeeGridSpacing.xs) {
                HStack(spacing: PeeGridSpacing.s) {
                    Text(PeeGridFormatting.achievementTitle(code))
                        .font(.subheadline.bold())

                    if status.isActive {
                        Text("Aktif")
                            .font(.caption.bold())
                            .foregroundStyle(PeeGridTheme.inkOnAccent)
                            .padding(.horizontal, PeeGridSpacing.s)
                            .padding(.vertical, PeeGridSpacing.xxs)
                            .background(Capsule().fill(PeeGridTheme.accent))
                    } else if status.hasEverCompleted {
                        Text("Pasif")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, PeeGridSpacing.s)
                            .padding(.vertical, PeeGridSpacing.xxs)
                            .background(Capsule().fill(PeeGridTheme.elevatedSurface(for: colorScheme)))
                    }
                }

                Text(PeeGridFormatting.achievementCondition(code))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                PrecisionProgressBar(filled: filled, target: target, height: 4)

                Text(PeeGridFormatting.progressSummary(filled: filled, target: target, percent: percent))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, PeeGridSpacing.xs)
    }

    private func historyRow(_ event: GridEvent) -> some View {
        let syncStatus = appState.syncStatus(for: event.id)
        return HStack(spacing: PeeGridSpacing.sm) {
            VStack(alignment: .leading, spacing: PeeGridSpacing.xxs) {
                HStack(spacing: PeeGridSpacing.s) {
                    Text("\(PeeGridFormatting.weekdayShort(event.localWeekday)) · \(PeeGridFormatting.time(hour: event.localHour, minute: event.localMinute))")
                        .font(.body.weight(.semibold))
                        .monospacedDigit()

                    if event.isManual {
                        Text("Elle")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, PeeGridSpacing.s)
                            .padding(.vertical, PeeGridSpacing.xxs)
                            .background(Capsule().fill(PeeGridTheme.elevatedSurface(for: colorScheme)))
                    }

                    if appState.isSignedIn && (syncStatus == .pendingUpload || syncStatus == .pendingDelete) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.caption)
                            .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                            .accessibilityLabel("Eşitleme bekliyor")
                    }
                }

                Text(PeeGridFormatting.dateLabel(year: event.localYear, month: event.localMonth, day: event.localDay))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if event.timeZoneIdentifier != TimeZone.current.identifier {
                Text(event.timeZoneIdentifier.split(separator: "/").last.map(String.init) ?? event.timeZoneIdentifier)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, PeeGridSpacing.xxs)
    }
}
