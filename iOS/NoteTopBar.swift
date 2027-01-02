import SwiftUI

/// Each marker stays in its page position as the note changes.
struct NoteMarkerStrip: View {
    let notes: [SpotterNote]
    let selectedID: UUID?
    let position: CGFloat
    let select: (SpotterNote) -> Void

    @Environment(\.layoutDirection) private var direction

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(notes.enumerated()), id: \.element.id) { index, note in
                Button {
                    select(note)
                } label: {
                    NoteMarker(note: note, isSelected: note.id == selectedID,
                               emphasis: NoteSwitchMotion.emphasis(index: index, position: position))
                        .animation(.snappy(duration: 0.24), value: selectedID)
                        .frame(minWidth: 0, idealWidth: NotesTheme.Size.markerWidth, maxWidth: .infinity)
                        .frame(height: NotesTheme.Size.markerHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(note.label)
                .accessibilityAddTraits(note.id == selectedID ? .isSelected : [])
            }
        }
        .frame(maxWidth: NotesTheme.Size.markerWidth * CGFloat(notes.count))
        .contentShape(Rectangle())
        .highPriorityGesture(
            DragGesture(minimumDistance: 4, coordinateSpace: .local)
                .onChanged { value in
                    guard let index = NoteSwitchMotion.markerIndex(
                        x: value.location.x, width: stripWidth, count: notes.count,
                        rightToLeft: direction == .rightToLeft
                    ), notes[index].id != selectedID else { return }

                    // Suppress the pager and marker animations only for this selection.
                    var transaction = Transaction(animation: nil)
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { select(notes[index]) }
                }
        )
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { stripWidth = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Notes")
    }

    @State private var stripWidth: CGFloat = 0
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
