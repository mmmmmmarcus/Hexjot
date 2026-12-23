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
    @Binding var showingHistory: Bool

    func body(content: Content) -> some View {
        let page = store.selectedID
        content
            .fileImporter(isPresented: $pickingImage, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
                do {
                    guard let page else { return }
                    for url in try result.get() { store.attach(to: page) { try $0.save(file: url) } }
                } catch { store.imageError = error.localizedDescription }
            }
            .sheet(isPresented: $showingHistory) {
                if let page { PageHistory(store: store, page: page) }
            }
            .alert("Image Unavailable", isPresented: Binding(
                get: { store.imageError != nil }, set: { if !$0 { store.imageError = nil } })
            ) { Button("OK") {} } message: { Text(store.imageError ?? "") }
    }
}

extension View {
    func pageExtras(store: NoteStore, pickingImage: Binding<Bool>, showingHistory: Binding<Bool>) -> some View {
        modifier(PageExtras(store: store, pickingImage: pickingImage, showingHistory: showingHistory))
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
    @State private var selected: ClearedPage?
    @State private var expanded = Set<UUID>()
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Recently Cleared").font(.headline)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Text("Copies of this page are kept on this device for 60 days.")
                .font(.callout).foregroundStyle(.secondary)
            let history = store.history.filter { $0.note.id == page }
            if history.count > 1 {
                TextField("Search cleared notes", text: $query).textFieldStyle(.roundedBorder)
            }
            let entries = history.filter {
                query.isEmpty || $0.note.title.localizedStandardContains(query) ||
                    $0.note.content.localizedStandardContains(query)
            }
            if entries.isEmpty {
                ContentUnavailableView(query.isEmpty ? "No Cleared Notes" : "No Results", systemImage: "clock.arrow.circlepath")
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(entries) { entry in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(entry.date.formatted(date: .abbreviated, time: .standard))
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(entry.note.displayTitle).font(.headline)
                                PageImages(store: store, note: entry.note, readOnly: true)
                                if !entry.note.content.isEmpty {
                                    let full = expanded.contains(entry.id)
                                    Text(entry.note.content).textSelection(.enabled).lineLimit(full ? nil : 6)
                                    if entry.note.content.count > 90 || entry.note.content.contains("\n") {
                                        Button(full ? "Show Less" : "Show Full Note") {
                                            if full { expanded.remove(entry.id) } else { expanded.insert(entry.id) }
                                        }.buttonStyle(.borderless)
                                    }
                                }
                                Button("Restore…") { selected = entry }
                            }
                            Divider()
                        }
                    }
                }
            }
        }
        .padding()
        #if os(macOS)
        .frame(width: 420, height: 380)
        #endif
        .alert("Restore this version?", isPresented: Binding(get: { selected != nil },
            set: { if !$0 { selected = nil } }), presenting: selected) { entry in
            Button("Cancel", role: .cancel) {}
            Button("Restore") { store.restore(entry); dismiss() }
        } message: { _ in
            Text("The current contents will be saved in local history. The restored page will sync to all devices.")
        }
    }
}
