import SwiftUI

@main
struct HexjotApp: App {
    @StateObject private var model = NotesModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            if model.setup == .onboarding {
                OnboardingView(finish: model.finishSetup)
            } else {
                NotesRootView(store: model.store, sync: model.sync)
                    .environmentObject(model)
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: model.activate()
            case .background: model.suspend()
            default: break
            }
        }
    }
}
