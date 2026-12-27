import PeeGridSync
import SwiftUI

struct GridSettingsSheet: View {
    @Bindable var appState: AppState
    let summary: SharedGridSummary
    let members: [SharedGridMember]
    let onLeftOrDeleted: () -> Void
    let onUpdated: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var sharingEnabled: Bool
    @State private var isUpdatingSharing = false
    @State private var confirmedSharingEnabled: Bool
    @State private var showLeaveConfirm = false
    @State private var showDeleteConfirm = false
    @State private var memberToRemove: SharedGridMember?
    @State private var memberForOwnership: SharedGridMember?
    @State private var invitedUserIDs: Set<UUID> = []
    @State private var errorText: String?

    init(
        appState: AppState,
        summary: SharedGridSummary,
        members: [SharedGridMember],
        onLeftOrDeleted: @escaping () -> Void,
        onUpdated: @escaping () -> Void
    ) {
        self.appState = appState
        self.summary = summary
        self.members = members
        self.onLeftOrDeleted = onLeftOrDeleted
        self.onUpdated = onUpdated
        _sharingEnabled = State(initialValue: summary.isSharingEnabled)
        _confirmedSharingEnabled = State(initialValue: summary.isSharingEnabled)
    }

    private var isOwner: Bool {
        summary.myRole == .owner
    }

    private var otherMembers: [SharedGridMember] {
        members.filter { $0.userID != appState.authSession?.userID }
    }

    private var pendingTransfer: OwnershipTransferRecord? {
        appState.pendingOwnershipTransfers.first { $0.gridID == summary.id }
    }

