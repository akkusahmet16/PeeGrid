import PeeGridSync
import SwiftUI

struct FriendsView: View {
    @Bindable var appState: AppState
    @State private var usernameInput = ""
    @State private var requestError: String?
    @State private var friendPendingRemoval: FriendshipRecord?
    @State private var userPendingBlock: FriendshipRecord?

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

    var body: some View {
        List {
            Section("Arkadaş ekle") {
                HStack(spacing: 8) {
                    TextField("Tam kullanıcı adı", text: $usernameInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("İstek") {
                        Task { await sendRequest() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(PeeGridTheme.accent)
                    .foregroundStyle(PeeGridTheme.inkOnAccent)
                    .disabled(usernameInput.trimmingCharacters(in: .whitespacesAndNewlines).count < 3)
                }

                if let requestError {
                    Text(requestError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                Text("Arkadaşlık ve tablo üyeliği ayrı izinlerdir. Birini arkadaş eklemek kayıtlarını paylaşmaz.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if !incoming.isEmpty {
                Section("Gelen istekler") {
                    ForEach(incoming) { friend in
                        HStack {
                            Text("@\(friend.peerUsername)")
                                .font(.body.weight(.medium))
                            Spacer()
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
                        HStack {
                            Text("@\(friend.peerUsername)")
                            Spacer()
                            Button("Engeli kaldır") {
                                Task { await appState.unblockUser(userID: friend.peerUserID) }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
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
                Text("@\(friend.peerUsername) ile \(friend.sharedGridIDs.count) ortak tablon var. Arkadaşlıktan çıkarmak mevcut ortak üyelikleri değiştirmez.")
            } else {
                Text("Mevcut ortak tablolar etkilenmez.")
            }
        }
        .confirmationDialog(
            "Kullanıcı engellensin mi?",
            isPresented: Binding(
                get: { userPendingBlock != nil },
                set: { if !$0 { userPendingBlock = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let friend = userPendingBlock {
                Button("Engelle", role: .destructive) {
                    Task { await appState.blockUser(userID: friend.peerUserID) }
                    userPendingBlock = nil
                }
            }
            Button("Vazgeç", role: .cancel) {
                userPendingBlock = nil
            }
        } message: {
            Text("Yeni istekler durdurulur. Mevcut ortak tablolardan ayrılmak veya sahipsen çıkarmak için ilgili tablo ayarlarını kullanabilirsin.")
        }
    }

    private func sendRequest() async {
        requestError = nil
        let handle = usernameInput.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let result = await appState.sendFriendRequest(username: handle)
        switch result {
        case .success:
            usernameInput = ""
        case .failure(let error):
            requestError = appState.localizedBackendError(error)
        }
    }
}
