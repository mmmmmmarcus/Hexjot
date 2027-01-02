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
    @State private var historyPage: UUID?
    @State private var expanded = false
    private var showingHistory: Bool { historyPage != nil }
    @State private var pickingImage = false
    @State private var pickingPhoto = false
    @State private var photos: [PhotosPickerItem] = []

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pendingClear: SpotterNote?
    @State private var pendingHistory = false
    @State private var optionsHeight: CGFloat = 450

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
    @State private var endStretch: CGFloat = 0
    @Environment(\.layoutDirection) private var direction

    private var index: Int {
        store.notes.firstIndex { $0.id == store.selectedID } ?? 0
    }

    private func turn(_ step: Int) {
        guard !showingHistory else { return }
        if isShowingSettings {
            if step > 0 { isShowingSettings = false }
        } else if index == 0 && step < 0 {
            isShowingSettings = true
        } else if store.notes.indices.contains(index + step) {
            store.select(store.notes[index + step])
        }
    }

    private var pages: some View {
        GeometryReader { bounds in
            let width = bounds.size.width + bounds.safeAreaInsets.leading + bounds.safeAreaInsets.trailing
            let sign: CGFloat = direction == .leftToRight ? 1 : -1
            let current = isShowingSettings ? -1 : index
            let position = CGFloat(current) - pull
            let glassVisible = GlassVisibility.needsPreview(current: current, pull: pull, count: store.notes.count) {
                store.surface(for: store.notes[$0]).appearance.background == .frosted
            }
            ZStack {
                MobileSettingsView(sync: sync) { isShowingSettings = false }
                    .frame(width: bounds.size.width)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(uiColor: .systemBackground).ignoresSafeArea())
                    .environment(\.colorScheme, systemScheme)
                    .offset(x: reduceMotion ? 0 : (-1 - position) * width * sign)
                    .opacity(reduceMotion ? max(0, -position) : 1)
                    .allowsHitTesting(isShowingSettings)
                    .accessibilityHidden(!isShowingSettings)
                ForEach(Array(store.notes.enumerated()), id: \.element.id) { i, note in
                    let delta = CGFloat(i) - position
                    page(note, contentWidth: bounds.size.width, pageWidth: width,
                         stretch: !reduceMotion && i == store.notes.count - 1 ? -sign * endStretch : 0)
                        .offset(x: reduceMotion ? 0 : delta * width * sign)
                        .opacity(reduceMotion ? max(0, 1 - abs(delta)) : 1)
                        .allowsHitTesting(i == current)
                        .accessibilityHidden(i != current)
                }
            }
            .frame(width: width)
            .ignoresSafeArea(.container, edges: .horizontal)
            .contentShape(Rectangle())
            .animation(reduceMotion ? .linear(duration: 0.14) : .snappy(duration: 0.32), value: current)
            .animation(pull == 0 ? .snappy(duration: 0.28) : nil, value: pull)
            // Keep the preview outside the page offsets and their animation transactions.
            .background {
                GlassBackdrop(visible: glassVisible, enabled: !showingHistory && !isSearching && !isShowingSettings)
                    .ignoresSafeArea()
            }
            .gesture(PagePan(width: width, sign: sign, current: current, last: store.notes.count - 1,
                             progress: $pull, endStretch: $endStretch, turn: turn))
            .accessibilityScrollAction { edge in
                if edge == .leading { turn(-1) }
                if edge == .trailing { turn(1) }
            }
        }
    }

    private func page(_ note: SpotterNote, contentWidth: CGFloat, pageWidth: CGFloat, stretch: CGFloat) -> some View {
        let active = !showingHistory && !isShowingSettings && store.selectedID == note.id
        let surface = store.surface(for: note)
        return MobileNotePage(store: store, note: note, active: active, trailingSpace: pageWidth - contentWidth)
            .frame(width: contentWidth)
            .offset(x: stretch)
            .frame(maxWidth: .infinity, alignment: .leading)
            .safeAreaInset(edge: .top, spacing: 0) {
                SyncBanner(sync: sync, showSync: { open(.settings) })
            }
            .background {
                NoteSurface(surface: surface, usesGlassBackdrop: true)
                    .ignoresSafeArea()
            }
            .environment(\.colorScheme, surface.tint == .black ? .dark : systemScheme)
    }

    private var noteAction: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            if isShowingSettings {
                Button("Show Notes", systemImage: "chevron.right") { isShowingSettings = false }
            } else {
                optionsButton
            }
        }
    }

    // One native toolbar stays attached to the window throughout the gesture.
    // Only the page surfaces and marker emphasis track the drag.
    private var notebook: some View {
        let dark = !isShowingSettings && store.selectedNote.map { store.surface(for: $0).tint == .black } == true
        return NavigationStack {
            pages
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .principal) {
                        if isShowingSettings {
                            Image(systemName: "gearshape").accessibilityLabel("Settings")
                        } else {
                            NoteMarkerStrip(notes: store.notes, selectedID: store.selectedID,
                                            position: CGFloat(index) - pull, select: store.select)
                        }
                    }
                    if #available(iOS 27.1, *) {
                        // Keep the action on Duo’s side bar even when the marker strip needs a horizontal bar.
                        noteAction.axisBehavior(.verticalPreferred)
                    } else {
                        noteAction
                    }
                }
        }
        .environment(\.colorScheme, dark ? .dark : systemScheme)
    }

    private func closeHistory() {
        guard expanded else { return }
        withAnimation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.04),
                      completionCriteria: .logicallyComplete) {
            expanded = false
        } completion: {
            historyPage = nil
        }
    }

    var body: some View {
        notebook
            .background {
                Button("Settings") { open(.settings) }
                    .keyboardShortcut(",", modifiers: .command)
                    .hidden()
            }
            // Keep the live pager mounted but inert until the reverse spring finishes.
            .disabled(showingHistory)
            .allowsHitTesting(!showingHistory)
            .accessibilityHidden(showingHistory)
            .scaleEffect(expanded ? 0.86 : 1)
            .opacity(expanded ? 0 : 1)
            .overlay {
                if let historyPage {
                    MobileHistory(store: store, page: historyPage, expanded: expanded, dismiss: closeHistory)
                        .allowsHitTesting(expanded)
                        .onAppear {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.44, bounce: 0.08)) {
                                expanded = true
                            }
                        }
                }
            }
            .pageExtras(store: store, pickingImage: $pickingImage)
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
                if pendingHistory, let id = store.selectedID {
                    store.checkpoint(id)
                    store.pruneHistory()
                    historyPage = id
                }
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
                .ignoresSafeArea(.container, edges: .horizontal)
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
    let trailingSpace: CGFloat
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
                noteID: note.id, tint: tint, background: style,
                paperColor: surface.appearance.linedPaperColor ?? .white, trailingSpace: trailingSpace, active: active,
                focusRequest: store.editorFocusRequest, positions: store.positions,
                findRequest: store.findRequest,
                onPage: { index in
                    if store.notes.indices.contains(index) { store.select(store.notes[index]) }
                },
                onPasteImage: { data in store.attach(to: note.id) { try $0.save(data) } },
                onNavigate: { store.selectAdjacent($0) },
                onTitle: { titleFocused = true })
                // The page aligns its content to the leading edge. Extend only the
                // editor canvas through the remaining space under the side toolbar.
                .padding(.trailing, -trailingSpace)
        }
        .onChange(of: active) { if !active { titleFocused = false } }
    }
}

