import PeeGridSync
import SwiftUI

struct FriendsView: View {
    @Bindable var appState: AppState
    @State private var usernameInput = ""
    @State private var requestError: String?
    @State private var requestSuccess: String?
    @State private var friendPendingRemoval: FriendshipRecord?
    @State private var userPendingBlock: FriendshipRecord?

    private var normalizedHandleInput: String {
        let trimmed = usernameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        return (trimmed.hasPrefix("@") ? String(trimmed.dropFirst()) : trimmed).lowercased()
    }

    private var canSendRequest: Bool {
        normalizedHandleInput.count >= 3
    }

    private var incoming: [FriendshipRecord] {
        appState.friendships.filter { $0.status == .pendingIncoming }
    }

    private var outgoing: [FriendshipRecord] {
        appState.friendships.filter { $0.status == .pendingOutgoing }
    }

    private var accepted: [FriendshipRecord] {
        appState.friendships.filter { $0.status == .accepted }
    }

    private var blocked: [FriendshipRecord] {
        appState.friendships.filter { $0.status == .blockedByMe }
    }

    private func sharedGrids(with friend: FriendshipRecord) -> [SharedGridSummary] {
        appState.sharedGrids.filter { friend.sharedGridIDs.contains($0.id) }
    }

    var body: some View {
        List {
            Section("Arkadaş ekle") {
                HStack(spacing: 8) {
                    TextField("Tam kullanıcı adı", text: $usernameInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.send)
                        .onSubmit {
                            if canSendRequest {
                                Task { await sendRequest() }
                            }
                        }
                    Button("İstek") {
                        Task { await sendRequest() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PeeGridTheme.accent)
                    .foregroundStyle(PeeGridTheme.inkOnAccent)
                    .disabled(!canSendRequest)
                }

                if let requestSuccess {
                    Label(requestSuccess, systemImage: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                if let requestError {
                    Text(requestError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let myUsername = appState.authSession?.username {
                    Text("Senin kullanıcı adın: @\(myUsername) · Arkadaşlık ve tablo üyeliği ayrı izinlerdir. Birini arkadaş eklemek kayıtlarını paylaşmaz.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Arkadaşlık ve tablo üyeliği ayrı izinlerdir. Birini arkadaş eklemek kayıtlarını paylaşmaz.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            if !incoming.isEmpty {
                Section("Gelen istekler") {
                    ForEach(incoming) { friend in
                        VStack(alignment: .leading, spacing: 8) {
                            Text("@\(friend.peerUsername)")
                                .font(.body.weight(.medium))
                                .lineLimit(1)
                            HStack(spacing: 10) {
                                Button("Reddet") {
                                    Task { await appState.respondFriendRequest(friendshipID: friend.id, accept: false) }
                                }
                                .buttonStyle(.bordered)
                                Button("Kabul") {
                                    Task { await appState.respondFriendRequest(friendshipID: friend.id, accept: true) }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(PeeGridTheme.accent)
                                .foregroundStyle(PeeGridTheme.inkOnAccent)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if !accepted.isEmpty {
                Section("Arkadaşlar") {
                    ForEach(accepted) { friend in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("@\(friend.peerUsername)")
                                    .font(.body.weight(.medium))
                                if !friend.sharedGridIDs.isEmpty {
                                    Text("\(friend.sharedGridIDs.count) ortak tablo")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Menu {
                                Button(role: .destructive) {
                                    friendPendingRemoval = friend
                                } label: {
                                    Label("Arkadaşlıktan çıkar", systemImage: "person.badge.minus")
                                }
                                Button(role: .destructive) {
                                    userPendingBlock = friend
                                } label: {
                                    Label("Engelle", systemImage: "hand.raised")
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if !outgoing.isEmpty {
                Section("Bekleyen istekler") {
                    ForEach(outgoing) { friend in
                        HStack {
                            Text("@\(friend.peerUsername)")
                            Spacer()
                            Text("Bekliyor")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            if !blocked.isEmpty {
                Section("Engellenenler") {
                    ForEach(blocked) { friend in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("@\(friend.peerUsername)")
                                    .lineLimit(1)
                                if !friend.sharedGridIDs.isEmpty {
                                    Text("\(friend.sharedGridIDs.count) ortak tablo")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if !friend.sharedGridIDs.isEmpty {
                                Button("Tablolar") {
                                    userPendingBlock = friend
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            Button("Engeli kaldır") {
                                Task { await appState.unblockUser(userID: friend.peerUserID) }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            }

            if incoming.isEmpty && accepted.isEmpty && outgoing.isEmpty && blocked.isEmpty {
                Section {
                    Text("Henüz arkadaşın yok. Yukarıdan tam kullanıcı adıyla istek gönderebilirsin.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Arkadaşlar")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable {
            await appState.refreshSocialState()
        }
        .task {
            await appState.refreshSocialState()
        }
        .confirmationDialog(
            "Arkadaşlıktan çıkarılsın mı?",
            isPresented: Binding(
                get: { friendPendingRemoval != nil },
                set: { if !$0 { friendPendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let friend = friendPendingRemoval {
                Button("Arkadaşlıktan çıkar", role: .destructive) {
                    Task { await appState.removeFriend(friendshipID: friend.id) }
                    friendPendingRemoval = nil
                }
            }
            Button("Vazgeç", role: .cancel) {
                friendPendingRemoval = nil
            }
        } message: {
            if let friend = friendPendingRemoval, !friend.sharedGridIDs.isEmpty {
                let names = sharedGrids(with: friend).map(\.name)
                if !names.isEmpty {
                    Text("@\(friend.peerUsername) ile ortak tabloların: \(names.joined(separator: ", ")). Arkadaşlıktan çıkarmak mevcut ortak üyelikleri değiştirmez.")
                } else {
                    Text("@\(friend.peerUsername) ile \(friend.sharedGridIDs.count) ortak tablon var. Arkadaşlıktan çıkarmak mevcut ortak üyelikleri değiştirmez.")
                }
            } else {
                Text("Mevcut ortak tablolar etkilenmez.")
            }
        }
        .sheet(item: $userPendingBlock) { friend in
            BlockUserSheet(
                appState: appState,
                friend: friend,
                sharedGrids: sharedGrids(with: friend),
                initiallyBlocked: friend.status == .blockedByMe
            )
        }
    }

    private func sendRequest() async {
        requestError = nil
        requestSuccess = nil
        let handle = normalizedHandleInput
        let result = await appState.sendFriendRequest(username: handle)
        switch result {
        case .success:
            requestSuccess = "@\(handle) kişisine arkadaşlık isteği gönderildi."
            usernameInput = ""
        case .failure(let error):
            requestSuccess = nil
            requestError = appState.localizedBackendError(error)
        }
    }
}

private struct BlockUserSheet: View {
    @Bindable var appState: AppState
    let friend: FriendshipRecord
    let sharedGrids: [SharedGridSummary]

    @Environment(\.dismiss) private var dismiss
    @State private var didBlock: Bool
    @State private var isBlocking = false
    @State private var peerMembershipByGridID: [UUID: UUID] = [:]
    @State private var loadingGridIDs: Set<UUID> = []
    @State private var resolvedGridIDs: Set<UUID> = []
    @State private var gridPendingAction: SharedGridSummary?
    @State private var actionError: String?

    init(
        appState: AppState,
        friend: FriendshipRecord,
        sharedGrids: [SharedGridSummary],
        initiallyBlocked: Bool = false
    ) {
        self.appState = appState
        self.friend = friend
        self.sharedGrids = sharedGrids
        _didBlock = State(initialValue: initiallyBlocked)
    }

    private var ownedSharedGrids: [SharedGridSummary] {
        sharedGrids.filter { $0.myRole == .owner }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if didBlock {
                        Label("@\(friend.peerUsername) engellendi.", systemImage: "checkmark.circle.fill")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.green)
                    } else {
                        Text("Yeni istekler durdurulur. Mevcut ortak tablo üyelikleri otomatik değişmez; aşağıdaki ortak tablolardan ayrılabilir veya sahipsen @\(friend.peerUsername) kişisini çıkarabilirsin.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)

                        Button(role: .destructive) {
                            Task { await performBlock() }
                        } label: {
                            HStack {
                                Text("@\(friend.peerUsername) kişisini engelle")
                                if isBlocking {
                                    Spacer()
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(isBlocking)
                    }
                } header: {
                    Text("Engelleme")
                }

                if !sharedGrids.isEmpty {
                    Section("Ortak tablolar") {
                        ForEach(sharedGrids) { grid in
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(grid.name)
                                        .font(.body.weight(.medium))
                                    Text(grid.myRole == .owner ? "Sahipsin" : "Üyesin")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if resolvedGridIDs.contains(grid.id) {
                                    Text("Tamamlandı")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.green)
                                } else if grid.myRole == .owner && loadingGridIDs.contains(grid.id) {
                                    ProgressView()
                                } else if grid.myRole == .owner && peerMembershipByGridID[grid.id] == nil {
                                    Button("Tekrar dene") {
                                        Task { await loadOwnedGridMembership(for: grid) }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                } else if grid.myRole == .owner {
                                    Button("@\(friend.peerUsername) kişisini çıkar", role: .destructive) {
                                        gridPendingAction = grid
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                } else {
                                    Button("Tablodan ayrıl", role: .destructive) {
                                        gridPendingAction = grid
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }

                if let actionError {
                    Section {
                        Text(actionError)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Kullanıcıyı engelle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(didBlock ? "Tamam" : "Kapat") {
                        dismiss()
                    }
                }
            }
            .task {
                await loadOwnedGridMemberships()
            }
            .confirmationDialog(
                gridPendingAction?.myRole == .owner ? "Üyeyi çıkar" : "Tablodan ayrıl",
                isPresented: Binding(
                    get: { gridPendingAction != nil },
                    set: { if !$0 { gridPendingAction = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let grid = gridPendingAction {
                    Button(
                        grid.myRole == .owner ? "@\(friend.peerUsername) kişisini çıkar" : "Ayrıl",
                        role: .destructive
                    ) {
                        Task { await performMembershipAction(for: grid) }
                        gridPendingAction = nil
                    }
                }
                Button("Vazgeç", role: .cancel) {
                    gridPendingAction = nil
                }
            } message: {
                if gridPendingAction?.myRole == .owner {
                    Text("Adı ve kayıt tarihleri silinecek. Doldurduğu dakikalar tabloda kalacak. Bu işlem geri alınamaz.")
                } else {
                    Text("Adın ve kayıt tarihlerin silinecek. Doldurduğun dakikalar tabloda kalacak. Bu işlem geri alınamaz.")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func loadOwnedGridMemberships() async {
        for grid in ownedSharedGrids {
            await loadOwnedGridMembership(for: grid)
        }
    }

    private func loadOwnedGridMembership(for grid: SharedGridSummary) async {
        loadingGridIDs.insert(grid.id)
        defer { loadingGridIDs.remove(grid.id) }
        if let detail = await appState.loadSharedGridDetail(gridID: grid.id),
           let member = detail.members.first(where: { $0.userID == friend.peerUserID }) {
            peerMembershipByGridID[grid.id] = member.membershipID
        }
    }

    private func performBlock() async {
        actionError = nil
        isBlocking = true
        defer { isBlocking = false }
        await appState.blockUser(userID: friend.peerUserID)
        didBlock = appState.friendships.contains {
            $0.peerUserID == friend.peerUserID && $0.status == .blockedByMe
        }
        if didBlock && sharedGrids.isEmpty {
            dismiss()
        }
    }

    private func performMembershipAction(for grid: SharedGridSummary) async {
        actionError = nil
        let membershipID: UUID?
        if grid.myRole == .owner {
            membershipID = peerMembershipByGridID[grid.id]
        } else {
            membershipID = grid.myMembershipID
        }
        guard let targetMembershipID = membershipID else {
            actionError = "Üyelik bilgisi alınamadı. Lütfen tekrar dene."
            return
        }
        let result = await appState.leaveOrRemoveMembership(membershipID: targetMembershipID, gridID: grid.id)
        switch result {
        case .success:
            resolvedGridIDs.insert(grid.id)
        case .failure(let error):
            actionError = appState.localizedBackendError(error)
        }
    }
}
