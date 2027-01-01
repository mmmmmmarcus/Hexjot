import SwiftUI
#if os(iOS)
import AVFoundation
#endif

struct NoteOptionsPanel: View {
    @ObservedObject var store: NoteStore
    #if os(iOS)
    let clear: (SpotterNote) -> Void
    #endif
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
                    #if os(iOS)
                    if let note = store.selectedNote { clear(note) }
                    #else
                    if let id = store.selectedID { store.clear(id) }
                    #endif
                }
                .disabled(store.selectedNote?.canClear != true)
                actionRow("Time Machine…", icon: "clock.arrow.circlepath", action: history)
            }
        }
        #if os(iOS)
        .font(.subheadline)
        .padding(16)
        .padding(.top, 8)
        .frame(maxWidth: .infinity)
        #else
        .font(.system(size: 13))
        .padding(16)
        .frame(width: 320)
        #endif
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
            #if os(iOS)
            .frame(minHeight: 44)
            #else
            .frame(height: 32)
            #endif
            .background(.primary.opacity(0.09), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// One live editor for the selected page, hosted in a popover on Mac and a sheet on iOS.
struct NoteAppearancePanel: View {
    @ObservedObject var store: NoteStore
    @Environment(\.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var style: NoteBackgroundStyle { store.backgroundStyle }
    private var tint: NoteTint? { store.selectedNote?.tint }

    #if os(iOS)
    @Environment(\.scenePhase) private var scene
    @State private var showCameraSettings = false
    @State private var pendingPage: UUID?
    @State private var requesting = false

    var body: some View {
        controls
            .alert("Dark Glass", isPresented: $showCameraSettings) {
                Button("Cancel", role: .cancel) {}
                Button("Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    pendingPage = store.selectedID
                    UIApplication.shared.open(url)
                }
            } message: {
                Text("Camera access is off. Allow access in Settings to use the live background.")
            }
            .onChange(of: scene) { _, phase in
                guard phase == .active, let page = pendingPage else { return }
                pendingPage = nil
                if page == store.selectedID, AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
                    store.setBackgroundStyle(.frosted)
                }
            }
    }

    // Commit only after permission is granted, so denial never changes the synced note.
    private func selectGlass() {
        guard !requesting, let page = store.selectedID else { return }
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .authorized {
            store.setBackgroundStyle(.frosted)
        } else if status == .notDetermined {
            requesting = true
            Task {
                defer { requesting = false }
                if await AVCaptureDevice.requestAccess(for: .video), store.selectedID == page {
                    store.setBackgroundStyle(.frosted)
                }
            }
        } else {
            showCameraSettings = true
        }
    }
    #else
    var body: some View { controls }
    #endif

    private func setTint(_ value: NoteTint?) {
        guard style == .plain else { return }
        guard let id = store.selectedID else { return }
        store.setTint(value, for: id)
    }

    private var customColor: Binding<Color> {
        Binding(
            get: { tint?.swatch ?? Color.accentColor },
            set: { color in
                let rgb = color.resolve(in: environment)
                func byte(_ v: Float) -> UInt8 { UInt8(clamping: Int((v * 255).rounded())) }
                setTint(.custom(byte(rgb.red), byte(rgb.green), byte(rgb.blue)))
            })
    }

    static let tintAnimation = Animation.timingCurve(0.25, 0.1, 0.25, 1, duration: 0.22)
    private static let capsuleAnimation = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.16)
    private static let sliderAnimation = Animation.timingCurve(0.23, 1, 0.32, 1, duration: 0.18)

    private var showsStrength: Bool { tint != nil && tint != .custom(255, 255, 255) }

    // Animate the actual space below the palette so the action rows follow the slider.
    private struct SliderReveal: ViewModifier, Animatable {
        nonisolated var progress: CGFloat
        nonisolated var animatableData: CGFloat {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            #if os(iOS)
            content
                .frame(height: 44)
                .frame(height: 44 * progress, alignment: .bottom)
                .clipped()
                .opacity(progress)
            #else
            content
                .frame(height: 20)
                .padding(.top, 20)
                .frame(height: 40 * progress, alignment: .bottom)
                .clipped()
                .opacity(progress)
            #endif
        }
    }

    private var controls: some View {
        VStack(spacing: 20) {
            HStack(spacing: 12) {
                preview(.plain, "Translucent") {
                    Color(white: 0.60).opacity(0.32)
                        .glassEffect(.regular, in: Self.card)
                        .overlay {
                            if tint == .black {
                                BlackGlassWash(strength: store.tintStrength)
                            } else {
                                LinearGradient(colors: [.black.opacity(0.60), .black.opacity(0.20)],
                                               startPoint: .top, endPoint: .bottom)
                            }
                        }
                }
                .contextMenu {
                    Button("Clear") { store.setBackgroundStyle(.transparent) }
                }
                preview(.linedPaper, "Lined") {
                    Canvas { context, size in
                        // Four half-point rules span 44 points from the first center to the last.
                        for row in 0..<4 {
                            let y = 10 + CGFloat(row) * 44 / 3
                            let rule = CGRect(x: 0, y: y - 0.25, width: size.width, height: 0.5)
                            context.fill(Path(rule), with: .color(store.linedPaperColor.lightRule))
                        }
                        let margin = CGRect(x: 19.5, y: 0, width: 1, height: size.height)
                        context.fill(Path(margin), with: .color(Color(red: 219/255, green: 42/255, blue: 10/255)))
                    }
                    .background(store.linedPaperColor.swatch)
                    .animation(reduceMotion ? nil : Self.tintAnimation, value: store.linedPaperColor)
                }
                preview(.blankPaper, "Blank") {
                    Color(red: 1, green: 236/255, blue: 213/255)
                        .overlay { Self.paperGrain.opacity(0.09) }
                        .overlay { Self.card.strokeBorder(.white.opacity(0.04), lineWidth: 4).blur(radius: 2) }
                }
                .contextMenu {
                    Button("Dots") { store.setBackgroundStyle(.dottedPaper) }
                    Button("Grid") { store.setBackgroundStyle(.gridPaper) }
                }
                preview(.frosted, "Dark Glass") {
                    LinearGradient(colors: [.teal, .indigo, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .overlay { FrostedWash() }
                        #if os(macOS)
                        .overlay { Image(systemName: "macwindow").foregroundStyle(.white) }
                        #endif
                }
            }
            if style == .plain {
                VStack(spacing: 0) {
                    HStack(spacing: 4) {
                        swatch(nil, .white)
                        ForEach(NoteTint.selectable, id: \.self) { item in
                            swatch(item, item.paletteColor)
                        }
                        let customSelected = tint.map { value in !NoteTint.selectable.contains(value) } ?? false
                        swatchShape(AngularGradient(colors: [.blue, .purple, .red, .yellow, .green, .cyan, .blue],
                                                    center: .center), selected: customSelected)
                            .overlay {
                                ColorPicker("Custom Tint", selection: customColor, supportsOpacity: false)
                                    .labelsHidden().opacity(0.02)
                            }
                            .clipShape(Capsule())
                            .contentShape(Capsule())
                            .accessibilityAddTraits(customSelected ? .isSelected : [])
                    }
                    .animation(reduceMotion ? nil : Self.capsuleAnimation, value: tint)
                    HStack(spacing: 8) {
                        Image(systemName: "paintbrush.fill").frame(width: 32, alignment: .leading)
                        Slider(value: Binding(get: { store.tintStrength * 100 },
                                              set: { store.setTintStrength($0 / 100) }),
                               in: 10...100, step: 10)
                            .accessibilityLabel("Tint")
                            .tint(tint == .black ? .primary : tint?.swatch ?? .primary)
                        Text("\(Int((store.tintStrength * 100).rounded()))")
                            .bold().monospacedDigit().frame(width: 32, alignment: .trailing)
                    }
                    .transaction { $0.animation = nil }
                    .modifier(SliderReveal(progress: showsStrength ? 1 : 0))
                    .animation(reduceMotion ? nil : Self.sliderAnimation, value: showsStrength)
                    .allowsHitTesting(showsStrength)
                    .accessibilityHidden(!showsStrength)
                    .disabled(!showsStrength)
                }
            } else if style == .linedPaper {
                HStack(spacing: 8) {
                    ForEach(LinedPaperColor.allCases, id: \.self) { color in
                        let selected = store.linedPaperColor == color
                        Button { store.setLinedPaperColor(color) } label: {
                            swatchShape(color.swatch, selected: selected)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(color.label))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .help(Text(color.label))
                    }
                }
                .animation(reduceMotion ? nil : Self.capsuleAnimation, value: store.linedPaperColor)
            }
        }
    }


    private static let card = RoundedRectangle(cornerRadius: 16, style: .continuous)

    // Reuse the same grain whenever the panel redraws.
    private static let paperGrain: Image = {
        let width = 176, height = 128
        let pixels = Data((0..<(width * height)).map { _ in UInt8.random(in: 70...180) })
        let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8,
                            bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                            bitmapInfo: [], provider: CGDataProvider(data: pixels as CFData)!,
                            decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
        return Image(decorative: image, scale: 2)
    }()

    private func preview<Content: View>(_ option: NoteBackgroundStyle, _ title: LocalizedStringKey,
                                        @ViewBuilder content: () -> Content) -> some View {
        Button {
            #if os(iOS)
            if option == .frosted { selectGlass(); return }
            #endif
            store.setBackgroundStyle(option)
        } label: {
            content()
                #if os(iOS)
                .frame(maxWidth: .infinity)
                .frame(height: 64)
                #else
                .frame(width: 63, height: 64)
                #endif
                .clipShape(Self.card)
                .overlay {
                    if option == .plain {
                        Self.card.strokeBorder(.black.opacity(0.32), lineWidth: 0.5)
                    }
                }
                .background {
                    Canvas { context, size in
                        // Leave room outside the card for the two soft shadow layers.
                        let rect = CGRect(origin: .zero, size: size).insetBy(dx: 24, dy: 24)
                        let path = Self.card.path(in: rect)
                        context.drawLayer { layer in
                            layer.addFilter(.blur(radius: 5))
                            layer.translateBy(x: 0, y: 4)
                            layer.fill(path, with: .color(.black.opacity(0.10)))
                        }
                        if option == .plain {
                            context.addFilter(.blur(radius: 7.5))
                            context.translateBy(x: 0, y: 8)
                            context.fill(path, with: .color(.black.opacity(0.04)))
                        }
                    }
                    .padding(-24)
                    .allowsHitTesting(false)
                }
                .overlay(alignment: .bottomTrailing) {
                    if style == option {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 20, height: 20)
                            .background(.white, in: Circle())
                            .padding(6)
                    }
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(style == option ? .isSelected : [])
        .help(Text(title))
    }

    private func swatchShape(_ fill: some ShapeStyle, selected: Bool, black: Bool = false) -> some View {
        Capsule()
            .fill(fill)
            .overlay { Capsule().strokeBorder(black ? .white.opacity(0.4) : .black.opacity(0.09), lineWidth: black ? 1 : 2) }
            .frame(width: selected ? 36 : 24, height: 24)
            .overlay {
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .bold))
                        .foregroundStyle(black ? .white : .black)
                        .transition(.identity)
                }
            }
            #if os(iOS)
            .frame(height: 44)
            .contentShape(Rectangle())
            #endif
    }

    private func swatch(_ value: NoteTint?, _ color: Color) -> some View {
        Button { setTint(value) } label: {
            swatchShape(color, selected: tint == value, black: value == .black)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(value?.displayName ?? "No Color")))
        .accessibilityAddTraits(tint == value ? .isSelected : [])
    }

}