private struct NoteSurface: View {
    let surface: (appearance: NoteAppearance, tint: NoteTint?)
    var usesGlassBackdrop = false
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let (appearance, tint) = surface
        let style = appearance.background
        let accent = tint.map { Color(uiColor: NotesTheme.Colors.tintAccent($0)) }
        ZStack {
            if style == .frosted {
                // History thumbnails never expose the camera.
                if !usesGlassBackdrop {
                    Color(white: 0.19)
                    FrostedWash()
                }
            } else if style == .linedPaper {
                LinedPaperFill(color: appearance.linedPaperColor ?? .white)
                    .overlay(alignment: .leading) {
                        let stroke = NotePaperRules.strokeWidth(scale: scale)
                        let x = NotePaperRules.marginX(textInset: NotesTheme.Spacing.xxl, scale: scale)
                        Rectangle()
                            .fill(Color(uiColor: NotesTheme.Colors.paperMargin))
                            .frame(width: stroke)
                            .padding(.leading, x - stroke / 2)
                            .accessibilityHidden(true)
                    }
            } else if style.isPaper {
                Color(uiColor: NotesTheme.Colors.paperBackground)
                NotebookTexture(style: style)
            } else {
                // Clear reveals the app canvas on iOS.
                let neutral = Color(uiColor: .systemBackground)
                neutral
                if !reduceTransparency && style == .plain {
                    Color.clear.glassEffect(.clear, in: Rectangle())
                }
                if tint == .black {
                    BlackGlassWash(strength: appearance.glassStrength)
                } else if style == .plain {
                    neutral.mix(with: accent ?? neutral, by: appearance.glassStrength)
                        .opacity(0.20)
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
    let expanded: Bool
    let dismiss: () -> Void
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
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
                .overlay(Color.black.opacity(0.52))
                .ignoresSafeArea()
                .opacity(expanded ? 1 : 0)
            if let current {
                stack(entries, index: index)
                    .padding(.top, expanded ? 80 : 0)
                    .padding(.bottom, expanded ? 70 : 0)
                    .opacity(expanded ? 1 : 0)
                Button("Revert") {
                    restoring = entries
                    store.restore(current)
                    if store.imageError == nil { dismiss() } else { restoring = nil }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.glass)
                .controlSize(.large)
                .padding(.bottom, 12)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .offset(y: expanded ? 0 : 16)
                .opacity(expanded ? 1 : 0)
            } else {
                ContentUnavailableView(query.isEmpty ? "No Earlier Versions" : "No Results",
                                       systemImage: "clock.arrow.circlepath")
                    .opacity(expanded ? 1 : 0)
            }

            HStack(spacing: 10) {
                Button(action: dismiss) {
                    Text("Cancel").font(.subheadline.weight(.semibold)).fixedSize()
                        .opacity(expanded ? 1 : 0)
                        .frame(width: expanded ? 80 : 44, height: 44)
                        .clipShape(Capsule()).contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: Capsule())
                .keyboardShortcut(.cancelAction)
                .offset(x: expanded ? 0 : 12, y: expanded ? 0 : 42)
                .opacity(expanded ? 1 : 0)
                Group {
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
                .frame(maxWidth: .infinity)
                .padding(.trailing, searching ? 0 : 36)
                .opacity(expanded ? 1 : 0)
                Group {
                    Button(searching ? "Done" : "Search versions", systemImage: searching ? "xmark" : "magnifyingglass") {
                        searching.toggle()
                        if !searching { query = "" }
                    }
                    .keyboardShortcut("f", modifiers: .command)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .controlSize(.large)
                .opacity(expanded ? 1 : 0)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .frame(maxHeight: .infinity, alignment: .top)
        }
        .environment(\.colorScheme, .dark)
        .onAppear { selection = current?.id }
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
                preview(store.previewNote(for: version))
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
        .frame(maxWidth: expanded ? 660 : .infinity, maxHeight: expanded ? 860 : .infinity)
        .padding(.leading, expanded ? 16 : 0)
        .padding(.trailing, expanded ? (entries.count > 1 ? 48 : 16) : 0)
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
                .offset(x: expanded ? 0 : 12)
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
                           background: surface.appearance.background,
                           paperColor: surface.appearance.linedPaperColor ?? .white, active: false, readOnly: true)
        }
        .background { NoteSurface(surface: surface) }
        .transformEnvironment(\.colorScheme) { if surface.tint == .black { $0 = .dark } }
    }
}

/// A single stationary, darkened preview behind the opaque pages. Keep it alive
/// during the outgoing spring, including a cancelled drag back to a plain note.
private struct GlassBackdrop: View {
    let visible: Bool
    let enabled: Bool
    @Environment(\.scenePhase) private var scene
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var holdingPreview = false
    private enum Phase { case visible, leaving, disabled }

    var body: some View {
        let allowed = enabled && scene == .active && !reduceTransparency
        let phase: Phase = allowed ? (visible ? .visible : .leaving) : .disabled
        ZStack {
            Color(white: 0.19)
            if allowed && (visible || holdingPreview) && AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                CameraPreview().transition(.identity)
            }
            FrostedWash()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transaction { $0.animation = nil }
        .task(id: phase) {
            if phase == .visible {
                holdingPreview = true
            } else {
                if phase == .leaving && holdingPreview {
                    do { try await Task.sleep(for: .milliseconds(400)) }
                    catch { return }
                }
                holdingPreview = false
            }
        }
    }
}

// The capture graph has a preview layer only, no audio input or recording output.
// All session mutations run in order, including a stop during startup.
private final class GlassSession: @unchecked Sendable {
    let session = AVCaptureSession()
    private static let queue = DispatchQueue(label: "Hexjot.GlassPreview", qos: .userInitiated)

    func start(_ camera: AVCaptureDevice, displayFPS: Int, onStarted: @escaping @MainActor @Sendable () -> Void) {
        Self.queue.async { [self] in
            guard let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
            session.beginConfiguration()
            if session.canSetSessionPreset(.vga640x480) { session.sessionPreset = .vga640x480 }
            session.addInput(input)
            configurePreview(camera, displayFPS: displayFPS)
            session.commitConfiguration()
            session.startRunning()
            DispatchQueue.main.async(execute: onStarted)
        }
    }

    private func configurePreview(_ camera: AVCaptureDevice, displayFPS: Int) {
        let candidates = camera.formats.flatMap { format in
            format.videoSupportedFrameRateRanges.map { (format, $0) }
        }
        let modes = candidates.map { format, range in
            let size = format.formatDescription.dimensions
            return CameraPreviewMode(pixels: Int(size.width) * Int(size.height),
                                     minimumFPS: range.minFrameRate, maximumFPS: range.maxFrameRate)
        }
        // Keep the session preset if no compatible format can be locked.
        guard let choice = CameraPreviewMode.best(in: modes, displayFPS: displayFPS),
              (try? camera.lockForConfiguration()) != nil else { return }
        defer { camera.unlockForConfiguration() }
        let (format, range) = candidates[choice.index]
        camera.activeFormat = format
        if camera.isAutoVideoFrameRateEnabled { camera.isAutoVideoFrameRateEnabled = false }
        // Preserve exact hardware durations for fractional rates such as 59.94.
        let duration = choice.fps == range.maxFrameRate
            ? range.minFrameDuration : CMTime(value: 1, timescale: CMTimeScale(choice.fps))
        camera.activeVideoMinFrameDuration = duration
        camera.activeVideoMaxFrameDuration = duration
    }

    func stop() {
        Self.queue.async { [self] in session.stopRunning() }
    }
}

private struct CameraPreview: UIViewRepresentable {
    final class Surface: UIView {
        let capture = GlassSession()
        let preview = AVCaptureVideoPreviewLayer()
        let cover = UIView()
        var readiness: NSKeyValueObservation?
        var rotation: AVCaptureDevice.RotationCoordinator?
        var observation: NSKeyValueObservation?
        var pendingCamera: AVCaptureDevice?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let window, let camera = pendingCamera else { return }
            pendingCamera = nil
            capture.start(camera, displayFPS: window.windowScene?.screen.maximumFramesPerSecond ?? 60) { [weak self] in
                self?.orient()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            preview.frame = bounds
            CATransaction.commit()
            orient()
        }

        func orient() {
            guard let angle = rotation?.videoRotationAngleForHorizonLevelPreview,
                  let connection = preview.connection, connection.videoRotationAngle != angle,
                  connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
        }
    }

    func makeUIView(context: Context) -> Surface {
        let view = Surface()
        view.clipsToBounds = true
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { return view }
        view.preview.session = view.capture.session
        view.preview.videoGravity = .resizeAspectFill
        view.layer.addSublayer(view.preview)
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        blur.frame = view.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(blur)
        // Fade the opaque cover only. The blur must stay fully opaque even on the first frame.
        view.cover.backgroundColor = UIColor(white: 0.19, alpha: 1)
        view.cover.frame = view.bounds
        view.cover.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(view.cover)
        view.readiness = view.preview.observe(\.isPreviewing, options: [.new]) { [weak view] _, _ in
            Task { @MainActor in
                guard let view else { return }
                view.cover.layer.removeAllAnimations()
                if view.preview.isPreviewing {
                    view.orient()
                    UIView.animate(withDuration: 0.18) { view.cover.alpha = 0 }
                } else {
                    view.cover.alpha = 1
                }
            }
        }
        view.rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: view.preview)
        view.observation = view.rotation?.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak view] _, _ in
            Task { @MainActor in view?.orient() }
        }
        view.pendingCamera = camera
        return view
    }

    func updateUIView(_ view: Surface, context: Context) {}
    static func dismantleUIView(_ view: Surface, coordinator: ()) { view.capture.stop() }
}

