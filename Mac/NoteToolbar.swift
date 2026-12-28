import SwiftUI

struct NoteOptionsPanel: View {
    @ObservedObject var store: NoteStore
    let history: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pickingEmoji = false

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
            NoteAppearancePanel(store: store)
            VStack(spacing: 8) {
                actionRow("Clear Note", icon: "eraser.fill") {
                    if let id = store.selectedID { store.clear(id) }
                }
                .disabled(store.selectedNote?.canClear != true)
                actionRow("View history…", icon: "clock.arrow.circlepath", action: history)
            }
        }
        .font(.system(size: 13))
        .padding(16)
        .frame(width: 320)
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
            .frame(height: 32)
            .background(.primary.opacity(0.09), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct NotePagination: View {
    let notes: [SpotterNote]
    let selectedID: UUID?
    let select: (SpotterNote) -> Void

    var body: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Spacing.xs) {
                        ForEach(notes) { note in
                            Button { select(note) } label: {
                                marker(for: note, isSelected: note.id == selectedID)
                                    .frame(width: Theme.Size.noteEmojiMarker, height: Theme.Size.noteEmojiMarker)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .focusable(false)
                            .help(note.label)
                            .accessibilityLabel(note.label)
                            .accessibilityAddTraits(note.id == selectedID ? .isSelected : [])
                            .id(note.id)
                        }
                    }
                    .frame(minWidth: geometry.size.width)
                }
                .scrollIndicators(.hidden)
                .onAppear { if let selectedID { proxy.scrollTo(selectedID, anchor: .center) } }
                .onChange(of: notes.map(\.id)) {
                    if let selectedID { proxy.scrollTo(selectedID, anchor: .center) }
                }
                .onChange(of: selectedID) {
                    if let selectedID { proxy.scrollTo(selectedID, anchor: .center) }
                }
            }
        }
        .frame(height: Theme.Size.noteEmojiMarker)
    }

    @ViewBuilder
    private func marker(for note: SpotterNote, isSelected: Bool) -> some View {
        if let emoji = note.emoji {
            Text(emoji)
                .font(.system(size: Theme.Size.noteEmojiFont))
                .opacity(isSelected ? 1 : 0.48)
                .fixedSize()
        } else {
            Circle()
                .fill(color(for: note, isSelected: isSelected))
                .frame(
                    width: isSelected ? Theme.Size.noteDotSelected : Theme.Size.noteDot,
                    height: isSelected ? Theme.Size.noteDotSelected : Theme.Size.noteDot)
        }
    }

    private func color(for note: SpotterNote, isSelected: Bool) -> Color {
        guard let tint = note.tint else {
            return isSelected ? Theme.Colors.textSecondary : Theme.Colors.textTertiary
        }
        let accent = Theme.Colors.noteTintAccent(tint)
        return isSelected ? accent : accent.opacity(0.45)
    }
}
