import AppKit
import SwiftUI
import Combine

@MainActor @Observable
final class NotePresentation {
    var showingSettings = false
    var historyPage: UUID?
    var resizeForHistory: (Bool) -> Void = { _ in }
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

    var body: some View {
        ZStack {
            if let id = presentation.historyPage {
                HistoryBrowser(store: store, page: id) { setHistory(nil) }
                    .transition(.opacity)
            } else {
                pages.transition(.scale(scale: 0.85).combined(with: .opacity))
            }
        }
            .onReceive(swipes) { event in
                guard presentation.historyPage == nil else { return }
                switch event {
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

    private func setHistory(_ id: UUID?) {
        slide = nil
        displayedID = selectedPage
        if let id {
            store.checkpoint(id)
            store.pruneHistory()
        }
        presentation.resizeForHistory(id != nil)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
            presentation.historyPage = id
        }
        if id == nil { store.requestEditorFocus() }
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
                NotePage(store: store, note: note, active: active, moving: moving, stretch: stretch, navigate: navigate)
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
                toolbarButton("xmark", label: "Close Notes", action: close)
                    .overlay { CloseButtonMouseTarget(close: close).accessibilityHidden(true) }
                    .keyboardShortcut("w", modifiers: .command)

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
                            history: { setHistory(store.selectedID) })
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
    }

    private var surface: some View {
        let style = appearance.background
        return ZStack {
            if style.isPaper {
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
            if style == .plain {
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

    func resizeForHistory(_ open: Bool) {
        if open, editorFrame == nil, let bounds = screen?.visibleFrame {
            makeFirstResponder(nil)
            editorFrame = frame
            setFrameAutosaveName("")
            let width = min(bounds.width, max(475, frame.width))
            let height = min(bounds.height, max(613, frame.height))
            let x = max(bounds.minX, min(frame.midX - width / 2, bounds.maxX - width))
            let y = max(bounds.minY, min(frame.midY - height / 2, bounds.maxY - height))
            minSize = NSSize(width: 360, height: 360)
            setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
        } else if !open, let original = editorFrame {
            editorFrame = nil
            minSize = NSSize(width: Theme.Size.noteWindowMinimumWidth, height: Theme.Size.noteWindowMinimumHeight)
            setFrame(original, display: true)
            setFrameAutosaveName("HexjotNotes")
        }
    }

    enum Swipe {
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

private struct HistoryBrowser: View {
    @ObservedObject var store: NoteStore
    let page: UUID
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
        let entries = versions
        let index = entries.firstIndex { $0.id == selection } ?? 0
        let current = entries.isEmpty ? nil : entries[index]
        GeometryReader { geo in
            let inset = min(126, geo.size.height * 0.206)
            ZStack {
                VisualEffectView(material: .hudWindow)
                Color.black.opacity(0.15)
                if let current {
                    let shape = RoundedRectangle(cornerRadius: Theme.Radius.window, style: .continuous)
                    NotePage(store: store, note: current.note, active: false, moving: false,
                             stretch: 0, navigate: { _ in }, preview: true)
                        .id(current.id)
                        .background(.background)
                        .clipShape(shape)
                        .shadow(color: .black.opacity(0.21), radius: 16, y: 4)
                        .background {
                            if entries.count > 1 {
                                shape.fill(.background).opacity(0.9)
                                    .padding(.horizontal, 28).offset(y: -12)
                            }
                        }
                        .transition(.opacity)
                        .padding(.horizontal, 48)
                        .padding(.vertical, inset)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: current.id)
                    if entries.count > 1 {
                        VersionRail(index: index, count: entries.count) { selection = entries[$0].id }
                            .frame(width: 40, height: 196)
                            .padding(.trailing, 4)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    Button {
                        store.restore(current)
                        if store.imageError == nil { back() }
                    } label: {
                        Text("Revert").font(.system(size: 12, weight: .semibold))
                            .frame(minWidth: 70, minHeight: 38).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, max(12, (inset - 46) / 2))
                } else {
                    ContentUnavailableView(query.isEmpty ? "No Earlier Versions" : "No Results",
                                           systemImage: "clock.arrow.circlepath")
                }
                HStack {
                    Button {
                        if searching { searching = false; query = "" } else { back() }
                    } label: {
                        Image(systemName: "chevron.left").font(.system(size: 14, weight: .medium))
                            .frame(width: 36, height: 36).contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: Circle())
                    .accessibilityLabel("Back")
                    .keyboardShortcut(.cancelAction)
                    Spacer()
                }
                .overlay {
                    if searching {
                        TextField("Search versions", text: $query).focused($searchFocus)
                            .onAppear { searchFocus = true }
                            .padding(.horizontal, 50)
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
                    }
                }
                .padding(12)
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .background {
            Button("Search versions") { searching = true; searchFocus = true }
                .keyboardShortcut("f", modifiers: .command).opacity(0).accessibilityHidden(true)
        }
        .onAppear { selection = selection ?? current?.id }
    }
}

private struct VersionRail: View {
    let index: Int
    let count: Int
    let select: (Int) -> Void
    @State private var origin: Int?
    @State private var displacement: CGFloat = 0

    var body: some View {
        ZStack(alignment: .trailing) {
            ForEach(-7...7, id: \.self) { tick in
                let offset = CGFloat(tick) * 14 + displacement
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
            let start = origin ?? index
            origin = start
            let delta = drag.translation.height
            let next = HistoryScrub.index(start: start, translation: delta, count: count)
            displacement = max(-7, min(7, delta - CGFloat(next - start) * 14))
            if next != index { select(next) }
        }.onEnded { drag in
            if abs(drag.translation.height) < 3 {
                select(HistoryScrub.index(start: origin ?? index, translation: drag.location.y - 98, count: count))
            }
            origin = nil
            displacement = 0
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Version History")
        .accessibilityValue("\(index + 1) / \(count)")
        .accessibilityAdjustableAction { direction in
            select(min(count - 1, max(0, index + (direction == .increment ? 1 : -1))))
        }
    }
}