// Keep the recognizer stationary while both full-screen navigation stacks move.
private struct PagePan: UIGestureRecognizerRepresentable {
    let width: CGFloat
    let sign: CGFloat
    let current: Int
    let last: Int
    @Binding var progress: CGFloat
    @Binding var endStretch: CGFloat
    let turn: (Int) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let x = pan.translation(in: nil).x * sign
        let step = x > 0 ? -1 : 1
        let target = current + step
        let distance = abs(x)
        let settings = current == -1 || target == -1
        let valid = target >= -1 && target <= last
        if pan.state == .ended || pan.state == .cancelled || pan.state == .failed {
            withAnimation(.spring(duration: 0.34, bounce: 0.28)) { endStretch = 0 }
        }
        switch pan.state {
        case .began, .changed:
            endStretch = target > last ? NoteSwitchMotion.endStretch(distance: distance, width: width) : 0
            let amount = SettingsPull.progress(distance: distance, width: width, exiting: target != -1)
            progress = valid ? -CGFloat(step) * amount : 0
        case .ended:
            let predicted = distance - CGFloat(step) * pan.velocity(in: nil).x * sign * 0.15
            let commit = settings
                ? SettingsPull.commits(distance: distance, predicted: predicted, width: width, exiting: current == -1)
                : distance > 12 && predicted > width * 0.3
            if valid && commit { turn(step) }
            progress = 0
        default:
            progress = 0
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: nil)
            return abs(velocity.x) > abs(velocity.y) * 1.35
        }
    }
}
