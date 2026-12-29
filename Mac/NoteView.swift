import AppKit
import SwiftUI
import Combine

@MainActor @Observable
final class NotePresentation {
    var showingSettings = false
    var historyPage: UUID?
    var resizeForHistory: (Bool) -> CGRect = { _ in .zero }
}

struct NoteView: View {
    @ObservedObject var store: NoteStore
    let presentation: NotePresentation
    let swipes: PassthroughSubject<NoteWindow.Swipe, Never>
    let settings: SettingsView
    let close: () -> Void

    // Settings participates in paging without creating a stored or synced note.
    private var pageIDs: [NotePageID] { [.settings] + store.notes.map { .note($0.id) } }
    private var selectedPage: NotePageID {
        presentation.showingSettings ? .settings : store.selectedID.map(NotePageID.note) ?? .settings
    }

    private func neighbor(_ direction: NoteNavigationDirection) -> NotePageID? {
        selectedPage.neighbor(direction, in: pageIDs)
    }

    @State private var showingOptions = false
    @State private var pickingImage = false
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var expanded = false
    @State private var editorRect: CGRect = .zero
    @State private var closing = false

    private var toolbarScheme: ColorScheme {
        !presentation.showingSettings && store.selectedNote.map { store.surface(for: $0).tint == .black } == true
            ? .dark : colorScheme
    }

    private var browsing: Bool { presentation.historyPage != nil }

    var body: some View {
        GeometryReader { geo in
            let bounds = CGRect(origin: .zero, size: geo.size)
            let start = browsing && !editorRect.isEmpty ? editorRect : bounds
            let frame = expanded ? bounds : start
            let inset = min(126, bounds.height * 0.206)
            let paper = expanded ? bounds.insetBy(dx: 48, dy: inset) : start
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.window, style: .continuous)
            ZStack(alignment: .topLeading) {
                if browsing {
                    VisualEffectView(material: .hudWindow)
                        .overlay(Color.black.opacity(0.15))
                        .clipShape(shape)
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                        .opacity(expanded ? 1 : 0)
                }
                pages
                    .frame(width: paper.width, height: paper.height)
                    .clipShape(shape)
                    .position(x: paper.midX, y: paper.midY)
                    .modifier(HistoryFade(progress: expanded ? 1 : 0, range: 0.25...0.72, reverse: true))
                    .allowsHitTesting(!browsing)
                    .accessibilityHidden(browsing)
                if let id = presentation.historyPage {
                    HistoryBrowser(store: store, page: id, paper: paper, inset: inset,
                                   expanded: expanded, swipes: swipes, back: exitHistory)
                        .allowsHitTesting(expanded)
                        .onAppear {
                            withAnimation(reduceMotion ? nil : .spring(duration: 0.44, bounce: 0.08)) {
                                expanded = true
                            }
                        }
                }
                closeControl
                    .environment(\.colorScheme, toolbarScheme)
                    .padding(.top, frame.minY + Theme.Spacing.xl)
                    .padding(.leading, frame.minX + Theme.Spacing.xl)
            }
            .frame(width: bounds.width, height: bounds.height, alignment: .topLeading)
        }
            .onReceive(swipes) { event in
                guard presentation.historyPage == nil else { return }
                switch event {
                case .history: break
                case .preview(let travel): previewSwipe(travel)
                case .commit(let direction):
                    switch neighbor(direction) {
                    case .settings: presentation.showingSettings = true
                    case .note(let id):
                        if let note = store.notes.first(where: { $0.id == id }) { select(note) }
                    case nil: previewSwipe(nil)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .pageExtras(store: store, pickingImage: $pickingImage)
            .dropDestination(for: URL.self) { urls, _ in
                guard presentation.historyPage == nil, !presentation.showingSettings, let id = store.selectedID else { return false }
                let files = urls.filter(\.isFileURL)
                for url in files { store.attach(to: id) { try $0.save(file: url) } }
                return !files.isEmpty
            }
            .contentShape(Rectangle())
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.window, style: .continuous))
    }

