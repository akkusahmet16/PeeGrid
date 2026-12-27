import PeeGridSync
import SwiftUI

struct TargetSelectionSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var showAuthSheet = false

    var body: some View {
        NavigationStack {
            List {
                Section("Her zaman aktif") {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(PeeGridTheme.accent)
                            .frame(width: 10, height: 10)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kişisel")
                                .font(.body.weight(.semibold))
                            Text(appState.isSignedIn ? "Hesabına ve bu cihaza kaydedilir." : "Bu cihazda saklanır, hesap gerekmez.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(PeeGridTheme.accent)
                    }
                }

                if appState.isSignedIn {
                    Section {
                        if appState.sharedGrids.isEmpty {
                            Text("Henüz ortak arkadaş tablon yok. Tablolar sekmesinden yeni bir tablo oluşturabilirsin.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(appState.sharedGrids) { grid in
                                Toggle(
                                    isOn: Binding(
                                        get: { grid.isSharingEnabled },
                                        set: { newValue in
                                            Task {
                                                await appState.setSharingEnabled(
                                                    membershipID: grid.myMembershipID,
                                                    enabled: newValue
                                                )
                                            }
                                        }
                                    )
                                ) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(grid.name)
                                            .font(.body.weight(.medium))
                                        Text("\(grid.memberCount) üye")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .tint(PeeGridTheme.accent)
                            }
                        }
                    } header: {
                        Text("Ortak arkadaş tabloları")
                    } footer: {
                        Text("Paylaşımı durdurduğunda eski paylaşımlar kalır. Kapalı dönemdeki kayıtlar tekrar açtığında geri gönderilmez.")
                    }
                } else {
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Arkadaşlarınla ortak tablo açmak için giriş yapabilirsin.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)

                            Button("Supabase ile giriş yap") {
                                showAuthSheet = true
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(PeeGridTheme.accent)
                            .foregroundStyle(PeeGridTheme.inkOnAccent)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Hedef tablolar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Tamam") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $showAuthSheet) {
                AuthSheet(appState: appState)
            }
        }
        .presentationDetents([.medium, .large])
    }
}
