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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pendingAction: MobileNoteTools.Action?
    @State private var pendingClear: SpotterNote?
    @State private var pendingHistory = false
    @State private var optionsHeight: CGFloat = 450

    private var selection: Binding<UUID?> {
        Binding(get: { isShowingSettings ? nil : store.selectedID }, set: { id in
            if let note = store.notes.first(where: { $0.id == id }) {
                store.select(note)
            }
            isShowingSettings = id == nil
        })
    }

    private func open(_ action: MobileNoteTools.Action) {
        switch action {
        case .photo: pickingPhoto = true
        case .file: pickingImage = true
        case .find: store.findInPage()
        case .search: isSearching = true
        case .settings: isShowingSettings = true
        }
    }

    var body: some View {
        TabView(selection: selection) {
            MobileSettingsView(sync: sync) { isShowingSettings = false }
                .tag(nil as UUID?)
            ForEach(store.notes) { note in
                MobileNotePage(store: store, note: note,
                               active: !isShowingSettings && store.selectedID == note.id)
                    .tag(Optional(note.id))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .animation(reduceMotion ? nil : .snappy, value: selection.wrappedValue)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !isShowingSettings {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        NoteMarkerStrip(notes: store.notes, selectedID: store.selectedID, select: store.select)
                            .padding(.horizontal, 8)
                            .glassEffect()
                        Button("Note Options", systemImage: "ellipsis") {
                            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                            to: nil, from: nil, for: nil)
                            showingAppearance = true
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .contextMenu { MobileNoteTools(action: open) }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    SyncBanner(sync: sync, showSync: { open(.settings) })
                }
            }
        }
        // The page controller clips individual backgrounds at its safe-area bounds.
        .background {
            if isShowingSettings {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            } else if let note = store.selectedNote {
                NoteSurface(note: note, appearance: store.appearance(for: note.id))
                    .ignoresSafeArea()
            }
        }
        .background {
            Button("Settings") { open(.settings) }
                .keyboardShortcut(",", modifiers: .command)
                .hidden()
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
        .sheet(isPresented: $showingAppearance, onDismiss: {
            if let action = pendingAction { open(action) }
            pendingAction = nil
            noteToClear = pendingClear
            pendingClear = nil
            if pendingHistory { showingHistory = true }
            pendingHistory = false
        }) {
            ScrollView {
                NoteOptionsPanel(store: store, clear: { pendingClear = $0 },
                                 history: { pendingHistory = true },
                                 tools: MobileNoteTools { action in
                    pendingAction = action
                    showingAppearance = false
                })
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
                    optionsHeight = $0
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationDetents([.height(optionsHeight), .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $isSearching) { NoteSearchView(store: store) }
    }
}

private struct MobileNotePage: View {
    @ObservedObject var store: NoteStore
    let note: SpotterNote
    let active: Bool
    @FocusState private var titleFocused: Bool
    var body: some View {
        let appearance = store.appearance(for: note.id)
        let style = appearance.background
        let tint = style == .plain ? note.tint : nil
        let accent = tint.map { Color(uiColor: NotesTheme.Colors.tintAccent($0)) }
        VStack(spacing: 0) {
            NoteTitleHeader(title: note.title, setTitle: { store.setTitle($0, for: note.id) },
                            moveToBody: store.requestEditorFocus, focused: $titleFocused)
                .tint(accent)
                .padding(.horizontal, NotesTheme.Spacing.xxl)
                .padding(.top, 12)
                .padding(.bottom, 6)
            PageImages(store: store, note: note).padding(.horizontal, NotesTheme.Spacing.xxl)
            NoteTextEditor(
                text: Binding(get: { note.content }, set: { store.updateContent($0, for: note.id) }),
                noteID: note.id, tint: tint, background: style, active: active,
                focusRequest: store.editorFocusRequest, positions: store.positions,
                findRequest: store.findRequest,
                onPage: { index in
                    if store.notes.indices.contains(index) { store.select(store.notes[index]) }
                },
                onPasteImage: { data in store.attach(to: note.id) { try $0.save(data) } },
                onNavigate: { store.selectAdjacent($0) },
                onTitle: { titleFocused = true })
        }
        .onChange(of: active) { if !active { titleFocused = false } }
        .background { NoteSurface(note: note, appearance: appearance) }
    }
}

private struct NoteSurface: View {
    let note: SpotterNote
    let appearance: NoteAppearance
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let style = appearance.background
        let tint = style == .plain ? note.tint : nil
        let accent = tint.map { Color(uiColor: NotesTheme.Colors.tintAccent($0)) }
        ZStack {
            if style.isPaper {
                Color(uiColor: NotesTheme.Colors.paperBackground)
                NotebookTexture(style: style)
            } else {
                // Clear reveals the app canvas on iOS.
                let neutral = Color(uiColor: .systemBackground)
                neutral
                if !reduceTransparency {
                    LinearGradient(colors: [.cyan.opacity(0.15), .clear, .indigo.opacity(0.12)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    if style == .plain {
                        Color.clear.glassEffect(.regular, in: Rectangle())
                            .opacity(1 - appearance.transparency)
                    }
                }
                if style == .plain {
                    neutral.mix(with: accent ?? neutral, by: appearance.glassStrength)
                        .opacity(0.36)
                        .animation(reduceMotion ? nil : NoteAppearancePanel.tintAnimation, value: tint)
                }
            }
        }
        .allowsHitTesting(false)
    }
}
