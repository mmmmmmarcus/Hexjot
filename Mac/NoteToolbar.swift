import SwiftUI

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
        let accent: Color = tint == .black ? .primary : Theme.Colors.noteTintAccent(tint)
        return isSelected ? accent : accent.opacity(0.45)
    }
}