private extension LinedPaperColor {
    var label: LocalizedStringKey {
        switch self {
        case .white: "White"
        case .yellow: "Yellow"
        case .green: "Green"
        }
    }

    var swatch: Color {
        switch self {
        case .white: .white
        case .yellow: Color(red: 1, green: 0.95, blue: 0.69)
        case .green: Color(red: 0.81, green: 0.94, blue: 0.81)
        }
    }

    var darkPaper: Color {
        switch self {
        case .white: Color(white: 41 / 255)
        case .yellow: Color(red: 0.21, green: 0.18, blue: 0.09)
        case .green: Color(red: 0.10, green: 0.19, blue: 0.14)
        }
    }
}

struct LinedPaperFill: View {
    let color: LinedPaperColor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Rectangle()
            .fill(scheme == .dark ? color.darkPaper : color.swatch)
            .animation(reduceMotion ? nil : NoteAppearancePanel.tintAnimation, value: color)
    }
}

/// A translucent black wash over the platform blur, with a softer lower edge.
struct FrostedWash: View {
    var body: some View {
        LinearGradient(colors: [.black.opacity(0.68), .black.opacity(0.56), .black.opacity(0.64)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct BlackGlassWash: View {
    let strength: Double

    var body: some View {
        LinearGradient(stops: [
            .init(color: .black.opacity(0.82 + 0.16 * strength), location: 0),
            .init(color: .black.opacity(0.74 + 0.20 * strength), location: 0.65),
            .init(color: .black.opacity(0.40 + 0.40 * strength), location: 1)
        ], startPoint: .top, endPoint: .bottom)
    }
}

extension NoteTint {
    fileprivate var paletteColor: Color {
        switch self {
        case .red: Color(red: 1, green: 69/255, blue: 69/255)
        case .orange: Color(red: 252/255, green: 140/255, blue: 15/255)
        case .yellow: Color(red: 1, green: 212/255, blue: 19/255)
        case .green: Color(red: 56/255, green: 218/255, blue: 100/255)
        case .mint: Color(red: 10/255, green: 243/255, blue: 1)
        case .blue: Color(red: 10/255, green: 153/255, blue: 1)
        case .purple: Color(red: 173/255, green: 73/255, blue: 250/255)
        default: swatch
        }
    }

    var swatch: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .blue: .blue
        case .purple: .purple
        case .pink: .pink
        case .frosted: .black
        case .graphite: .gray
        case .custom(let r, let g, let b):
            Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        }
    }
}

/// Ruled paper follows the editor's baselines. Uniform textures need only the visible surface.
struct NotebookTexture: View {
    let style: NoteBackgroundStyle

    var body: some View {
        if style == .gridPaper || style == .dottedPaper {
            Canvas { context, size in
                let step: CGFloat = 18
                var marks = Path()
                for x in stride(from: step / 2, to: size.width, by: step) {
                    if style == .gridPaper {
                        marks.addRect(CGRect(x: x, y: 0, width: 0.6, height: size.height))
                    } else {
                        for y in stride(from: step / 2, to: size.height, by: step) {
                            marks.addEllipse(in: CGRect(x: x - 1, y: y - 1, width: 2, height: 2))
                        }
                    }
                }
                if style == .gridPaper {
                    for y in stride(from: step / 2, to: size.height, by: step) {
                        marks.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.6))
                    }
                }
                context.fill(marks, with: .color(.primary.opacity(style == .gridPaper ? 0.13 : 0.22)))
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
