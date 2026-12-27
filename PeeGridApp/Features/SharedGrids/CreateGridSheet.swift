import PeeGridSync
import SwiftUI

struct CreateGridSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var selectedInviteeIDs: Set<UUID> = []
    @State private var errorText: String?
    @State private var isCreating = false

    private var acceptedFriends: [FriendshipRecord] {
        appState.friendships.filter { $0.status == .accepted }
    }

    private var canCreate: Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= 1 && trimmed.count <= 40 && !isCreating
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Tablo adı") {
                    TextField("Örn. Sabahçılar", text: $name)
                }

                Section {
                    if acceptedFriends.isEmpty {
                        Text("Henüz kabul edilmiş arkadaşın yok. Tabloyu şimdi açıp daha sonra davet edebilirsin.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(acceptedFriends) { friend in
                            let isSelected = selectedInviteeIDs.contains(friend.peerUserID)
                            Button {
                                if isSelected {
                                    selectedInviteeIDs.remove(friend.peerUserID)
                                } else {
                                    selectedInviteeIDs.insert(friend.peerUserID)
                                }
                            } label: {
                                HStack {
                                    Text("@\(friend.peerUsername)")
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if isSelected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(PeeGridTheme.accent)
                                    } else {
                                        Image(systemName: "circle")
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                } header: {
                    Text("Arkadaş davet et")
                } footer: {
                    Text("Oyun modu yoktur. Günlük (1.440) ve haftalık (10.080) hedefler birlikte izlenir. Yeni üyeler tablonun mevcut geçmişini görebilir.")
                }

                if let errorText {
                    Section {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Yeni tablo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Vazgeç") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Oluştur") {
                        Task { await create() }
                    }
                    .fontWeight(.semibold)
                    .disabled(!canCreate)
                }
            }
        }
    }

    private func create() async {
        errorText = nil
        isCreating = true
        defer { isCreating = false }

        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let result = await appState.createGrid(name: trimmed, inviteeIDs: Array(selectedInviteeIDs))
        switch result {
        case .success:
            dismiss()
        case .failure(let error):
            errorText = appState.localizedBackendError(error)
        }
    }
}
