import SwiftUI

struct RootTabView: View {
    @Bindable var appState: AppState
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedTab: Tab = .home

    enum Tab: Hashable {
        case home
        case grids
        case profile
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            HomeView(appState: appState)
                .tabItem {
                    Label("Ana Ekran", systemImage: "drop.fill")
                }
                .tag(Tab.home)

            GridsTabView(appState: appState)
                .tabItem {
                    Label("Tablolar", systemImage: "square.grid.3x3.fill")
                }
                .tag(Tab.grids)

            ProfileTabView(appState: appState)
                .tabItem {
                    Label("Profil", systemImage: "person.fill")
                }
                .tag(Tab.profile)
        }
        .tint(PeeGridTheme.tabTint(for: colorScheme))
        .sensoryFeedback(.selection, trigger: selectedTab)
        .sheet(item: $appState.activeCelebration) { code in
            CelebrationSheet(code: code, isShared: false) {
                appState.dismissCelebration()
            }
            .interactiveDismissDisabled()
        }
        .alert(
            "Bir sorun oluştu",
            isPresented: Binding(
                get: { appState.errorMessage != nil },
                set: { if !$0 { appState.dismissError() } }
            )
        ) {
            Button("Tamam", role: .cancel) {
                appState.dismissError()
            }
        } message: {
            Text(appState.errorMessage ?? "")
        }
    }
}
