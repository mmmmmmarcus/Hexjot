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

// A landscape phone and an iPad in a narrow window can both be Duo-sized.
enum NoteNavigationLayout {
    static let usesRightSidebar: Bool = {
        #if targetEnvironment(simulator)
        let model = ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]
        #else
        var info = utsname()
        uname(&info)
        let model = withUnsafeBytes(of: &info.machine) {
            String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self)
        }
        #endif
        return model == "iPhone19,4"
    }()
}

struct NoteNavigationButton: View {
    let symbol: String
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 32, height: 32)
                .glassEffect(.regular.interactive(), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }
}
