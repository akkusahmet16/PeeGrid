import PeeGridSync
import SwiftUI

struct TargetSelectionSheet: View {
    @Bindable var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var showAuthSheet = false
    @State private var toggleFeedbackCount = 0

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
                            .foregroundStyle(PeeGridTheme.accentText(for: colorScheme))
                    }
                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                }

                if appState.isSignedIn {
                    Section {
                        if appState.sharedGrids.isEmpty {
                            Text("Henüz ortak arkadaş tablon yok. Tablolar sekmesinden yeni bir tablo oluşturabilirsin.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                        } else {
                            ForEach(appState.sharedGrids) { grid in
                                Toggle(
                                    isOn: Binding(
                                        get: { grid.isSharingEnabled },
                                        set: { newValue in
                                            toggleFeedbackCount += 1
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
                                .listRowBackground(PeeGridTheme.surface(for: colorScheme))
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

                            Button {
                                showAuthSheet = true
                            } label: {
                                Text("Supabase ile giriş yap")
                                    .font(.subheadline.bold())
                                    .foregroundStyle(PeeGridTheme.inkOnAccent)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(
                                        RoundedRectangle(cornerRadius: PeeGridRadius.inner, style: .continuous)
                                            .fill(PeeGridTheme.accent)
                                    )
                            }
                            .buttonStyle(TactileScaleButtonStyle(pressedScale: 0.97))
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(PeeGridTheme.background(for: colorScheme))
            .sensoryFeedback(.selection, trigger: toggleFeedbackCount)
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
