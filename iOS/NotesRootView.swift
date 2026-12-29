import SwiftUI
import PhotosUI

/// The whole app on iPhone and iPad alike: the open Note under a top bar whose marker strip switches between Notes. There is no list.
struct NotesRootView: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var sync: NoteCloudSyncManager

    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.layoutDirection) private var layoutDirection
    @State private var noteToClear: SpotterNote?
    @State private var showingAppearance = false
    @State private var isShowingSettings = false
    @State private var isSearching = false
    @State private var showingHistory = false
    @State private var pickingImage = false
    @State private var pickingPhoto = false
    @State private var photos: [PhotosPickerItem] = []

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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

    private var optionsButton: some View {
        NoteNavigationButton(symbol: "ellipsis", label: "Note Options") {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                            to: nil, from: nil, for: nil)
            showingAppearance = true
        }
        .contextMenu { MobileNoteTools(action: open) }
    }

    var body: some View {
        TabView(selection: selection) {
            MobileSettingsView(sync: sync) { isShowingSettings = false }
                .environment(\.colorScheme, systemScheme)
                .tag(nil as UUID?)
            ForEach(store.notes) { note in
                MobileNotePage(store: store, note: note,
                               active: !isShowingSettings && store.selectedID == note.id)
                    .environment(\.colorScheme, systemScheme)
                    .tag(Optional(note.id))
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .animation(reduceMotion ? nil : .snappy, value: selection.wrappedValue)
        .safeAreaInset(edge: .top, spacing: 0) {
            if !isShowingSettings {
                VStack(spacing: 0) {
                    NoteMarkerStrip(notes: store.notes, selectedID: store.selectedID, select: store.select)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, NoteNavigationLayout.usesRightSidebar ? 12 : 50)
                        .overlay(alignment: .trailing) {
                            if !NoteNavigationLayout.usesRightSidebar {
                                optionsButton.padding(.trailing, 6)
                            }
                        }
                        .padding(.top, 4)
                    SyncBanner(sync: sync, showSync: { open(.settings) })
                }
            }
        }
        .overlay(alignment: layoutDirection == .rightToLeft ? .leading : .trailing) {
            if NoteNavigationLayout.usesRightSidebar && !isShowingSettings {
                optionsButton.padding(.horizontal, 6)
            }
        }
        .transformEnvironment(\.colorScheme) { scheme in
            if !isShowingSettings, let note = store.selectedNote, store.surface(for: note).tint == .black {
                scheme = .dark
            }
        }
        // The page controller clips individual backgrounds at its safe-area bounds.
        .background {
            if isShowingSettings {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
            } else if let note = store.selectedNote {
                NoteSurface(surface: store.surface(for: note))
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
            noteToClear = pendingClear
            pendingClear = nil
            if pendingHistory { showingHistory = true }
            pendingHistory = false
        }) {
            ScrollView {
                NoteOptionsPanel(store: store, clear: { pendingClear = $0 },
                                 history: { pendingHistory = true })
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
                    optionsHeight = $0
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .presentationSizing(.form)
            .presentationCompactAdaptation(.sheet)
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
        let surface = store.surface(for: note)
        let style = surface.appearance.background
        let tint = surface.tint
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
        .background { NoteSurface(surface: surface) }
        .transformEnvironment(\.colorScheme) { if tint == .black { $0 = .dark } }
    }
}

private struct NoteSurface: View {
    let surface: (appearance: NoteAppearance, tint: NoteTint?)
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let (appearance, tint) = surface
        let style = appearance.background
        let accent = tint.map { Color(uiColor: NotesTheme.Colors.tintAccent($0)) }
        ZStack {
            if style == .linedPaper {
                LinedPaperFill(color: appearance.linedPaperColor ?? .white)
            } else if style.isPaper {
                Color(uiColor: NotesTheme.Colors.paperBackground)
                NotebookTexture(style: style)
            } else {
                // Clear reveals the app canvas on iOS.
                let neutral = Color(uiColor: .systemBackground)
                neutral
                if !reduceTransparency {
                    if style == .plain {
                        Color.clear.glassEffect(.regular, in: Rectangle())
                            .opacity(0.7)
                    }
                }
                if tint == .black {
                    BlackGlassWash(strength: appearance.glassStrength)
                } else if style == .plain {
                    neutral.mix(with: accent ?? neutral, by: appearance.glassStrength)
                        .opacity(0.36)
                        .animation(reduceMotion ? nil : NoteAppearancePanel.tintAnimation, value: tint)
                }
            }
        }
        .transformEnvironment(\.colorScheme) { if tint == .black { $0 = .dark } }
        .allowsHitTesting(false)
    }
}
