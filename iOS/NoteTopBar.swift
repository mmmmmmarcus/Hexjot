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

struct NoteBarMenu: View {
    @EnvironmentObject private var model: NotesModel
    @ObservedObject var store: NoteStore
    @ObservedObject var sync: NoteCloudSyncManager
    let clear: (SpotterNote) -> Void
    let showSettings: () -> Void
    let showSearch: () -> Void
    let pickPhoto: () -> Void
    let pickFile: () -> Void
    let showHistory: () -> Void

    var body: some View {
        Menu("Note Options", systemImage: "ellipsis") {
            Section {
                Button("Add Photo…", systemImage: "photo", action: pickPhoto)
                Button("Add Image from Files…", systemImage: "folder", action: pickFile)
                Button("Find in Note", systemImage: "text.magnifyingglass", action: store.findInPage)
                Button("Search Notes", systemImage: "magnifyingglass", action: showSearch)
                Button(action: showSettings) {
                    Text("Settings")
                    if model.setup == .local {
                        Text("Saved on this device")
                    } else {
                        Text(sync.statusText)
                    }
                    Image(systemName: syncSymbol)
                }
            }
            if let note = store.selectedNote {
                Section {
                    Button("Recently Cleared…", systemImage: "clock.arrow.circlepath", action: showHistory)
                    Button("Clear Note…", systemImage: "eraser", role: .destructive) { clear(note) }
                        .disabled(!note.canClear)
                }
            }
        }
    }

    private var syncSymbol: String {
        sync.needsAttention ? "exclamationmark.icloud" : "gearshape"
    }
}
