import PeeGridCore
import SwiftUI

struct GridsTabView: View {
    @Bindable var appState: AppState
    @AppStorage("peegrid.lastViewedGridKey") private var lastViewedGridKey = ""
    @Environment(\.colorScheme) private var colorScheme
    @State private var path: [String] = []
    @State private var didRestoreLastViewed = false

    private var personalKey: String {
        appState.store.personalGridKey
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

                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Arkadaş tabloları")
                            .font(.subheadline.weight(.semibold))
                        Text("Kişisel sürüm tamamlandıktan sonra Apple ile giriş, davet ve özel ortak tablolar burada yer alacak.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(PeeGridTheme.surface(for: colorScheme))
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(PeeGridTheme.background(for: colorScheme).ignoresSafeArea())
            .navigationTitle("Tablolar")
            .navigationDestination(for: String.self) { key in
                if key == personalKey {
                    GridDetailView(
                        title: "Kişisel",
                        snapshot: appState.snapshot
                    )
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
}
