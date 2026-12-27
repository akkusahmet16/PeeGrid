import PeeGridCore
import PeeGridSync
import SwiftUI

struct GridsTabView: View {
    @Bindable var appState: AppState
    @AppStorage("peegrid.lastViewedGridKey") private var lastViewedGridKey = ""
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var path = NavigationPath()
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
            ScrollView {
                LazyVStack(alignment: .leading, spacing: PeeGridSpacing.l) {
                    VStack(alignment: .leading, spacing: PeeGridSpacing.s) {
                        sectionHeader("Tabloların")

                        NavigationLink(value: personalKey) {
                            PersonalGridCard(snapshot: appState.snapshot)
                        }
                        .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.98))
                        .modifier(SubtleScrollTransitionModifier(isEnabled: !reduceMotion))
                    }

                    if appState.isSignedIn && !incomingOwnershipTransfers.isEmpty {
                        VStack(alignment: .leading, spacing: PeeGridSpacing.s) {
                            sectionHeader("Sahiplik devir istekleri")

                            ForEach(incomingOwnershipTransfers) { transfer in
                                OwnershipTransferCard(transfer: transfer) { accept in
                                    Task {
                                        if case .failure(let error) = await appState.respondOwnershipTransfer(transferID: transfer.id, accept: accept) {
                                            appState.errorMessage = appState.localizedBackendError(error)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    if appState.isSignedIn && !appState.pendingInvites.isEmpty {
                        VStack(alignment: .leading, spacing: PeeGridSpacing.s) {
                            sectionHeader("Bekleyen davetler")

                            ForEach(appState.pendingInvites) { invite in
                                GridInviteCard(invite: invite) { accept in
                                    Task { await appState.respondInvite(inviteID: invite.id, accept: accept) }
                                }
                            }
                        }
                    }

                    if appState.isSignedIn {
                        VStack(alignment: .leading, spacing: PeeGridSpacing.s) {
                            sectionHeader("Ortak arkadaş tabloları")

                            if appState.sharedGrids.isEmpty {
                                VStack(spacing: PeeGridSpacing.s) {
                                    Image(systemName: "square.grid.2x2")
                                        .font(.title2.weight(.semibold))
                                        .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                                    Text("Henüz ortak tablon yok")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("Sağ üstteki + düğmesiyle yeni bir tablo oluşturabilirsin.")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity)
                                .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.l)
                            } else {
                                VStack(spacing: PeeGridSpacing.sm) {
                                    ForEach(appState.sharedGrids) { grid in
                                        NavigationLink(value: "shared:\(grid.id.uuidString)") {
                                            SharedGridCard(grid: grid)
                                        }
                                        .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.98))
                                        .modifier(SubtleScrollTransitionModifier(isEnabled: !reduceMotion))
                                    }
                                }
                            }
                        }
                    } else {
                        SignedOutSocialCard {
                            showAuthSheet = true
                        }
                    }
                }
                .padding(.horizontal, PeeGridSpacing.m)
                .padding(.top, PeeGridSpacing.s)
                .padding(.bottom, PeeGridSpacing.xl)
            }
            .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Tablolar")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        HapticFeedback.selection()
                        if appState.isSignedIn {
                            showCreateGrid = true
                        } else {
                            showAuthSheet = true
                        }
                    } label: {
                        Image(systemName: "plus")
                            .fontWeight(.semibold)
                            .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(.rect)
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
            .onChange(of: appState.authSession?.userID) { _, _ in
                path = NavigationPath()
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
                    path = NavigationPath([personalKey])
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

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased(with: PeeGridFormatting.turkishLocale))
            .font(.caption.weight(.semibold))
            .tracking(1.1)
            .foregroundStyle(.secondary)
            .padding(.horizontal, PeeGridSpacing.xs)
    }
}

private struct SubtleScrollTransitionModifier: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content.scrollTransition(.animated(.smooth(duration: 0.28))) { view, phase in
                view
                    .scaleEffect(phase.isIdentity ? 1.0 : 0.985)
                    .opacity(phase.isIdentity ? 1.0 : 0.92)
            }
        } else {
            content
        }
    }
}

private struct PersonalGridCard: View {
    let snapshot: GridSnapshot

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: PeeGridSpacing.sm) {
            HStack(spacing: PeeGridSpacing.s) {
                ZStack {
                    Circle()
                        .fill(PeeGridTheme.accent.opacity(colorScheme == .dark ? 0.24 : 0.26))
                        .frame(width: 14, height: 14)
                    Circle()
                        .fill(PeeGridTheme.accent)
                        .frame(width: 8, height: 8)
                }
                .accessibilityHidden(true)

                Text("Kişisel")
                    .font(.headline.bold())
                    .foregroundStyle(.primary)

                Spacer(minLength: PeeGridSpacing.xs)

                Text("Yalnızca sen")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, PeeGridSpacing.s)
                    .padding(.vertical, PeeGridSpacing.xs)
                    .background(
                        Capsule(style: .continuous)
                            .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
                    )

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }

            HourlySparkStripView(snapshot: snapshot)

            Rectangle()
                .fill(PeeGridTheme.subtleBorder(for: colorScheme))
                .frame(height: 0.5)

            ProgressRowView(
                title: "Günün Tamamı",
                filled: snapshot.dailyFilledCount,
                target: GridConstants.dailyCellCount,
                percent: snapshot.dailyProgressPercent,
                isComplete: snapshot.dailyAchievement.isActive
            )

            ProgressRowView(
                title: "Haftanın Tamamı",
                filled: snapshot.weeklyFilledCount,
                target: GridConstants.weeklyCellCount,
                percent: snapshot.weeklyProgressPercent,
                isComplete: snapshot.weeklyAchievement.isActive
            )
        }
        .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.m)
    }
}

