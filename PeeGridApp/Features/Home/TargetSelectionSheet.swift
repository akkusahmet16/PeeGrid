import SwiftUI

struct TargetSelectionSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(PeeGridTheme.accent)
                            .frame(width: 10, height: 10)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Kişisel")
                                .font(.body.weight(.semibold))
                            Text("Bu cihazda saklanır, her zaman aktif.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Image(systemName: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(PeeGridTheme.accent)
                    }
                } header: {
                    Text("Aktif hedef")
                }

                Section {
                    Text("Ortak arkadaş tabloları, Apple ile giriş ve davet akışı eklendiğinde burada görünür. Şimdilik yalnızca kişisel tablon kayıt alır.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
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
        }
        .presentationDetents([.medium])
    }
}
