import SwiftUI

/// The top of every Note: a square Emoji tile and a title field, each stored apart from the body.
///
/// Hovering anywhere around the two shows their outlines: a square behind the Emoji and a
/// rectangle behind the title, both a faint shade of the text colour. Clicking the tile opens the
/// Emoji menu; clicking the title edits it. Return in the title moves to the body.
struct NoteTitleHeader: View {
    let noteID: UUID
    let emoji: String?
    let title: String
    let setEmoji: (String?) -> Void
    let setTitle: (String) -> Void
    let moveToBody: () -> Void

    @State private var isHovering = false
    @State private var isPickingEmoji = false
    @FocusState private var isTitleFocused: Bool

    var body: some View {
        HStack(spacing: NoteTitleHeaderMetrics.gap) {
            emojiTile
            titleField
        }
        // The hover area reaches a little past both boxes, so the outlines appear on approach.
        .padding(NoteTitleHeaderMetrics.hoverMargin)
        .contentShape(Rectangle())
        #if os(macOS)
        .onHover { isHovering = $0 }
        #endif
        .animation(.easeOut(duration: 0.12), value: showsOutlines)
        .onChange(of: noteID) { _, _ in isPickingEmoji = false }
    }

    private var showsOutlines: Bool { isHovering || isTitleFocused || isPickingEmoji }

    private var emojiTile: some View {
        Button { isPickingEmoji = true } label: {
            ZStack {
                RoundedRectangle(cornerRadius: NoteTitleHeaderMetrics.radius, style: .continuous)
                    .fill(emoji == nil || showsOutlines ? NoteTitleHeaderMetrics.outline : .clear)
                if let emoji {
                    Text(emoji)
                        .font(.system(size: NoteTitleHeaderMetrics.side * 0.6))
                } else {
                    Image(systemName: "face.smiling")
                        .font(.system(size: NoteTitleHeaderMetrics.side * 0.42))
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(width: NoteTitleHeaderMetrics.side, height: NoteTitleHeaderMetrics.side)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help(emoji == nil ? "Add Emoji" : "Change Emoji")
        .accessibilityLabel(emoji.map { "Emoji \($0)" } ?? "Add Emoji")
        .popover(isPresented: $isPickingEmoji, arrowEdge: .bottom) {
            EmojiPicker(selected: emoji) { choice in
                setEmoji(choice)
                isPickingEmoji = false
            }
            #if os(iOS)
            .presentationCompactAdaptation(.popover)
            #endif
        }
    }

    private var titleField: some View {
        TextField("Title", text: Binding(get: { title }, set: { setTitle($0) }))
            .textFieldStyle(.plain)
            .font(NoteTitleHeaderMetrics.titleFont)
            .lineLimit(1)
            .focused($isTitleFocused)
            .onSubmit(moveToBody)
            .padding(.horizontal, NoteTitleHeaderMetrics.titleInset)
            .frame(height: NoteTitleHeaderMetrics.side)
            .background(
                // The padding around the text is part of the box, so a click there edits the title too.
                RoundedRectangle(cornerRadius: NoteTitleHeaderMetrics.radius, style: .continuous)
                    .fill(showsOutlines ? NoteTitleHeaderMetrics.outline : Color.primary.opacity(0.0001))
                    .onTapGesture { isTitleFocused = true })
    }
}

enum NoteTitleHeaderMetrics {
    /// The Emoji tile's side, which is also the title box's height.
    static let side: CGFloat = 44
    static let gap: CGFloat = 6
    static let radius: CGFloat = 8
    static let titleInset: CGFloat = 8
    static let hoverMargin: CGFloat = 6
    /// A faint shade of the text colour: near-black on a light page, near-white on a dark one.
    static let outline = Color.primary.opacity(0.07)

    static var titleFont: Font {
        #if os(macOS)
        .system(size: 26, weight: .bold)
        #else
        .title.bold()
        #endif
    }
}

/// A page can be reused without removing its place in the strip.
extension View {
    func clearNoteAlert(_ note: Binding<SpotterNote?>, store: NoteStore) -> some View {
        alert("Clear Note?", isPresented: Binding(
            get: { note.wrappedValue != nil },
            set: { if !$0 { note.wrappedValue = nil } }
        ), presenting: note.wrappedValue) { page in
            Button("Cancel", role: .cancel) {}
            Button("Clear", role: .destructive) { store.clear(page.id) }
        } message: { page in
            Text("The title, text and images of “\(page.label)” will be cleared on all synced devices. The emoji and color will stay. A copy will remain in local history for 60 days.")
        }
    }
}
