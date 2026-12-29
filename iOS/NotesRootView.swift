import SwiftUI
import PhotosUI
@preconcurrency import AVFoundation

/// The whole app on iPhone and iPad alike: the open Note under a top bar whose marker strip switches between Notes. There is no list.
struct NotesRootView: View {
    @ObservedObject var store: NoteStore
    @ObservedObject var sync: NoteCloudSyncManager

    @Environment(\.colorScheme) private var systemScheme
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
        Binding(get: { store.selectedID }, set: { id in
            if let note = store.notes.first(where: { $0.id == id }) {
                store.select(note)
            }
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
        Button("Note Options", systemImage: "ellipsis") {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                            to: nil, from: nil, for: nil)
            showingAppearance = true
        }
        .contextMenu { MobileNoteTools(action: open) }
    }

    @State private var pull: CGFloat = 0
    @Environment(\.layoutDirection) private var direction

    private var pages: some View {
        GeometryReader { bounds in
            let width = bounds.size.width
            // Move beyond the entire window, including the Duo status rail.
            let span = width + bounds.safeAreaInsets.leading + bounds.safeAreaInsets.trailing
            let travel = direction == .leftToRight ? span : -span
            let progress = isShowingSettings ? 1 - pull : pull
            ZStack {
                MobileSettingsView(sync: sync) { isShowingSettings = false }
                    .environment(\.colorScheme, systemScheme)
                    .background(Color(uiColor: .systemBackground).ignoresSafeArea())
                    .offset(x: reduceMotion ? 0 : (progress - 1) * travel)
                    .opacity(reduceMotion ? progress : 1)
                    .allowsHitTesting(isShowingSettings)
                    .accessibilityHidden(!isShowingSettings)
                notes
                    .offset(x: reduceMotion ? 0 : progress * travel)
                    .opacity(reduceMotion ? 1 - progress : 1)
                    .allowsHitTesting(!isShowingSettings)
                    .accessibilityHidden(isShowingSettings)
            }
            .contentShape(Rectangle())
            .animation(reduceMotion ? .linear(duration: 0.12) : .spring(duration: 0.4, bounce: 0.04), value: isShowingSettings)
            .animation(pull == 0 && !reduceMotion ? .snappy(duration: 0.28) : nil, value: pull)
            .gesture(SettingsPan(width: width, sign: travel.sign == .minus ? -1 : 1,
                                 enabled: isShowingSettings || store.selectedID == store.notes.first?.id,
                                 exiting: $isShowingSettings, progress: $pull))
        }
    }

    private var notes: some View {
        TabView(selection: selection) {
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
                SyncBanner(sync: sync, showSync: { open(.settings) })
            }
        }
        // The page controller clips individual backgrounds at its safe-area bounds.
        .background {
            if let note = store.selectedNote {
                NoteSurface(surface: store.surface(for: note), livePage: isShowingSettings || showingHistory || isSearching ? nil : note.id)
                    .ignoresSafeArea()
            }
        }
    }

    var body: some View {
        NavigationStack {
            pages
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        if isShowingSettings {
                            Image(systemName: "gearshape").accessibilityLabel("Settings")
                        } else {
                            NoteMarkerStrip(notes: store.notes, selectedID: store.selectedID, select: store.select)
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if isShowingSettings {
                            Button("Show Notes", systemImage: "chevron.right") { isShowingSettings = false }
                        } else {
                            optionsButton
                        }
                    }
                }
        }
        .transformEnvironment(\.colorScheme) { scheme in
            if !isShowingSettings, let note = store.selectedNote, store.surface(for: note).tint == .black {
                scheme = .dark
            }
        }
        .background {
            Button("Settings") { open(.settings) }
                .keyboardShortcut(",", modifiers: .command)
                .hidden()
        }
        .pageExtras(store: store, pickingImage: $pickingImage)
        .fullScreenCover(isPresented: $showingHistory) {
            if let page = store.selectedID {
                MobileHistory(store: store, page: page)
                    .presentationBackground(.ultraThinMaterial)
            }
        }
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
        .background {
            // The selected glass sheet already extends behind the navigation bar
            // and safe areas. A second glass rectangle adds a rim at the page bounds.
            if !active || (style != .plain && style != .frosted) {
                NoteSurface(surface: surface)
            }
        }
        .transformEnvironment(\.colorScheme) { if tint == .black { $0 = .dark } }
    }
}