    private var invitableFriends: [FriendshipRecord] {
        let memberIDs = Set(members.map(\.userID))
        return appState.friendships.filter { $0.status == .accepted && !memberIDs.contains($0.peerUserID) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Bu tabloya otomatik paylaşım", isOn: $sharingEnabled)
                        .tint(PeeGridTheme.accent)
                        .disabled(isUpdatingSharing)
                        .onChange(of: sharingEnabled) { _, newValue in
                            guard newValue != confirmedSharingEnabled else { return }
                            isUpdatingSharing = true
                            Task {
                                let ok = await appState.setSharingEnabled(
                                    membershipID: summary.myMembershipID,
                                    enabled: newValue
                                )
                                isUpdatingSharing = false
                                if ok {
                                    confirmedSharingEnabled = newValue
                                    onUpdated()
                                } else {
                                    sharingEnabled = confirmedSharingEnabled
                                }
                            }
                        }
                } footer: {
                    Text("Paylaşımı durdurduğunda eski paylaşımlar kalır. Kapalı dönemdeki kayıtlar tekrar açtığında geri gönderilmez.")
                }

                Section("Üyeler (\(members.isEmpty ? summary.memberCount : members.count))") {
                    ForEach(members) { member in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("@\(member.username)")
                                    .font(.body.weight(.medium))
                                if member.role == .owner {
                                    Text("Sahip")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            if isOwner && member.userID != appState.authSession?.userID {
                                Menu {
                                    Button("Sahipliği devret") {
                                        memberForOwnership = member
                                    }
                                    Button("Tablodan çıkar", role: .destructive) {
                                        memberToRemove = member
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if let transfer = pendingTransfer {
                    if transfer.fromUserID == appState.authSession?.userID {
                        Section("Bekleyen sahiplik devri") {
                            Text("@\(transfer.toUsername) onayı bekleniyor. Kabul edene kadar tablo sahipliği sende kalır.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button("Devir isteğini iptal et", role: .destructive) {
                                Task {
                                    let result = await appState.cancelOwnershipTransfer(transferID: transfer.id)
                                    if case .failure(let error) = result {
                                        errorText = appState.localizedBackendError(error)
                                    } else {
                                        onUpdated()
                                    }
                                }
                            }
                        }
                    } else if transfer.toUserID == appState.authSession?.userID {
                        Section("Sahiplik devri isteği") {
                            Text("@\(transfer.fromUsername) sahipliği sana devretmek istiyor.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Button("Reddet") {
                                    Task {
                                        let result = await appState.respondOwnershipTransfer(transferID: transfer.id, accept: false)
                                        if case .failure(let error) = result {
                                            errorText = appState.localizedBackendError(error)
                                        } else {
                                            onUpdated()
                                        }
                                    }
                                }
                                .buttonStyle(.bordered)

                                Button("Kabul et") {
                                    Task {
                                        let result = await appState.respondOwnershipTransfer(transferID: transfer.id, accept: true)
                                        if case .failure(let error) = result {
                                            errorText = appState.localizedBackendError(error)
                                        } else {
                                            onUpdated()
                                        }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(PeeGridTheme.accent)
                                .foregroundStyle(PeeGridTheme.inkOnAccent)
                            }
                        }
                    }
                }

                if isOwner && !invitableFriends.isEmpty {
                    Section("Arkadaş davet et") {
                        ForEach(invitableFriends) { friend in
                            HStack {
                                Text("@\(friend.peerUsername)")
                                Spacer()
                                Button(invitedUserIDs.contains(friend.peerUserID) ? "Davet edildi" : "Davet et") {
                                    Task {
                                        let result = await appState.inviteFriend(gridID: summary.id, inviteeID: friend.peerUserID)
                                        switch result {
                                        case .success:
                                            invitedUserIDs.insert(friend.peerUserID)
                                        case .failure(let error):
                                            errorText = appState.localizedBackendError(error)
                                        }
                                    }
                                }
                                .buttonStyle(.bordered)
                                .disabled(invitedUserIDs.contains(friend.peerUserID))
                            }
                        }
                    }
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }

                Section {
                    if isOwner && otherMembers.isEmpty {
                        Button("Tabloyu sil", role: .destructive) {
                            showDeleteConfirm = true
                        }
                    } else if isOwner && !otherMembers.isEmpty {
                        Text("Ayrılmadan önce sahipliği başka bir üyeye devretmelisin.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Button("Tablodan ayrıl", role: .destructive) {
                            showLeaveConfirm = true
                        }
                    }
                }
            }
            .navigationTitle(summary.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Kapat") {
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Tablodan ayrıl", isPresented: $showLeaveConfirm, titleVisibility: .visible) {
                Button("Ayrıl", role: .destructive) {
                    Task {
                        let result = await appState.leaveOrRemoveMembership(membershipID: summary.myMembershipID, gridID: summary.id)
                        switch result {
                        case .success:
                            dismiss()
                            onLeftOrDeleted()
                        case .failure(let error):
                            errorText = appState.localizedBackendError(error)
                        }
                    }
                }
                Button("Vazgeç", role: .cancel) {}
            } message: {
                Text("Adın ve kayıt tarihlerin silinecek. Doldurduğun dakikalar tabloda kalacak. Bu işlem geri alınamaz.")
            }
            .confirmationDialog("Tabloyu sil", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Kalıcı olarak sil", role: .destructive) {
                    Task {
                        let result = await appState.deleteGridAsSoleOwner(gridID: summary.id)
                        switch result {
                        case .success:
                            dismiss()
                            onLeftOrDeleted()
                        case .failure(let error):
                            errorText = appState.localizedBackendError(error)
                        }
                    }
                }
                Button("Vazgeç", role: .cancel) {}
            } message: {
                Text("Bu tabloyu son üye olarak siliyorsun. Kişisel kayıtların korunur.")
            }
            .confirmationDialog(
                "Üyeyi çıkar",
                isPresented: Binding(
                    get: { memberToRemove != nil },
                    set: { if !$0 { memberToRemove = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = memberToRemove {
                    Button("@\(target.username) kişisini çıkar", role: .destructive) {
                        Task {
                            let result = await appState.leaveOrRemoveMembership(membershipID: target.membershipID, gridID: summary.id)
                            if case .failure(let error) = result {
                                errorText = appState.localizedBackendError(error)
                            } else {
                                onUpdated()
                            }
                        }
                        memberToRemove = nil
                    }
                }
                Button("Vazgeç", role: .cancel) { memberToRemove = nil }
            } message: {
                Text("Adı ve kayıt tarihleri silinecek. Doldurduğu dakikalar tabloda kalacak. Bu işlem geri alınamaz.")
            }
            .confirmationDialog(
                "Sahipliği devret",
                isPresented: Binding(
                    get: { memberForOwnership != nil },
                    set: { if !$0 { memberForOwnership = nil } }
                ),
                titleVisibility: .visible
            ) {
                if let target = memberForOwnership {
                    Button("Devir isteği gönder") {
                        Task {
                            let result = await appState.requestOwnershipTransfer(gridID: summary.id, newOwnerUserID: target.userID)
                            if case .failure(let error) = result {
                                errorText = appState.localizedBackendError(error)
                            } else {
                                onUpdated()
                            }
                        }
                        memberForOwnership = nil
                    }
                }
                Button("Vazgeç", role: .cancel) { memberForOwnership = nil }
            } message: {
                if let target = memberForOwnership {
                    Text("@\(target.username) kabul edene kadar tablo sahipliği sende kalır.")
                }
            }
        }
    }
}