    private var closeControl: some View {
        Button {
            if browsing { exitHistory() } else { close() }
        } label: {
            ZStack {
                Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                    .rotationEffect(.degrees(expanded && !reduceMotion ? -35 : 0))
                    .modifier(HistoryFade(progress: expanded ? 1 : 0, range: 0.2...0.48, reverse: true))
                Text("Cancel").font(.system(size: 12, weight: .semibold))
                    .fixedSize()
                    .modifier(HistoryFade(progress: expanded ? 1 : 0, range: 0.5...0.85))
            }
            .frame(width: expanded ? 72 : Theme.Size.noteToolbarButton,
                   height: expanded ? 38 : Theme.Size.noteToolbarButton)
            .clipShape(Capsule()).contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .glassEffect(.regular.interactive(), in: Capsule())
        .accessibilityLabel(expanded ? "Cancel" : "Close Notes")
        .help(expanded ? "Cancel" : "Close Notes")
        .overlay {
            if !browsing { CloseButtonMouseTarget(close: close).accessibilityHidden(true) }
        }
        .keyboardShortcut(browsing ? .cancelAction : KeyboardShortcut("w", modifiers: .command))
    }

    private func openHistory() {
        guard let id = store.selectedID, !browsing else { return }
        slide = nil
        displayedID = selectedPage
        store.checkpoint(id)
        store.pruneHistory()
        editorRect = presentation.resizeForHistory(true)
        presentation.historyPage = id
    }

    private func exitHistory() {
        guard browsing, !closing else { return }
        closing = true
        withAnimation(reduceMotion ? nil : .spring(duration: 0.36, bounce: 0.04),
                      completionCriteria: .logicallyComplete) {
            expanded = false
        } completion: {
            _ = presentation.resizeForHistory(false)
            presentation.historyPage = nil
            closing = false
            store.requestEditorFocus()
        }
    }

    private struct Slide {
        let from: NotePageID
        let to: NotePageID
        var atEdge: Bool { from == to }
        let direction: CGFloat
        var fraction: CGFloat = 0
        var release: Date?
        var cancelled = false

        var duration: TimeInterval {
            if atEdge { return 0.34 }
            if cancelled { return 0.19 * sqrt(fraction) }
            return (to == .settings ? 0.43 : 0.32) * sqrt(1 - fraction)
        }

        func progress(at date: Date) -> CGFloat {
            guard let release else { return fraction }
            let t = min(1, max(0, date.timeIntervalSince(release) / max(duration, 0.001)))
            if atEdge {
                // A damped return crosses the resting position once before settling.
                return fraction * pow(1 - t, 3) * cos(2 * .pi * t)
            }
            let remaining = pow(1 - t, 3)
            return cancelled ? fraction * remaining : 1 - (1 - fraction) * remaining
        }
    }

    @State private var slide: Slide?
    @State private var displayedID: NotePageID?
    @State private var requestedDirection: CGFloat?
    @Environment(\.displayScale) private var scale

    private func previewSwipe(_ travel: CGFloat?) {
        guard !reduceMotion else { return }
        let from = selectedPage
        guard let travel else {
            if var current = slide, current.release == nil {
                current.cancelled = true
                current.release = Date()
                slide = current
            }
            return
        }
        let d: CGFloat = travel < 0 ? 1 : -1
        let to = neighbor(d > 0 ? .next : .previous) ?? from
        let travelMagnitude = abs(travel)
        var fraction = min(1, travelMagnitude)
        if to == from {
            fraction = 0.12 * travelMagnitude / (0.35 + travelMagnitude)
        } else if to == .settings {
            // Resist the initial pull into Settings, then catch up over a full swipe.
            fraction *= 0.65 + 0.35 * fraction
        }
        slide = Slide(from: from, to: to, direction: d, fraction: fraction)
    }

    private func switchPage(from old: NotePageID, to new: NotePageID) {
        defer { displayedID = new; requestedDirection = nil }
        let pages = pageIDs
        guard !reduceMotion, let a = pages.firstIndex(of: old), let b = pages.firstIndex(of: new) else {
            slide = nil
            return
        }
        let direction = requestedDirection ?? (b > a ? 1 : -1)
        let continuing = slide?.from == old && slide?.to == new && slide?.direction == direction && slide?.release == nil
        slide = Slide(from: old, to: new, direction: direction,
                      fraction: continuing ? slide?.fraction ?? 0 : 0, release: Date())
    }

    private var pages: some View {
        GeometryReader { geometry in
            let motion = reduceMotion ? nil : slide
            let ids = motion.map { $0.atEdge ? [$0.from] : [$0.from, $0.to] } ?? [displayedID ?? selectedPage]
            TimelineView(.animation(paused: motion?.release == nil)) { time in
                let width = geometry.size.width
                let progress = motion?.progress(at: time.date) ?? 0
                let travel = motion.map { -$0.direction * progress * width } ?? 0
                let offset = (travel * scale).rounded() / scale
                let atEdge = motion?.atEdge == true
                // Keep both TextKit views alive through release and move the pair on one pixel grid.
                ZStack {
                    ForEach(ids, id: \.self) { id in
                        let active = id == selectedPage
                        page(id, moving: motion != nil && !atEdge, active: active, stretch: atEdge ? offset : 0)
                            .frame(width: width, height: geometry.size.height)
                            .clipped()
                            .allowsHitTesting(active)
                            .accessibilityHidden(!active)
                            .offset(x: id == motion?.to && !atEdge ? (motion?.direction ?? 0) * width : 0)
                            .transition(.identity)
                    }
                }
                .offset(x: atEdge ? 0 : offset)
                .overlay(alignment: .top) {
                    editorToolbar(settingsFraction: settingsFraction(for: motion, progress: progress))
                        .environment(\.colorScheme, toolbarScheme)
                }
            }
        }
        .onAppear { displayedID = selectedPage }
        .onChange(of: selectedPage, switchPage)
        .onChange(of: reduceMotion) { if reduceMotion { slide = nil } }
        .task(id: slide?.release) {
            guard let current = slide, let release = current.release else { return }
            try? await Task.sleep(for: .seconds(max(0, current.duration + release.timeIntervalSinceNow)))
            if !Task.isCancelled && slide?.release == release { slide = nil }
        }
    }

    @ViewBuilder
    private func page(_ id: NotePageID, moving: Bool, active: Bool, stretch: CGFloat) -> some View {
        switch id {
        case .settings:
            settings.offset(x: stretch)
                .background(colorScheme == .dark ? Color.black : Color.white)
        case .note(let noteID):
            if let note = store.notes.first(where: { $0.id == noteID }) {
                NotePage(store: store, note: note, active: active && !browsing, moving: moving, stretch: stretch, navigate: navigate)
            }
        }
    }

    private func settingsFraction(for motion: Slide?, progress: CGFloat) -> CGFloat {
        guard let motion, !motion.atEdge else { return presentation.showingSettings ? 1 : 0 }
        if motion.to == .settings { return progress }
        if motion.from == .settings { return 1 - progress }
        return 0
    }

    private func editorToolbar(settingsFraction: CGFloat) -> some View {
        ZStack {
            GeometryReader { bounds in
                let width = bounds.size.width
                ZStack {
                    if settingsFraction < 1 {
                        NotePagination(notes: store.notes, selectedID: store.selectedID, select: select)
                            .offset(x: width * settingsFraction)
                            .allowsHitTesting(!presentation.showingSettings)
                            .accessibilityHidden(presentation.showingSettings)
                    }
                    if settingsFraction > 0 {
                        Image(systemName: "gearshape")
                            .font(.system(size: 15, weight: .medium))
                            .accessibilityLabel("Settings")
                            .accessibilityHidden(!presentation.showingSettings)
                            .offset(x: (width + Theme.Size.noteEmojiMarker) / 2 * (settingsFraction - 1))
                    }
                }
                .frame(width: width, height: bounds.size.height)
                .clipped()
            }
            .frame(height: Theme.Size.noteEmojiMarker)
            .padding(.horizontal, Theme.Size.noteToolbarTitleInset)

            HStack {
                Spacer(minLength: 0)

                if presentation.showingSettings {
                    toolbarButton("chevron.right", label: "Show Notes") { presentation.showingSettings = false }
                } else {
                    toolbarButton("ellipsis", label: "Note Options") {
                        showingOptions.toggle()
                    }
                    .contextMenu {
                        Button("Add Image…", systemImage: "photo.badge.plus") { pickingImage = true }
                        Button("Settings…", systemImage: "gearshape") { presentation.showingSettings = true }
                    }
                    .popover(isPresented: $showingOptions, attachmentAnchor: .rect(.bounds), arrowEdge: .bottom) {
                        NoteOptionsPanel(store: store,
                            history: openHistory)
                    }
                }
            }
            .padding(.horizontal, Theme.Spacing.xl)
        }
        .padding(.top, Theme.Spacing.xl)
        .frame(height: Theme.Size.noteToolbarHeight, alignment: .top)
    }

    private func toolbarButton(_ symbol: String, label: LocalizedStringKey,
                               action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: Theme.Size.noteToolbarButton, height: Theme.Size.noteToolbarButton)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .glassEffect(.regular.interactive(), in: Circle())
        .accessibilityLabel(Text(label))
        .help(Text(label))
    }

