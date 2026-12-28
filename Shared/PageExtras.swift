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

    func pageExtras(store: NoteStore, pickingImage: Binding<Bool>, showingHistory: Binding<Bool>) -> some View {
        pageExtras(store: store, pickingImage: pickingImage)
            .sheet(isPresented: showingHistory) {
                if let page = store.selectedID { PageHistory(store: store, page: page) }
            }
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

private struct PageHistory: View {
    @ObservedObject var store: NoteStore
    let page: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var selection: UUID?
    @State private var query = ""

    private var entries: [NoteVersion] {
        var previous = store.notes.first { $0.id == page }
        return store.history.filter { entry in
            guard entry.note.id == page else { return false }
            defer { previous = entry.note }
            guard previous?.sameContents(as: entry.note) != true else { return false }
            return query.isEmpty || entry.note.title.localizedStandardContains(query)
                || entry.note.content.localizedStandardContains(query)
        }
    }

    var body: some View {
        let versions = entries
        let selected = versions.first { $0.id == selection } ?? versions.first
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Version History").font(.headline)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("Versions are kept for 60 days and sync when iCloud is enabled.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("Search versions", text: $query).textFieldStyle(.roundedBorder)
            if let selected {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(versions) { version in
                                let active = selected.id == version.id
                                Button {
                                    selection = version.id
                                    proxy.scrollTo(version.id, anchor: .center)
                                } label: {
                                    VStack(spacing: 4) {
                                        Text(version.date, format: .dateTime.month(.abbreviated).day())
                                            .font(.subheadline.weight(.semibold))
                                        ZStack {
                                            Rectangle().fill(.quaternary).frame(height: 1)
                                            Circle().frame(width: active ? 10 : 6, height: 10)
                                        }
                                        Text(version.date, style: .time).font(.caption).monospacedDigit()
                                    }
                                    .foregroundStyle(active ? Color.accentColor : .secondary)
                                    .padding(.vertical, 8).frame(minWidth: 92)
                                    .background(Color.accentColor.opacity(active ? 0.1 : 0), in: .rect(cornerRadius: 10))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(active ? .isSelected : [])
                                .id(version.id)
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .onChange(of: query) { proxy.scrollTo(selected.id) }
                }
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(selected.note.displayTitle).font(.title2.bold())
                        PageImages(store: store, note: selected.note, readOnly: true)
                        Text(selected.note.content).textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .id(selected.id)
                Divider()
                HStack {
                    Text(selected.date.formatted(date: .abbreviated, time: .standard))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Restore") {
                        store.restore(selected)
                        if store.imageError == nil { dismiss() }
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                ContentUnavailableView(query.isEmpty ? "No Earlier Versions" : "No Results",
                                       systemImage: "clock.arrow.circlepath")
            }
        }
        .padding()
        #if os(macOS)
        .frame(width: 520, height: 540)
        #endif
        .onAppear { store.pruneHistory() }
    }
}
