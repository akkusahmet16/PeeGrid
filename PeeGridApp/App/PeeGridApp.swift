import PeeGridSync
import SwiftData
import SwiftUI

@main
struct PeeGridApp: App {
    @State private var appState: AppState?
    @State private var initializationError: String?

    var body: some Scene {
        WindowGroup {
            Group {
                if let appState {
                    RootTabView(appState: appState)
                } else if let initializationError {
                    ContentUnavailableView(
                        "Yerel depo açılamadı",
                        systemImage: "exclamationmark.triangle",
                        description: Text(initializationError)
                    )
                } else {
                    LaunchLoadingView()
                }
            }
            .task {
                guard appState == nil, initializationError == nil else { return }
                do {
                    let container = try LocalPeeStore.makePersistentContainer()
                    let anonymousUserID = LocalPeeStore.resolveLocalUserID()
                    let store = LocalPeeStore(modelContainer: container, localUserID: anonymousUserID)

                    let backend: (any PeeGridBackendClient)?
                    if let config = SupabaseConfiguration.fromBundle() {
                        backend = SupabaseHTTPClient(
                            configuration: config,
                            sessionStorage: KeychainSessionStorage()
                        )
                    } else {
                        backend = nil
                    }

                    let state = AppState(
                        store: store,
                        backend: backend,
                        anonymousUserID: anonymousUserID
                    )
                    // Resolve active owner BEFORE exposing logging controls so fast taps never strand logs.
                    await state.resolveInitialOwnerAndLoad()
                    appState = state
                    await state.refreshAfterLaunch()
                } catch {
                    initializationError = error.localizedDescription
                }
            }
        }
    }
}

private struct LaunchLoadingView: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            PeeGridTheme.background(for: colorScheme)
                .ignoresSafeArea()
            ProgressView()
                .tint(PeeGridTheme.accentText(for: colorScheme))
        }
    }
}
