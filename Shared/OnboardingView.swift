import SwiftUI

struct ReplayOnboardingButton: View {
    @ObservedObject var store: NoteStore
    let showNote: () -> Void
    @State private var full = false

    var body: some View {
        Button {
            if store.replayWelcome() { showNote() } else { full = true }
        } label: {
            if store.welcomeNote == nil {
                Text("Restore welcome note")
            } else {
                Text("Open welcome note")
            }
        }
        .font(.footnote)
        .buttonStyle(.borderless)
        .accessibilityIdentifier("settings.replayOnboarding")
        .alert("All six notes are in use", isPresented: $full) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Clear a note before restoring the welcome note.")
        }
    }
}
