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
                    ProgressView()
                        .tint(PeeGridTheme.accent)
                }
            }
            .task {
                guard appState == nil, initializationError == nil else { return }
                do {
                    let container = try LocalPeeStore.makePersistentContainer()
                    let userID = LocalPeeStore.resolveLocalUserID()
                    let store = LocalPeeStore(modelContainer: container, localUserID: userID)
                    let state = AppState(store: store)
                    state.load()
                    appState = state
                } catch {
                    initializationError = error.localizedDescription
                }
            }
        }
    }
}
