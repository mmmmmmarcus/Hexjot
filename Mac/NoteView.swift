import AppKit
import SwiftUI

struct NoteView: View {
    @ObservedObject var store: NoteStore
    let close: () -> Void
    @AppStorage("note.auto-height") private var automaticHeight = true
    @AppStorage("note.auto-highlight") private var autoHighlight = true
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var hovering = false
    @State private var showingAppearance = false
    @State private var pickingImage = false
    @State private var showingHistory = false
    @State private var noteToClear: SpotterNote?
    @State private var navigationDirection: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            editorToolbar
            editorContent
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clearNoteAlert($noteToClear, store: store)
        .pageExtras(store: store, pickingImage: $pickingImage, showingHistory: $showingHistory)
        .dropDestination(for: URL.self) { urls, _ in
            guard let id = store.selectedID else { return false }
            let files = urls.filter(\.isFileURL)
            for url in files { store.attach(to: id) { try $0.save(file: url) } }
            return !files.isEmpty
        }
        .background(noteSurface)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.window, style: .continuous))
    }

    private var highlighted: Bool { autoHighlight && hovering }

    private var needsTextShadow: Bool {
        !reduceTransparency && !highlighted && (store.backgroundStyle == .transparent ||
            (store.backgroundStyle == .plain && store.windowTransparency > 0.65))
    }

    private var noteSurface: some View {
        let style = store.backgroundStyle
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.window, style: .continuous)
        return ZStack {
            if style.isPaper {
                Theme.Colors.notePaperBackground
                tintWash
                NotebookTexture(style: style)
                    .opacity(highlighted ? 0.55 : 1)
            } else if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
                if style == .plain { tintWash }
            } else {
                // Sample the desktop behind the non-opaque NSWindow. Only the
                // surface fades, so the text and editing controls stay sharp.
                // A fully clear NSWindow otherwise passes clicks in blank areas
                // through to the app behind it. Keep one alpha step for hit testing.
                if style == .transparent { Color.primary.opacity(1.0 / 255) }
                if style == .plain || highlighted {
                    ZStack {
                        VisualEffectView(material: .hudWindow, blending: .behindWindow)
                        Color.clear.glassEffect(.regular, in: shape)
                        if highlighted { Color(nsColor: .windowBackgroundColor).opacity(0.68) }
                        if style == .plain { tintWash }
                    }
                    .opacity(highlighted ? 1 : 1 - store.windowTransparency)
                }
            }
        }
        .overlay {
            if highlighted && style.isPaper {
                shape.strokeBorder(.primary.opacity(0.2), lineWidth: 2)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: highlighted)
        .allowsHitTesting(false)
    }

    /// The title follows the text past the margin line on a ruled page.
    private var titleLeadingInset: CGFloat {
        store.backgroundStyle == .linedPaper
            ? Theme.Spacing.xxl + NotePaperRules.leadingInset(textInset: Theme.Spacing.xxl)
            : Theme.Spacing.xxl
    }

    @ViewBuilder private var tintWash: some View {
        if let tint = store.selectedNote?.tint {
            Theme.Colors.noteTintWash(tint)
        }
    }

    private var editorContent: some View {
        VStack(spacing: 0) {
            if let note = store.selectedNote {
                NoteTitleHeader(
                    noteID: note.id, emoji: note.emoji, title: note.title,
                    setEmoji: { store.setEmoji($0, for: note.id) },
                    setTitle: { store.setTitle($0, for: note.id) },
                    moveToBody: store.requestEditorFocus)
                // The tile lines up with the body text; the hover margin sits outside it.
                .padding(.horizontal, titleLeadingInset - NoteTitleHeaderMetrics.hoverMargin)
                .padding(.top, Theme.Spacing.xs)
                .shadow(color: needsTextShadow ? Theme.Colors.textHalo : .clear, radius: 1.5)
                PageImages(store: store, note: note).padding(.horizontal, titleLeadingInset)
                NoteMarkdownEditor(
                    text: Binding(get: { note.content }, set: { store.updateContent($0, for: note.id) }),
                    noteID: note.id,
                    tint: note.tint,
                    background: store.backgroundStyle, showsTextShadow: needsTextShadow,
                    focusRequest: store.editorFocusRequest,
                    reduceMotion: reduceMotion,
                    navigationDirection: navigationDirection,
                    positions: store.positions, findRequest: store.findRequest, automaticHeight: automaticHeight,
                    onPasteImage: { data in store.attach(to: note.id) { try $0.save(data) } },
                    onPasteFile: { url in store.attach(to: note.id) { try $0.save(file: url) } },
                    onNavigate: navigate)
                .frame(maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var editorToolbar: some View {
        ZStack {
            NotePagination(notes: store.notes, selectedID: store.selectedID, select: select)
                .padding(.horizontal, Theme.Size.noteToolbarTitleInset)
                .frame(maxWidth: .infinity)

            HStack(spacing: Theme.Spacing.sm) {
                // The window hides its standard buttons, so close is a toolbar control like the rest.
                NoteGlassButton(systemImage: "xmark", help: "Close Notes", action: close)
                    .keyboardShortcut("w", modifiers: .command)

                Spacer(minLength: 0)

                NoteGlassButton(systemImage: "paintpalette", help: String(localized: "Appearance")) {
                    showingAppearance.toggle()
                }

                NoteOptionsMenu(
                    canClear: store.selectedNote?.canClear ?? false, find: store.findInPage,
                    attach: { pickingImage = true }, history: { showingHistory = true },
                    clear: { noteToClear = store.selectedNote })
            }
            .padding(.horizontal, Theme.Spacing.xl)
        }
        .frame(
            maxWidth: .infinity, minHeight: Theme.Size.noteToolbarHeight,
            maxHeight: Theme.Size.noteToolbarHeight)
        // Anchor to the whole toolbar so either side leaves the writing visible.
        .popover(isPresented: $showingAppearance, attachmentAnchor: .rect(.bounds), arrowEdge: .trailing) {
            NoteAppearancePanel(store: store)
        }
    }

    private func select(_ note: SpotterNote) {
        let current = store.notes.firstIndex { $0.id == store.selectedID } ?? 0
        let next = store.notes.firstIndex { $0.id == note.id } ?? current
        navigationDirection = next >= current ? 1 : -1
        store.select(note)
        store.requestEditorFocus()
    }

    private func navigate(_ direction: NoteNavigationDirection) {
        navigationDirection = direction == .next ? 1 : -1
        _ = store.selectAdjacent(direction)
    }
}

/// One Liquid Glass toolbar control: an interactive glass circle holding a single glyph.
struct NoteGlassButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .frame(
                    width: Theme.Size.noteGlassButton, height: Theme.Size.noteGlassButton)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .frame(width: Theme.Size.noteGlassButton, height: Theme.Size.noteGlassButton)
        .focusable(false)
        .accessibilityLabel(help)
        .glassEffect(.regular.interactive(), in: Circle())
        .help(help)
    }
}
