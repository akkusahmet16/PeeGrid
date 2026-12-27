import PeeGridCore
import PeeGridSync
import SwiftUI

struct GridsTabView: View {
    @Bindable var appState: AppState
    @AppStorage("peegrid.lastViewedGridKey") private var lastViewedGridKey = ""
    @Environment(\.colorScheme) private var colorScheme
    @State private var path: [String] = []
    @State private var didRestoreLastViewed = false
    @State private var showCreateGrid = false
    @State private var showAuthSheet = false

    private var personalKey: String {
        appState.store.personalGridKey
    }

    private var incomingOwnershipTransfers: [OwnershipTransferRecord] {
        guard let userID = appState.authSession?.userID else { return [] }
        return appState.pendingOwnershipTransfers.filter { $0.toUserID == userID }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    NavigationLink(value: personalKey) {
                        personalGridRow
                    }
                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                } header: {
                    Text("Tabloların")
                }

                if appState.isSignedIn && !incomingOwnershipTransfers.isEmpty {
                    Section("Sahiplik devir istekleri") {
                        ForEach(incomingOwnershipTransfers) { transfer in
                            ownershipTransferRow(transfer)
                                .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                        }
                    }
                }

                if appState.isSignedIn && !appState.pendingInvites.isEmpty {
                    Section("Bekleyen davetler") {
                        ForEach(appState.pendingInvites) { invite in
                            inviteRow(invite)
                                .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                        }
                    }
                }

                if appState.isSignedIn {
                    Section("Ortak arkadaş tabloları") {
                        if appState.sharedGrids.isEmpty {
                            Text("Henüz ortak tablon yok. Sağ üstteki + düğmesiyle yeni bir tablo oluşturabilirsin.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                        } else {
                            ForEach(appState.sharedGrids) { grid in
                                NavigationLink(value: "shared:\(grid.id.uuidString)") {
                                    sharedGridRow(grid)
                                }
                                .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                            }
                        }
                    }
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Arkadaş tabloları")
                                .font(.subheadline.weight(.semibold))
                            Text("Arkadaş ekleyip ortak tablo açmak için e-posta ve şifre ile giriş yapabilirsin.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button("Giriş yap / Kayıt ol") {
                                showAuthSheet = true
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(PeeGridTheme.accent)
                            .foregroundStyle(PeeGridTheme.inkOnAccent)
                            .padding(.top, 2)
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Tablolar")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        if appState.isSignedIn {
                            showCreateGrid = true
                        } else {
                            showAuthSheet = true
                        }
                    } label: {
                        Image(systemName: "plus")
                            .fontWeight(.semibold)
                    }
                    .accessibilityLabel("Yeni tablo oluştur")
                }
            }
            .refreshable {
                await appState.refreshSocialState()
            }
            .task(id: appState.authSession?.userID) {
                if appState.isSignedIn {
                    await appState.refreshSocialState()
                }
            }
            .navigationDestination(for: String.self) { key in
                if key == personalKey {
                    GridDetailView(
                        title: "Kişisel",
                        snapshot: appState.snapshot
                    )
                    .onAppear {
                        lastViewedGridKey = key
                    }
                } else if key.hasPrefix("shared:"),
                          let id = UUID(uuidString: String(key.dropFirst("shared:".count))),
                          let summary = appState.sharedGrids.first(where: { $0.id == id }) {
                    SharedGridDetailView(appState: appState, summary: summary)
                        .onAppear {
                            lastViewedGridKey = key
                        }
                }
            }
            .onAppear {
                guard !didRestoreLastViewed else { return }
                didRestoreLastViewed = true
                if lastViewedGridKey == personalKey {
                    path = [personalKey]
                }
            }
            .sheet(isPresented: $showCreateGrid) {
                CreateGridSheet(appState: appState)
            }
            .sheet(isPresented: $showAuthSheet) {
                AuthSheet(appState: appState)
            }
        }
    }

    private var personalGridRow: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Circle()
                    .fill(PeeGridTheme.accent)
                    .frame(width: 9, height: 9)

                Text("Kişisel")
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Text("Yalnızca sen")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ProgressRowView(
                title: "Günün Tamamı",
                filled: appState.snapshot.dailyFilledCount,
                target: GridConstants.dailyCellCount,
                percent: appState.snapshot.dailyProgressPercent,
                isComplete: appState.snapshot.dailyAchievement.isActive
            )

            ProgressRowView(
                title: "Haftanın Tamamı",
                filled: appState.snapshot.weeklyFilledCount,
                target: GridConstants.weeklyCellCount,
                percent: appState.snapshot.weeklyProgressPercent,
                isComplete: appState.snapshot.weeklyAchievement.isActive
            )
        }
        .padding(.vertical, 6)
    }

    private func sharedGridRow(_ grid: SharedGridSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle()
                    .fill(grid.isSharingEnabled ? PeeGridTheme.accent : Color.secondary.opacity(0.4))
                    .frame(width: 9, height: 9)

                Text(grid.name)
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Text("\(grid.memberCount) üye")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            ProgressRowView(
                title: "Günün Tamamı",
                filled: grid.dailyFilledCount,
                target: GridConstants.dailyCellCount,
                percent: grid.dailyProgressPercent,
                isComplete: grid.dailyFilledCount == GridConstants.dailyCellCount
            )

            ProgressRowView(
                title: "Haftanın Tamamı",
                filled: grid.weeklyFilledCount,
                target: GridConstants.weeklyCellCount,
                percent: grid.weeklyProgressPercent,
                isComplete: grid.weeklyFilledCount == GridConstants.weeklyCellCount
            )

            if !grid.isSharingEnabled {
                Text("Paylaşım duraklatıldı")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 6)
    }

    private func ownershipTransferRow(_ transfer: OwnershipTransferRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(transfer.gridName)
                .font(.headline.weight(.semibold))
            Text("@\(transfer.fromUsername) bu tablonun sahipliğini sana devretmek istiyor.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button("Reddet") {
                    Task {
                        if case .failure(let error) = await appState.respondOwnershipTransfer(transferID: transfer.id, accept: false) {
                            appState.errorMessage = appState.localizedBackendError(error)
                        }
                    }
                }
                .buttonStyle(.bordered)

                Button("Kabul et") {
                    Task {
                        if case .failure(let error) = await appState.respondOwnershipTransfer(transferID: transfer.id, accept: true) {
                            appState.errorMessage = appState.localizedBackendError(error)
                        }
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(PeeGridTheme.accent)
                .foregroundStyle(PeeGridTheme.inkOnAccent)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }

    private func inviteRow(_ invite: GridInviteRecord) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(invite.gridName)
                .font(.headline.weight(.semibold))
            Text("@\(invite.inviterUsername) seni davet etti · Üyeler: \(invite.memberUsernames.map { "@\($0)" }.joined(separator: ", "))")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("Katıldıktan sonra yeni kayıtların otomatik paylaşılır; eski kayıtların aktarılmaz. Ayrılırsan doldurduğun dakikalar isimsiz sayı olarak kalır. Küçük gruplarda katkının kime ait olduğu tahmin edilebilir.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                Button("Reddet") {
                    Task { await appState.respondInvite(inviteID: invite.id, accept: false) }
                }
                .buttonStyle(.bordered)

                Button("Katıl") {
                    Task { await appState.respondInvite(inviteID: invite.id, accept: true) }
                }
                .buttonStyle(.borderedProminent)
                .tint(PeeGridTheme.accent)
                .foregroundStyle(PeeGridTheme.inkOnAccent)
            }
            .padding(.top, 2)
        }
        .padding(.vertical, 4)
    }
}