private struct NoteSurface: View {
    let surface: (appearance: NoteAppearance, tint: NoteTint?)
    var livePage: UUID? = nil
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let (appearance, tint) = surface
        let style = appearance.background
        let accent = tint.map { Color(uiColor: NotesTheme.Colors.tintAccent($0)) }
        ZStack {
            if style == .frosted {
                Color(white: 0.19)
                if let livePage, !reduceTransparency {
                    CameraGlass(page: livePage).id(livePage)
                }
                FrostedWash()
            } else if style == .linedPaper {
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

private struct MobileHistory: View {
    @ObservedObject var store: NoteStore
    let page: UUID
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var selection: UUID?
    @State private var fraction: CGFloat = 0
    @State private var query = ""
    @State private var searching = false
    @State private var restoring: [NoteVersion]?
    @FocusState private var searchFocus: Bool

    var body: some View {
        let entries = restoring ?? store.versions(for: page, matching: query)
        let index = entries.firstIndex { $0.id == selection } ?? 0
        let current = entries.isEmpty ? nil : entries[index]
        NavigationStack {
            ZStack {
                Color.black.opacity(0.56).ignoresSafeArea()
                if let current {
                    VStack(spacing: 12) {
                        stack(entries, index: index)
                            .padding(.top, 28)
                        Button("Revert") {
                            restoring = entries
                            store.restore(current)
                            if store.imageError == nil { dismiss() } else { restoring = nil }
                        }
                        .font(.subheadline.weight(.semibold))
                        .buttonStyle(.glass)
                        .controlSize(.large)
                        .padding(.bottom, 12)
                    }
                } else {
                    ContentUnavailableView(query.isEmpty ? "No Earlier Versions" : "No Results",
                                           systemImage: "clock.arrow.circlepath")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    if searching {
                        TextField("Search versions", text: $query)
                            .textFieldStyle(.roundedBorder)
                            .focused($searchFocus)
                            .submitLabel(.search)
                            .onAppear { searchFocus = true }
                    } else if let current {
                        VStack(spacing: 1) {
                            Text(current.date, format: .verbatim("\(year: .twoDigits)/\(month: .twoDigits)/\(day: .twoDigits)",
                                locale: .current, timeZone: .current, calendar: .current))
                                .fontWeight(.semibold)
                            Text(current.date, format: .verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                                locale: .current, timeZone: .current, calendar: .current))
                        }
                        .font(.caption.monospacedDigit())
                        .contentTransition(.numericText(value: -Double(index)))
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(searching ? "Done" : "Search versions", systemImage: searching ? "xmark" : "magnifyingglass") {
                        searching.toggle()
                        if !searching { query = "" }
                    }
                    .keyboardShortcut("f", modifiers: .command)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .onAppear {
            store.pruneHistory()
            selection = current?.id
        }
        .onChange(of: query) { fraction = 0; selection = entries.first?.id }
        .alert("Image Unavailable", isPresented: Binding(
            get: { store.imageError != nil }, set: { if !$0 { store.imageError = nil } }
        )) { Button("OK") {} } message: { Text(store.imageError ?? "") }
    }

    private func stack(_ entries: [NoteVersion], index: Int) -> some View {
        let position = CGFloat(index) + fraction
        let visible = max(0, index - 1)..<min(entries.count, index + 3)
        return ZStack {
            ForEach(Array(entries[visible].enumerated()), id: \.element.id) { offset, version in
                let i = visible.lowerBound + offset
                preview(version.note)
                    .environment(\.colorScheme, scheme)
                    .clipShape(.rect(cornerRadius: 20))
                    .shadow(color: .black.opacity(0.21), radius: 16, y: 4)
                    .modifier(VersionDepth(distance: CGFloat(i) - (reduceMotion ? CGFloat(index) : position),
                                           reduced: reduceMotion, anchor: .top, lift: 18))
                    .zIndex(Double(entries.count - i))
                    .allowsHitTesting(i == index)
                    .accessibilityHidden(i != index)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: 660, maxHeight: 860)
        .padding(.leading, 16)
        .padding(.trailing, entries.count > 1 ? 48 : 16)
        .overlay(alignment: .trailing) {
            if entries.count > 1 {
                VersionRail(index: index, position: position, count: entries.count) { target, snap in
                    let value = min(CGFloat(entries.count - 1), max(0, target))
                    let next = Int(value.rounded())
                    withAnimation(reduceMotion ? nil : .interactiveSpring(duration: snap ? 0.24 : 0.14, extraBounce: 0)) {
                        selection = entries[next].id
                        fraction = snap ? 0 : value - CGFloat(next)
                    }
                }
                .frame(width: 44, height: 196)
                .padding(.trailing, 4)
                .sensoryFeedback(.selection, trigger: index)
            }
        }
    }

    private func preview(_ note: SpotterNote) -> some View {
        let surface = store.surface(for: note)
        return VStack(alignment: .leading, spacing: 0) {
            Text(note.title)
                .font(.system(size: 24, weight: .bold))
                .lineLimit(1)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 6)
            PageImages(store: store, note: note, readOnly: true).padding(.horizontal, 20)
            NoteTextEditor(text: .constant(note.content), noteID: note.id, tint: surface.tint,
                           background: surface.appearance.background, active: false, readOnly: true)
        }
        .background { NoteSurface(surface: surface) }
        .transformEnvironment(\.colorScheme) { if surface.tint == .black { $0 = .dark } }
    }
}

// Consent belongs to this device and page. Receiving a style over iCloud
// must never start a camera on a device where the user hasn't opted in.
struct CameraGlassControl: View {
    @AppStorage private var enabled: Bool
    @State private var permission = AVCaptureDevice.authorizationStatus(for: .video)
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    init(page: UUID) {
        _enabled = AppStorage(wrappedValue: false, "cameraGlass." + page.uuidString)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if reduceTransparency {
                Text("Camera preview is paused while Reduce Transparency is on.")
            } else if AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) == nil {
                Text("Rear camera unavailable. Dark Glass uses a static background.")
            } else if permission == .denied || permission == .restricted {
                Text("Camera access is off. Allow access in Settings to use the live background.")
                Button("Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
            } else {
                Toggle("Use rear camera", isOn: Binding(get: { enabled && permission == .authorized }, set: { on in
                    if !on { enabled = false; return }
                    Task {
                        enabled = await AVCaptureDevice.requestAccess(for: .video)
                        permission = AVCaptureDevice.authorizationStatus(for: .video)
                    }
                }))
                Text("Only for this note on this device. No video is saved or synced.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: scene) { if scene == .active { permission = AVCaptureDevice.authorizationStatus(for: .video) } }
    }
}

private struct CameraGlass: View {
    @AppStorage private var enabled: Bool
    @Environment(\.scenePhase) private var scene

    init(page: UUID) {
        _enabled = AppStorage(wrappedValue: false, "cameraGlass." + page.uuidString)
    }

    var body: some View {
        if enabled && scene == .active && AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            CameraPreview().accessibilityHidden(true)
        }
    }
}

// The capture graph has a preview layer only, no audio input or recording output.
// All session mutations run in order, including a stop during startup.
private final class GlassSession: @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "Hexjot.GlassPreview", qos: .userInitiated)

    func start(_ camera: AVCaptureDevice, onStarted: @escaping @MainActor @Sendable () -> Void) {
        queue.async { [self] in
            guard let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
            session.beginConfiguration()
            if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
            session.addInput(input)
            session.commitConfiguration()
            session.startRunning()
            DispatchQueue.main.async(execute: onStarted)
        }
    }

    func stop() {
        queue.async { [self] in session.stopRunning() }
    }
}

private struct CameraPreview: UIViewRepresentable {
    final class Surface: UIView {
        let capture = GlassSession()
        let preview = AVCaptureVideoPreviewLayer()
        var rotation: AVCaptureDevice.RotationCoordinator?
        var observation: NSKeyValueObservation?

        override func layoutSubviews() {
            super.layoutSubviews()
            preview.frame = bounds
            orient()
        }

        func orient() {
            guard let angle = rotation?.videoRotationAngleForHorizonLevelPreview,
                  let connection = preview.connection, connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { return view }
        view.preview.session = view.capture.session
        view.preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(view.preview)
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        blur.frame = view.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(blur)
        view.rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: view.preview)
        view.observation = view.rotation?.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak view] _, _ in
            Task { @MainActor in view?.orient() }
        }
        view.capture.start(camera) { [weak view] in view?.orient() }
        return view
    }

    func updateUIView(_ view: Surface, context: Context) { view.orient() }
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.capture.stop() }
}
