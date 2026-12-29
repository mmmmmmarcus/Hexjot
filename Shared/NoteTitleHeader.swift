import SwiftUI

#if os(iOS)
struct NoteTitleHeader: View {
    let title: String
    let setTitle: (String) -> Void
    let moveToBody: () -> Void
    @FocusState.Binding var focused: Bool

    var body: some View {
        TextField("Title", text: Binding(get: { title }, set: { setTitle($0) }))
            .textFieldStyle(.plain)
            .font(.system(size: 24, weight: .bold))
            .focused($focused)
            .onSubmit(moveToBody)
            .onKeyPress(.downArrow) {
                moveToBody()
                return .handled
            }
            .frame(minHeight: 44)
    }
}
#endif

/// A page can be reused without removing its place in the strip.
extension View {
    func clearNoteAlert(_ note: Binding<SpotterNote?>, store: NoteStore) -> some View {
        alert("Clear Note?", isPresented: Binding(
            get: { note.wrappedValue != nil },
            set: { if !$0 { note.wrappedValue = nil } }
        ), presenting: note.wrappedValue) { page in
            Button("Cancel", role: .cancel) {}
            Button("Clear Note", role: .destructive) { store.clear(page.id) }
        } message: { page in
            Text("The title, text and images of “\(page.label)” will be cleared on all synced devices. The emoji and color will stay. A copy will remain in version history for 60 days.")
        }
    }
}
