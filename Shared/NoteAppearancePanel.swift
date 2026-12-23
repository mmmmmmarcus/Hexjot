import SwiftUI

/// One live editor for the selected page, hosted in a popover on Mac and a sheet on iOS.
struct NoteAppearancePanel: View {
    @ObservedObject var store: NoteStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.self) private var environment
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(macOS)
    @AppStorage("note.auto-highlight") private var autoHighlight = true
    @AppStorage("note.auto-height") private var automaticHeight = true
    #else
    @State private var contentHeight: CGFloat = 386
    #endif

    private var style: NoteBackgroundStyle { store.backgroundStyle }
    private var tint: NoteTint? { store.selectedNote?.tint }

    var body: some View {
        #if os(macOS)
        controls
            .frame(width: 340)
            .fixedSize(horizontal: false, vertical: true)
        #else
        ScrollView {
            controls
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: {
                    contentHeight = $0
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(contentHeight), .large])
        .presentationDragIndicator(.visible)
        .presentationBackgroundInteraction(.enabled(upThrough: .height(contentHeight)))
        #endif
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Appearance").font(.headline)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "checkmark").font(.body.weight(.semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .accessibilityLabel("Done")
            }
            Divider()
            VStack(alignment: .leading, spacing: 10) {
                Text("Background").font(.subheadline.weight(.medium))
                HStack(alignment: .top, spacing: 12) {
                    choice(.plain, "Translucent")
                    choice(.transparent, "Clear")
                    choice(store.preferredPaper, "Notebook")
                }
            }
            if style == .plain {
                VStack(spacing: 4) {
                    HStack {
                        Text("Transparency").font(.subheadline.weight(.medium))
                        Spacer()
                        Text(store.windowTransparency, format: .percent.precision(.fractionLength(0)))
                            .monospacedDigit().foregroundStyle(.secondary)
                    }
                    Slider(value: Binding(
                        get: { store.windowTransparency },
                        set: { store.setWindowTransparency(($0 * 100).rounded() / 100) }),
                        in: 0...0.95)
                        .accessibilityLabel("Transparency")
                        .accessibilityValue(Text(store.windowTransparency, format: .percent.precision(.fractionLength(0))))
                }
            } else if style.isPaper {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Paper").font(.subheadline.weight(.medium))
                    Picker("Paper", selection: Binding(get: { store.preferredPaper }, set: store.setBackgroundStyle)) {
                        Text("Blank").tag(NoteBackgroundStyle.blankPaper)
                        Text("Lined").tag(NoteBackgroundStyle.linedPaper)
                        Text("Dots").tag(NoteBackgroundStyle.dottedPaper)
                        Text("Grid").tag(NoteBackgroundStyle.gridPaper)
                    }
                    .pickerStyle(.segmented).labelsHidden()
                }
            }
            if style != .transparent {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Tint").font(.subheadline.weight(.medium))
                    HStack(spacing: 0) {
                        swatch(nil)
                        ForEach(NoteTint.selectable, id: \.self) { swatch($0) }
                        ColorPicker("Custom Tint", selection: Binding(
                            get: { tint?.swatch ?? Color.accentColor },
                            set: { color in
                                let rgb = color.resolve(in: environment)
                                func byte(_ v: Float) -> UInt8 { UInt8(clamping: Int((v * 255).rounded())) }
                                setTint(.custom(byte(rgb.red), byte(rgb.green), byte(rgb.blue)))
                            }), supportsOpacity: false)
                            .labelsHidden()
                            #if os(macOS)
                            .controlSize(.small)
                            .frame(width: 44)
                            #endif
                            .frame(minHeight: 38)
                            .overlay {
                                if let tint, !NoteTint.selectable.contains(tint) {
                                    #if os(macOS)
                                    Capsule().strokeBorder(Color.accentColor, lineWidth: 2)
                                        .frame(width: 45, height: 27).allowsHitTesting(false)
                                    #else
                                    selectionRing.allowsHitTesting(false)
                                    #endif
                                }
                            }
                    }
                }
            }
            #if os(macOS)
            Divider()
            Toggle(isOn: $autoHighlight) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Auto Highlight")
                    Text("Increase contrast on hover").font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .accessibilityLabel("Auto Highlight")
            .accessibilityHint("Increase contrast on hover")
            Toggle(isOn: $automaticHeight) {
                Text("Auto-Size Window Height").frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            #endif
        }
        .padding(20)
        .animation(reduceMotion ? nil : .snappy(duration: 0.24), value: style)
    }

    private func choice(_ option: NoteBackgroundStyle, _ title: LocalizedStringKey) -> some View {
        let selected = style == option
        return Button {
            store.setBackgroundStyle(option)
        } label: {
            VStack(spacing: 8) {
                AppearanceThumbnail(style: option)
                    .frame(maxWidth: .infinity).frame(height: 66)
                    .clipShape(.rect(cornerRadius: 11))
                    .overlay {
                        if selected {
                            RoundedRectangle(cornerRadius: 13).inset(by: -2)
                                .stroke(Color.accentColor, lineWidth: 2)
                        }
                    }
                Text(title).font(.caption.weight(selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Color.accentColor : Color.primary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func setTint(_ value: NoteTint?) {
        guard let id = store.selectedID else { return }
        store.setTint(value, for: id)
    }

    private var selectionRing: some View {
        Circle().strokeBorder(Color.accentColor, lineWidth: 2).frame(width: 31, height: 31)
    }

    private func swatch(_ value: NoteTint?) -> some View {
        Button { setTint(value) } label: {
            ZStack {
                Circle().fill(value?.swatch ?? .white)
                    .overlay { Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.7) }
                    .frame(width: 23, height: 23)
                if value == nil {
                    Image(systemName: "line.diagonal").font(.caption).foregroundStyle(.gray)
                }
                if tint == value { selectionRing }
            }
            .frame(maxWidth: .infinity, minHeight: 38)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(LocalizedStringKey(value?.displayName ?? "No Color")))
        .accessibilityAddTraits(tint == value ? .isSelected : [])
    }
}

extension NoteTint {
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
        case .graphite: .gray
        case .custom(let r, let g, let b):
            Color(.sRGB, red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
        }
    }
}

/// The same small coastal scene under each sample makes the three materials comparable.
private struct AppearanceThumbnail: View {
    let style: NoteBackgroundStyle

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.38, green: 0.72, blue: 0.96),
                                    Color(red: 0.98, green: 0.96, blue: 0.86)],
                           startPoint: .top, endPoint: .init(x: 0.5, y: 0.62))
            Canvas { context, size in
                let w = size.width, horizon = size.height * 0.62
                for x in [CGFloat(0.05), 0.22, 0.84, 1.0] {
                    let r = x == 0.22 || x == 0.84 ? 9.0 : 16.0
                    context.fill(Path(ellipseIn: CGRect(x: x * w - r, y: horizon - 2 * r, width: 2 * r, height: 2 * r)),
                                 with: .color(.white.opacity(0.8)))
                }
                context.fill(Path(CGRect(x: 0, y: horizon, width: w, height: size.height - horizon)),
                             with: .linearGradient(Gradient(colors: [.cyan, .blue]), startPoint: .init(x: 0, y: horizon),
                                                   endPoint: .init(x: 0, y: size.height)))
                for i in 0..<24 {
                    context.fill(Path(CGRect(x: CGFloat(i * 31 % 100) * w / 100, y: horizon + CGFloat(i * 7 % 24),
                                             width: CGFloat(i % 8 + 3), height: 0.8)), with: .color(.white.opacity(0.6)))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Capsule().frame(width: 21, height: 3)
                ForEach(0..<3, id: \.self) { _ in
                    Capsule().frame(width: 31, height: 2).opacity(0.65)
                }
            }
            .foregroundStyle(Color(red: 0.15, green: 0.24, blue: 0.33))
            .frame(width: 50, height: 42)
            .background {
                if style.isPaper {
                    RoundedRectangle(cornerRadius: 5).fill(Color(red: 1, green: 0.95, blue: 0.82))
                        .overlay(alignment: .leading) {
                            Capsule().fill(.brown).frame(width: 3).padding(.leading, 2)
                        }
                        .shadow(color: .black.opacity(0.24), radius: 3, y: 3)
                } else if style == .plain {
                    Color.white.opacity(0.35).glassEffect(.regular, in: .rect(cornerRadius: 7))
                }
            }
            .rotationEffect(.degrees(style.isPaper ? -9 : 0))
        }
        .accessibilityHidden(true)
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
