import SwiftUI

/// Each marker stays in its page position as the note changes.
struct NoteMarkerStrip: View {
    let notes: [SpotterNote]
    let selectedID: UUID?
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
            ForEach(notes) { note in
                Button {
                    select(note)
                } label: {
                    NoteMarker(note: note, isSelected: note.id == selectedID)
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

    var body: some View {
        if let emoji = note.emoji {
            Text(emoji)
                .font(.system(size: NotesTheme.Size.markerEmoji))
                .opacity(isSelected ? 1 : NotesTheme.Opacity.markerDimmed)
                .fixedSize()
        } else {
            let size = isSelected ? NotesTheme.Size.markerDotSelected : NotesTheme.Size.markerDot
            Circle()
                .fill(Color(uiColor: NotesTheme.Colors.markerDot(note.tint, isSelected: isSelected)))
                .frame(width: size, height: size)
        }
    }
}


struct NoteOptionsPanel: View {
    @ObservedObject var store: NoteStore
    let clear: (SpotterNote) -> Void
    let history: () -> Void
    let tools: MobileNoteTools
    @Environment(\.dismiss) private var dismiss
    @State private var pickingEmoji = false
    @State private var adjustingTransparency = false

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let note = store.selectedNote {
                HStack(spacing: 8) {
                    Button { pickingEmoji = true } label: {
                        Group {
                            if let emoji = note.emoji {
                                // Center the emoji ink within the 20-point font’s line box.
                                Text(emoji).offset(y: 1)
                            } else {
                                Image(systemName: "face.smiling")
                            }
                        }
                        .font(.system(size: 20))
                        .frame(width: 44, height: 44)
                        .background(.black.opacity(0.12), in: Circle())
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(note.emoji == nil ? "Add Emoji" : "Change Emoji")
                    .popover(isPresented: $pickingEmoji, arrowEdge: .bottom) {
                        EmojiPicker(selected: note.emoji) { choice in
                            store.setEmoji(choice, for: note.id)
                            pickingEmoji = false
                        }
                    }
                    .onChange(of: note.id) { pickingEmoji = false }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(note.displayTitle).font(.system(size: 15, weight: .bold))
                        TimelineView(.periodic(from: .now, by: 60)) { context in
                            if context.date.timeIntervalSince(note.updatedAt) < 60 {
                                Text("Updated just now")
                            } else {
                                let relative = RelativeDateTimeFormatter().localizedString(
                                    for: note.updatedAt, relativeTo: context.date)
                                Text("Updated \(relative)")
                            }
                        }
                        .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }
            }
            NoteAppearancePanel(store: store).frame(maxWidth: .infinity)
            if store.backgroundStyle == .plain {
                DisclosureGroup("Transparency", isExpanded: $adjustingTransparency) {
                    HStack {
                        Slider(value: Binding(get: { store.windowTransparency },
                                              set: { store.setWindowTransparency($0) }), in: 0...0.95, step: 0.01)
                            .accessibilityLabel("Transparency")
                        Text(store.windowTransparency, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit()
                    }
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
            }
            VStack(spacing: 8) {
                actionRow("Clear Note", icon: "eraser.fill") {
                    if let note = store.selectedNote { clear(note) }
                }
                .disabled(store.selectedNote?.canClear != true)
                actionRow("View history…", icon: "clock.arrow.circlepath", action: history)
            }
            HStack {
                tools
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.glass)
            .controlSize(.large)
            .frame(maxWidth: .infinity)
        }
        .font(.subheadline)
        .padding(16).padding(.top, 8)
        .frame(maxWidth: 400)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func actionRow(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button {
            dismiss()
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).frame(width: 16)
                Text(title).fontWeight(.semibold)
                Spacer()
            }
            .padding(.horizontal, 8)
            .frame(minHeight: 44)
            .background(.primary.opacity(0.09), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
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
