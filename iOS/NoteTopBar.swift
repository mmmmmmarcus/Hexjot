import SwiftUI

/// Each marker stays in its page position as the note changes.
struct NoteMarkerStrip: View {
    let notes: [SpotterNote]
    let selectedID: UUID?
    let position: CGFloat
    let select: (SpotterNote) -> Void

    var body: some View {
        // A strip that fits takes only its own width, which is what lets the bar centre it; one that does not scrolls.
        ViewThatFits(in: .horizontal) {
            markers
            ScrollViewReader { proxy in
                ScrollView(.horizontal) { markers }
                    .scrollIndicators(.hidden)
                    .onAppear { if let selectedID { proxy.scrollTo(selectedID, anchor: .center) } }
                    .onChange(of: notes.map(\.id)) { reveal(with: proxy) }
                    .onChange(of: selectedID) { reveal(with: proxy) }
            }
        }
        .frame(height: NotesTheme.Size.markerHeight)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Notes")
    }

    private var markers: some View {
        HStack(spacing: 0) {
            ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                Button {
                    select(note)
                } label: {
                    NoteMarker(note: note, isSelected: note.id == selectedID,
                               emphasis: NoteSwitchMotion.emphasis(index: index, position: position))
                        .animation(.snappy(duration: 0.24), value: selectedID)
                        .frame(width: NotesTheme.Size.markerWidth, height: NotesTheme.Size.markerHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(note.label)
                .accessibilityAddTraits(note.id == selectedID ? .isSelected : [])
                .id(note.id)
            }
        }
    }

    private func reveal(with proxy: ScrollViewProxy) {
        guard let selectedID else { return }
        withAnimation { proxy.scrollTo(selectedID, anchor: .center) }
    }
}

/// What stands for a Note wherever one is shown small. Selection changes opacity only on an Emoji; a dot also grows, as the Mac's does.
struct NoteMarker: View {
    let note: SpotterNote
    let isSelected: Bool
    var emphasis: CGFloat = 1

    var body: some View {
        if let emoji = note.emoji {
            Text(emoji)
                .font(.system(size: NotesTheme.Size.markerEmoji))
                .opacity(NotesTheme.Opacity.markerDimmed + (1 - NotesTheme.Opacity.markerDimmed) * Double(emphasis))
                .fixedSize()
        } else {
            let size = NotesTheme.Size.markerDot + (NotesTheme.Size.markerDotSelected - NotesTheme.Size.markerDot) * emphasis
            Circle()
                .fill(Color(uiColor: NotesTheme.Colors.markerDot(note.tint, isSelected: isSelected)))
                .frame(width: size, height: size)
        }
    }
}


struct MobileNoteTools: View {
    let action: (Action) -> Void
    enum Action { case photo, file, find, search, settings }

    var body: some View {
        Button("Add Photo…", systemImage: "photo") { action(.photo) }
        Button("Add Image from Files…", systemImage: "folder") { action(.file) }
        Button("Find in Note", systemImage: "text.magnifyingglass") { action(.find) }
        Button("Search Notes", systemImage: "magnifyingglass") { action(.search) }
        Button("Settings", systemImage: "gearshape") { action(.settings) }
            .keyboardShortcut(",", modifiers: .command)
    }
}
