import SwiftUI
import UniformTypeIdentifiers

extension NoteStore {
    func attach(to id: UUID, load: @escaping @Sendable (NoteImages) throws -> String) {
        let generation = attachmentGeneration[id]
        Task {
            do {
                let images = self.images
                let key = try await Task.detached(priority: .userInitiated) { try load(images) }.value
                guard generation == attachmentGeneration[id] else { return }
                try addImage(key, to: id)
            } catch { imageError = error.localizedDescription }
        }
    }
}

private struct PageExtras: ViewModifier {
    @ObservedObject var store: NoteStore
    @Binding var pickingImage: Bool

    func body(content: Content) -> some View {
        let page = store.selectedID
        content
            .fileImporter(isPresented: $pickingImage, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
                do {
                    guard let page else { return }
                    for url in try result.get() { store.attach(to: page) { try $0.save(file: url) } }
                } catch { store.imageError = error.localizedDescription }
            }
            .alert("Image Unavailable", isPresented: Binding(
                get: { store.imageError != nil }, set: { if !$0 { store.imageError = nil } })
            ) { Button("OK") {} } message: { Text(store.imageError ?? "") }
    }
}

extension View {
    func pageExtras(store: NoteStore, pickingImage: Binding<Bool>) -> some View {
        modifier(PageExtras(store: store, pickingImage: pickingImage))
    }
}

private struct ImageTile: View {
    let images: NoteImages
    let key: String
    var large = false
    @State private var image: CGImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1).resizable()
                    .aspectRatio(contentMode: large ? .fit : .fill)
            } else if failed {
                Image(systemName: "photo.badge.exclamationmark")
            } else { ProgressView().controlSize(.small) }
        }
        .task(id: key) {
            let pixels = large ? 4096 : 180
            let result = await Task.detached(priority: .userInitiated) { [images, key] in
                images.thumbnail(key, pixels: pixels)
            }.value
            guard !Task.isCancelled else { return }
            image = result
            failed = result == nil
        }
    }
}

struct PageImages: View {
    @ObservedObject var store: NoteStore
    let note: SpotterNote
    var readOnly = false
    private struct Preview: Identifiable { let id: String }
    @State private var preview: Preview?
    @State private var confirming = false

    var body: some View {
        if !note.imageIDs.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(note.imageIDs.enumerated()), id: \.element) { index, key in
                        Button { preview = Preview(id: key) } label: {
                            ImageTile(images: store.images, key: key)
                                .frame(width: 64, height: 48)
                                .background(.quaternary)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Preview image \(index + 1)")
                    }
                }
                .padding(.vertical, 4)
            }
            .scrollIndicators(.hidden)
            .frame(height: 56)
            .sheet(item: $preview) { item in
                VStack {
                    HStack {
                        if !readOnly {
                            Button("Remove Image", systemImage: "trash", role: .destructive) { confirming = true }
                        }
                        Spacer()
                        Button("Done") { preview = nil }.keyboardShortcut(.cancelAction)
                    }
                    ImageTile(images: store.images, key: item.id, large: true)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding()
                #if os(macOS)
                .frame(width: 560, height: 440)
                #endif
                .confirmationDialog("Remove image from this page on all devices?", isPresented: $confirming,
                                    titleVisibility: .visible) {
                    Button("Remove Image", role: .destructive) {
                        store.removeImage(item.id, from: note.id)
                        preview = nil
                    }
                }
            }
        }
    }
}

// A single continuous distance drives both directions, including mid-drag reversals.
struct VersionDepth: ViewModifier, Animatable {
    var distance: CGFloat
    let reduced: Bool
    // Tall phone previews scale from the top so the next sheet stays visible.
    var anchor: UnitPoint = .center
    var lift: CGFloat = 38
    nonisolated var animatableData: CGFloat {
        get { distance }
        set { distance = newValue }
    }

    func body(content: Content) -> some View {
        let behind = min(2, max(0, distance))
        let front = min(1, max(0, -distance))
        content
            .scaleEffect(reduced ? 1 : 1 - 0.143 * behind + 0.046 * front, anchor: anchor)
            .rotation3DEffect(.degrees(reduced ? 0 : -7 * front), axis: (1, 0, 0))
            .offset(y: reduced ? 0 : -lift * behind + front * (76 + 24 * front))
            .opacity(reduced ? (distance == 0 ? 1 : 0) :
                max(0, min(1, 2 - behind) * (1 - behind * 0.12) * (1 - front * 1.48)))
    }
}

struct VersionRail: View {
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