    private func select(_ note: SpotterNote) {
        guard presentation.historyPage == nil else { return }
        presentation.showingSettings = false
        store.select(note)
        store.requestEditorFocus()
    }

    private func navigate(_ direction: NoteNavigationDirection) {
        guard presentation.historyPage == nil else { return }
        requestedDirection = direction == .next ? 1 : -1
        _ = store.selectAdjacent(direction)
    }
}

/// Leave keyboard and accessibility activation to the SwiftUI button underneath.
private struct CloseButtonMouseTarget: NSViewRepresentable {
    let close: () -> Void

    func makeNSView(context: Context) -> Target { Target() }

    func updateNSView(_ view: Target, context: Context) {
        view.close = close
    }

    final class Target: NSView {
        var close: (() -> Void)?
        private var press: NSEvent?

        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            press = event
        }

        override func mouseDragged(with event: NSEvent) {
            guard let press else { return }
            let start = press.locationInWindow
            let point = event.locationInWindow
            guard hypot(point.x - start.x, point.y - start.y) >= 4 else { return }
            self.press = nil
            window?.performDrag(with: press)
        }

        override func mouseUp(with event: NSEvent) {
            guard press != nil else { return }
            press = nil
            if NSBezierPath(ovalIn: bounds).contains(convert(event.locationInWindow, from: nil)) {
                close?()
            }
        }
    }
}