private struct SharedGridCard: View {
    let grid: SharedGridSummary

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: PeeGridSpacing.sm) {
            HStack(spacing: PeeGridSpacing.s) {
                ZStack {
                    Circle()
                        .fill(
                            grid.isSharingEnabled
                                ? PeeGridTheme.accent.opacity(colorScheme == .dark ? 0.24 : 0.26)
                                : Color.secondary.opacity(0.16)
                        )
                        .frame(width: 14, height: 14)
                    Circle()
                        .fill(grid.isSharingEnabled ? PeeGridTheme.accent : Color.secondary.opacity(0.5))
                        .frame(width: 8, height: 8)
                }
                .accessibilityHidden(true)

                Text(grid.name)
                    .font(.headline.bold())
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer(minLength: PeeGridSpacing.xs)

                Text("\(grid.memberCount) üye")
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, PeeGridSpacing.s)
                    .padding(.vertical, PeeGridSpacing.xs)
                    .background(
                        Capsule(style: .continuous)
                            .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
                    )

                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }

            if !grid.isSharingEnabled {
                Label("Paylaşım duraklatıldı", systemImage: "pause.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, PeeGridSpacing.s)
                    .padding(.vertical, PeeGridSpacing.xs)
                    .background(
                        Capsule(style: .continuous)
                            .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
                    )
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
        }
        .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.m)
    }
}

private struct OwnershipTransferCard: View {
    let transfer: OwnershipTransferRecord
    let onRespond: (Bool) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: PeeGridSpacing.sm) {
            HStack(spacing: PeeGridSpacing.sm) {
                ZStack {
                    Circle()
                        .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
                        .frame(width: 40, height: 40)
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: PeeGridSpacing.xxs) {
                    Text(transfer.gridName)
                        .font(.headline.bold())
                    Text("@\(transfer.fromUsername) bu tablonun sahipliğini sana devretmek istiyor.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: PeeGridSpacing.s) {
                Button {
                    HapticFeedback.selection()
                    onRespond(false)
                } label: {
                    Text("Reddet")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: PeeGridRadius.inner, style: .continuous)
                                .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
                        )
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.96))

                Button {
                    HapticFeedback.recordSuccess()
                    onRespond(true)
                } label: {
                    Text("Kabul et")
                        .font(.subheadline.bold())
                        .foregroundStyle(PeeGridTheme.inkOnAccent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: PeeGridRadius.inner, style: .continuous)
                                .fill(PeeGridTheme.accent)
                        )
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.96))
            }
        }
        .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.m)
    }
}

private struct GridInviteCard: View {
    let invite: GridInviteRecord
    let onRespond: (Bool) -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: PeeGridSpacing.sm) {
            HStack(spacing: PeeGridSpacing.sm) {
                ZStack {
                    Circle()
                        .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
                        .frame(width: 40, height: 40)
                    Image(systemName: "envelope.badge.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: PeeGridSpacing.xxs) {
                    Text(invite.gridName)
                        .font(.headline.bold())
                    Text("@\(invite.inviterUsername) seni davet etti · Üyeler: \(invite.memberUsernames.map { "@\($0)" }.joined(separator: ", "))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Text("Katıldıktan sonra yeni kayıtların otomatik paylaşılır; eski kayıtların aktarılmaz. Ayrılırsan doldurduğun dakikalar isimsiz sayı olarak kalır. Küçük gruplarda katkının kime ait olduğu tahmin edilebilir.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: PeeGridSpacing.s) {
                Button {
                    HapticFeedback.selection()
                    onRespond(false)
                } label: {
                    Text("Reddet")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: PeeGridRadius.inner, style: .continuous)
                                .fill(PeeGridTheme.elevatedSurface(for: colorScheme))
                        )
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.96))

                Button {
                    HapticFeedback.recordSuccess()
                    onRespond(true)
                } label: {
                    Text("Katıl")
                        .font(.subheadline.bold())
                        .foregroundStyle(PeeGridTheme.inkOnAccent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(
                            RoundedRectangle(cornerRadius: PeeGridRadius.inner, style: .continuous)
                                .fill(PeeGridTheme.accent)
                        )
                }
                .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.96))
            }
        }
        .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.m)
    }
}

private struct SignedOutSocialCard: View {
    let onSignIn: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: PeeGridSpacing.sm) {
            HStack(spacing: PeeGridSpacing.sm) {
                ZStack {
                    Circle()
                        .fill(PeeGridTheme.accent.opacity(colorScheme == .dark ? 0.18 : 0.22))
                        .frame(width: 44, height: 44)
                    Image(systemName: "person.2.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                }
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: PeeGridSpacing.xxs) {
                    Text("Arkadaş tabloları")
                        .font(.headline.bold())
                        .foregroundStyle(.primary)
                    Text("Arkadaş ekleyip ortak tablo açmak için e-posta ve şifre ile giriş yapabilirsin.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                HapticFeedback.selection()
                onSignIn()
            } label: {
                Text("Giriş yap / Kayıt ol")
                    .font(.subheadline.bold())
                    .foregroundStyle(PeeGridTheme.inkOnAccent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(
                        RoundedRectangle(cornerRadius: PeeGridRadius.control, style: .continuous)
                            .fill(PeeGridTheme.accent)
                    )
                    .contentShape(.rect)
            }
            .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.97))
            .padding(.top, PeeGridSpacing.xs)
        }
        .peeGridCard(cornerRadius: PeeGridRadius.card, padding: PeeGridSpacing.m)
    }
}
