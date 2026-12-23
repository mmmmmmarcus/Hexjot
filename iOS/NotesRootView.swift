import SwiftUI
import PhotosUI

/// The whole app on iPhone and iPad alike: the open Note under a top bar whose marker strip switches between Notes. There is no list.
struct NotesRootView: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var sync: NoteCloudSyncManager

    @State private var noteToClear: SpotterNote?
    @State private var showingAppearance = false
    @State private var isShowingSettings = false
    @State private var isSearching = false
    @State private var showingHistory = false
    @State private var pickingImage = false
    @State private var pickingPhoto = false
    @State private var photos: [PhotosPickerItem] = []

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SyncBanner(sync: sync, showSync: { isShowingSettings = true })
                if let note = store.selectedNote {
                    NoteTitleHeader(
                        noteID: note.id, emoji: note.emoji, title: note.title,
                        setEmoji: { store.setEmoji($0, for: note.id) },
                        setTitle: { store.setTitle($0, for: note.id) },
                        moveToBody: store.requestEditorFocus)
                    // The tile lines up with the body text; the hover margin sits outside it.
                    .padding(.horizontal, NotesTheme.Spacing.xxl - NoteTitleHeaderMetrics.hoverMargin)
                    .padding(.top, NotesTheme.Spacing.xs)
                    PageImages(store: store, note: note).padding(.horizontal, NotesTheme.Spacing.xxl)
                    // One editor serves every Note, so a switch replaces its document in place.
                    NoteTextEditor(
                        text: Binding(get: { note.content }, set: { store.updateContent($0, for: note.id) }),
                        noteID: note.id, tint: note.tint, background: store.backgroundStyle,
                        noteOrder: store.notes.map(\.id), focusRequest: store.editorFocusRequest,
                        positions: store.positions, findRequest: store.findRequest,
                        onPage: { index in
                            if store.notes.indices.contains(index) { store.select(store.notes[index]) }
                        },
                        onPasteImage: { data in store.attach(to: note.id) { try $0.save(data) } },
                        onNavigate: { store.selectAdjacent($0) })
                }
            }
            .background { noteSurface.ignoresSafeArea() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Appearance", systemImage: "paintpalette") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                        to: nil, from: nil, for: nil)
                        showingAppearance = true
                    }
                    .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .principal) {
                    NoteMarkerStrip(notes: store.notes, selectedID: store.selectedID, select: store.select)
                }
                ToolbarItem(placement: .primaryAction) {
                    NoteBarMenu(
                        store: store, sync: sync, clear: { noteToClear = $0 },
                        showSettings: { isShowingSettings = true }, showSearch: { isSearching = true },
                        pickPhoto: { pickingPhoto = true }, pickFile: { pickingImage = true },
                        showHistory: { showingHistory = true })
                }
            }
        }
        .pageExtras(store: store, pickingImage: $pickingImage, showingHistory: $showingHistory)
        .photosPicker(isPresented: $pickingPhoto, selection: $photos, matching: .images)
        .onChange(of: photos) { _, items in
            guard !items.isEmpty, let id = store.selectedID else { return }
            let generation = store.attachmentGeneration[id]
            photos = []
            Task {
                for item in items {
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw NoteImages.Failure.invalid
                        }
                        guard generation == store.attachmentGeneration[id] else { return }
                        store.attach(to: id) { try $0.save(data) }
                    } catch { store.imageError = error.localizedDescription }
                }
            }
        }
        .clearNoteAlert($noteToClear, store: store)
        .sheet(isPresented: $showingAppearance) {
            NoteAppearancePanel(store: store)
        }
        .sheet(isPresented: $isShowingSettings) {
            MobileSettingsView(sync: sync)
        }
        .sheet(isPresented: $isSearching) {
            NoteSearchView(store: store)
        }
    }

    // A clear page reveals the app canvas. The system wallpaper isn't available
    // behind an iOS window. Keep the text layer independent of material opacity.
    private var noteSurface: some View {
        let style = store.backgroundStyle
        return ZStack {
            if style.isPaper {
                Color(uiColor: NotesTheme.Colors.paperBackground)
                tintWash
                NotebookTexture(style: style)
            } else {
                Color(uiColor: .systemBackground)
                LinearGradient(colors: [.cyan.opacity(0.15), .clear, .indigo.opacity(0.12)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if style == .plain {
                    ZStack {
                        Color.clear.glassEffect(.regular, in: Rectangle())
                        tintWash
                    }
                    .opacity(1 - store.windowTransparency)
                }
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder private var tintWash: some View {
        if let tint = store.selectedNote?.tint {
            Color(uiColor: NotesTheme.Colors.tintWash(tint))
        }
    }
}