private struct NotePage: View {
    @ObservedObject var store: NoteStore
    let note: SpotterNote
    let active: Bool
    let moving: Bool
    let stretch: CGFloat
    let navigate: (NoteNavigationDirection) -> Void
    var preview = false
    @State private var focus = NoteEditorFocus()
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(\.displayScale) private var scale

    private var appearance: NoteAppearance { store.appearance(for: note.id) }
    private var glassTint: NoteTint? { appearance.background == .plain ? note.tint : nil }
    private var needsTextShadow: Bool { !reduceTransparency && appearance.background == .transparent }

    var body: some View {
        editorContent
            .padding(.top, Theme.Size.noteToolbarHeight)
            .overlay(alignment: .leading) {
                if appearance.background == .linedPaper {
                    let stroke = NotePaperRules.strokeWidth(scale: scale)
                    Rectangle()
                        .fill(Theme.Colors.notePaperMargin)
                        .frame(width: stroke)
                        .offset(x: NotePaperRules.snapped(NotePaperLayout.marginX, scale: scale) - stroke / 2)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .offset(x: stretch)
            .background(surface.allowsHitTesting(false))
            .transformEnvironment(\.colorScheme) { if glassTint == .black { $0 = .dark } }
    }

    private var surface: some View {
        let style = appearance.background
        return ZStack {
            if style == .linedPaper {
                LinedPaperFill(color: appearance.linedPaperColor ?? .white)
            } else if style.isPaper {
                Theme.Colors.notePaperBackground
            } else if reduceTransparency {
                Color(nsColor: .windowBackgroundColor)
            } else if style == .plain {
                ZStack {
                    VisualEffectView(material: .hudWindow, blending: .behindWindow)
                    Color.clear.glassEffect(.regular, in: .rect(cornerRadius: moving ? 0 : Theme.Radius.window))
                }
                .opacity(0.7)
            } else {
                Color.primary.opacity(1.0 / 255)
            }
            if glassTint == .black {
                BlackGlassWash(strength: appearance.glassStrength)
            } else if style == .plain {
                Rectangle()
                    .fill(Theme.Colors.noteTintWash(glassTint, strength: appearance.glassStrength, paper: false))
                    .animation(reduceMotion || moving ? nil : NoteAppearancePanel.tintAnimation, value: glassTint)
            }
            if style.isPaper { NotebookTexture(style: style) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var editorContent: some View {
        VStack(spacing: 0) {
            Group {
                if preview {
                    Text(note.title).font(.system(size: 24, weight: .bold)).lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    NoteTitleLine(title: note.title, tint: glassTint, focus: focus,
                                  setTitle: { store.setTitle($0, for: note.id) })
                }
            }
            .padding(.horizontal, Theme.Spacing.xxl)
            // The toolbar already leaves 4 pt below its buttons and the editor has a 6 pt inset.
            .padding(.top, Theme.Spacing.xl)
            .padding(.bottom, Theme.Spacing.sm)
            .shadow(color: needsTextShadow ? Theme.Colors.textHalo : .clear, radius: 1.5)
            PageImages(store: store, note: note, readOnly: preview).padding(.horizontal, Theme.Spacing.xxl)
            NoteMarkdownEditor(
                text: preview ? .constant(note.content) : Binding(get: { note.content }, set: { store.updateContent($0, for: note.id) }),
                noteID: note.id,
                tint: glassTint,
                background: appearance.background, showsTextShadow: needsTextShadow,
                focusRequest: store.editorFocusRequest,
                active: active,
                positions: preview ? nil : store.positions, focus: focus,
                onPasteImage: preview ? nil : { data in store.attach(to: note.id) { try $0.save(data) } },
                onPasteFile: preview ? nil : { url in store.attach(to: note.id) { try $0.save(file: url) } },
                onNavigate: navigate)
            .frame(maxHeight: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// The editor moves away from the pointer during a swipe. Track the entire
/// gesture in the stationary window, including release and trailing momentum.
final class NoteWindow: NSWindow {
    private var editorFrame: NSRect?

    func resizeForHistory(_ open: Bool) -> CGRect {
        if open, editorFrame == nil, let bounds = screen?.visibleFrame {
            makeFirstResponder(nil)
            let original = frame
            editorFrame = original
            tracker = NoteSwipeTracker()
            setFrameAutosaveName("")
            let width = min(bounds.width, max(475, frame.width))
            let height = min(bounds.height, max(613, frame.height))
            let x = max(bounds.minX, min(frame.midX - width / 2, bounds.maxX - width))
            let y = max(bounds.minY, min(frame.midY - height / 2, bounds.maxY - height))
            minSize = NSSize(width: 360, height: 360)
            setFrame(NSRect(x: x, y: y, width: width, height: height), display: false)
            // AppKit measures from the bottom, SwiftUI from the top.
            return CGRect(x: original.minX - frame.minX, y: frame.maxY - original.maxY,
                          width: original.width, height: original.height)
        } else if !open, let original = editorFrame {
            editorFrame = nil
            minSize = NSSize(width: Theme.Size.noteWindowMinimumWidth, height: Theme.Size.noteWindowMinimumHeight)
            setFrame(original, display: false)
            setFrameAutosaveName("HexjotNotes")
        }
        return .zero
    }

    enum Swipe {
        case history(CGFloat)
        case preview(CGFloat?)
        case commit(NoteNavigationDirection)
    }

    let swipes = PassthroughSubject<Swipe, Never>()
    private var tracker = NoteSwipeTracker()

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, handleScroll(event) { return }
        super.sendEvent(event)
    }

    private func handleScroll(_ event: NSEvent) -> Bool {
        if editorFrame != nil {
            let hit = contentView?.hitTest(event.locationInWindow)
            if let scroll = hit?.enclosingScrollView,
               let document = scroll.documentView, document.frame.height > scroll.contentSize.height + 1,
               event.locationInWindow.x < frame.width - 48 { return false }
            let dy = event.scrollingDeltaY
            guard abs(dy) > abs(event.scrollingDeltaX) else { return false }
            swipes.send(.history(event.hasPreciseScrollingDeltas ? -dy / 100 : (dy < 0 ? 1 : -1)))
            return true
        }
        let phase = Self.swipePhase(of: event)
        if phase == .began {
            if tracker.horizontalTravel != nil { swipes.send(.preview(nil)) }
            tracker = NoteSwipeTracker()
            guard event.hasPreciseScrollingDeltas, let contentView,
                  event.locationInWindow.y < contentView.bounds.height - Theme.Size.noteToolbarHeight
            else { return false }
            // Leave horizontal attachment strips to their own scroll views.
            let hit = contentView.hitTest(event.locationInWindow)
            if let scroll = hit?.enclosingScrollView, scroll.hasHorizontalScroller { return false }
        }
        let width = max(1, frame.width)
        let dragging = tracker.horizontalTravel != nil
        let outcome = tracker.handle(
            phase: phase, deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
            isDirectionInverted: event.isDirectionInvertedFromDevice, time: event.timestamp, width: width)
        if let direction = outcome.navigation {
            swipes.send(.commit(direction))
        } else if dragging && tracker.horizontalTravel == nil {
            swipes.send(.preview(nil))
        } else if let travel = tracker.horizontalTravel, phase == .changed || phase == .began {
            swipes.send(.preview(travel / width))
        }
        return outcome.consumesEvent
    }

    private static func swipePhase(of event: NSEvent) -> NoteSwipePhase {
        if event.momentumPhase != [] { return .momentum }
        let phase = event.phase
        if phase.contains(.began) { return .began }
        if phase.contains(.ended) { return .ended }
        if phase.contains(.cancelled) { return .cancelled }
        if phase.contains(.changed) || phase.contains(.stationary) { return .changed }
        return .idle
    }
}

// Drive the fades from the same spring as the glass and paper so a quick
// reversal doesn't leave delayed toolbar animations running.
private struct HistoryFade: ViewModifier, Animatable {
    var progress: CGFloat
    let range: ClosedRange<CGFloat>
    var reverse = false

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let value = min(1, max(0, (progress - range.lowerBound) / (range.upperBound - range.lowerBound)))
        content.opacity(reverse ? 1 - value : value)
    }
}

private struct HistoryBrowser: View {
    @ObservedObject var store: NoteStore
    let page: UUID
    let paper: CGRect
    let inset: CGFloat
    let expanded: Bool
    let swipes: PassthroughSubject<NoteWindow.Swipe, Never>
    @State private var restoring: [NoteVersion]?
    @State private var fraction: CGFloat = 0
    @State private var settle: Task<Void, Never>?
    let back: () -> Void
    @State private var selection: UUID?
    @State private var query = ""
    @State private var searching = false
    @FocusState private var searchFocus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var versions: [NoteVersion] {
        var previous = store.notes.first { $0.id == page }
        return store.history.filter { version in
            guard version.note.id == page else { return false }
            defer { previous = version.note }
            guard previous?.sameContents(as: version.note) != true else { return false }
            return query.isEmpty || version.note.title.localizedStandardContains(query)
                || version.note.content.localizedStandardContains(query)
        }
    }

    var body: some View {
        let entries = restoring ?? versions
        let index = entries.firstIndex { $0.id == selection } ?? 0
        let current = entries.isEmpty ? nil : entries[index]
        let position = CGFloat(index) + fraction
        let visible = max(0, index - 1)..<min(entries.count, index + 3)
        ZStack {
            if !entries.isEmpty {
                ForEach(Array(entries[visible].enumerated()), id: \.element.id) { offset, version in
                    let i = visible.lowerBound + offset
                    let shape = RoundedRectangle(cornerRadius: Theme.Radius.window, style: .continuous)
                    NotePage(store: store, note: version.note, active: false, moving: false,
                             stretch: 0, navigate: { _ in }, preview: true)
                        .background(.background)
                        .clipShape(shape)
                        .shadow(color: .black.opacity(0.21), radius: 16, y: 4)
                        .frame(width: paper.width, height: paper.height)
                        .modifier(VersionDepth(distance: CGFloat(i) - (reduceMotion ? CGFloat(index) : position), reduced: reduceMotion))
                        .position(x: paper.midX, y: paper.midY)
                        .zIndex(Double(entries.count - i))
                        .allowsHitTesting(i == index)
                        .accessibilityHidden(i != index)
                        .transition(.opacity)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .modifier(HistoryFade(progress: expanded ? 1 : 0, range: 0.24...0.7))
        .overlay {
            ZStack {
                if let current {
                    if entries.count > 1 {
                        VersionRail(index: index, position: position, count: entries.count) { target, snap in
                            move(to: target, entries: entries, snap: snap)
                        }
                        .frame(width: 40, height: 196)
                        .padding(.trailing, 4)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .offset(x: expanded ? 0 : 12)
                    }
                    Button {
                        // Restoring changes the history list. Keep the chosen sheet
                        // in place until it has expanded back into the editor.
                        restoring = entries
                        store.restore(current)
                        if store.imageError == nil { back() } else { restoring = nil }
                    } label: {
                        Text("Revert").font(.system(size: 12, weight: .semibold))
                            .frame(minWidth: 70, minHeight: 38).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, max(12, (inset - 46) / 2))
                    .offset(y: expanded ? 0 : 16)
                } else {
                    ContentUnavailableView(query.isEmpty ? "No Earlier Versions" : "No Results",
                                           systemImage: "clock.arrow.circlepath")
                }
                ZStack {
                    if searching {
                        TextField("Search versions", text: $query).focused($searchFocus)
                            .onAppear { searchFocus = true }
                            .padding(.horizontal, 82)
                    } else if let current {
                        VStack(spacing: 1) {
                            Text(current.date, format: .verbatim("\(year: .twoDigits)/\(month: .twoDigits)/\(day: .twoDigits)",
                                                                  locale: .current, timeZone: .current, calendar: .current))
                                .fontWeight(.semibold)
                            Text(current.date, format: .verbatim("\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
                                                                  locale: .current, timeZone: .current, calendar: .current))
                        }
                        .font(.system(size: 12)).monospacedDigit().foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.25), radius: 2)
                        .contentTransition(.numericText(value: -Double(index)))
                    }
                }
                .frame(height: 38)
                .padding(12)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .modifier(HistoryFade(progress: expanded ? 1 : 0, range: 0.68...1))
        }
        .background {
            Button("Search versions") { searching = true; searchFocus = true }
                .keyboardShortcut("f", modifiers: .command).opacity(0).accessibilityHidden(true)
        }
        .onAppear { selection = current?.id }
        .onDisappear { settle?.cancel() }
        .onChange(of: query) { fraction = 0; selection = entries.first?.id }
        .onReceive(swipes) { event in
            guard expanded, case .history(let delta) = event else { return }
            move(to: position + delta, entries: entries, snap: false)
            settle = Task { @MainActor in
                do { try await Task.sleep(for: .milliseconds(110)) } catch { return }
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { fraction = 0 }
            }
        }
    }

    private func move(to target: CGFloat, entries: [NoteVersion], snap: Bool) {
        settle?.cancel()
        guard !entries.isEmpty else { return }
        let value = min(CGFloat(entries.count - 1), max(0, target))
        let index = Int(value.rounded())
        withAnimation(reduceMotion ? nil : .interactiveSpring(duration: snap ? 0.24 : 0.14, extraBounce: 0)) {
            selection = entries[index].id
            fraction = snap ? 0 : value - CGFloat(index)
        }
    }
}

// A single continuous distance drives both directions, including mid-drag reversals.
private struct VersionDepth: ViewModifier, Animatable {
    var distance: CGFloat
    let reduced: Bool
    nonisolated var animatableData: CGFloat {
        get { distance }
        set { distance = newValue }
    }

    func body(content: Content) -> some View {
        let behind = min(2, max(0, distance))
        let front = min(1, max(0, -distance))
        content
            .scaleEffect(reduced ? 1 : 1 - 0.143 * behind + 0.046 * front)
            .rotation3DEffect(.degrees(reduced ? 0 : -7 * front), axis: (1, 0, 0))
            .offset(y: reduced ? 0 : -38 * behind + front * (76 + 24 * front))
            .opacity(reduced ? (distance == 0 ? 1 : 0) :
                max(0, min(1, 2 - behind) * (1 - behind * 0.12) * (1 - front * 1.48)))
    }
}

private struct VersionRail: View {
    let index: Int
    let position: CGFloat
    let count: Int
    let select: (CGFloat, Bool) -> Void
    @State private var origin: CGFloat?

    var body: some View {
        ZStack(alignment: .trailing) {
            ForEach(-7...7, id: \.self) { tick in
                let offset = (CGFloat(tick) + position - CGFloat(index)) * HistoryScrub.spacing
                Rectangle().fill(.white)
                    .frame(width: 16, height: 2)
                    .opacity(max(0, 0.65 - abs(offset) / 145))
                    .offset(y: offset)
            }
            Rectangle().fill(.white).frame(width: 24, height: 2)
        }
        .padding(.trailing, 4)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
            let start = origin ?? position
            origin = start
            select(HistoryScrub.position(start: start, translation: drag.translation.height, count: count), false)
        }.onEnded { drag in
            let delta = abs(drag.translation.height) < 3 ? drag.location.y - 98 : drag.translation.height
            select(HistoryScrub.position(start: origin ?? position, translation: delta, count: count), true)
            origin = nil
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Version History")
        .accessibilityValue("\(index + 1) / \(count)")
        .accessibilityAdjustableAction { direction in
            select(CGFloat(index + (direction == .increment ? 1 : -1)), true)
        }
    }
}
