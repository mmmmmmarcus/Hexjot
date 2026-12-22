import SwiftUI

/// Shown under the top bar only when sync needs the user: iCloud is signed out or unavailable, or a sync failed.
struct SyncBanner: View {
    @ObservedObject var sync: NoteCloudSyncManager
    let showSync: () -> Void

    var body: some View {
        if sync.needsAttention {
            Button(action: showSync) {
                Label {
                    VStack(alignment: .leading) {
                        Text("iCloud Sync")
                            .fontWeight(.semibold)
                        Text(sync.statusText)
                            .foregroundStyle(.secondary)
                    }
                    .multilineTextAlignment(.leading)
                } icon: {
                    Image(systemName: "exclamationmark.icloud")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Sync")
            .font(.footnote)
            .padding(NotesTheme.Spacing.lg)
            .frame(minHeight: NotesTheme.Size.markerHeight)
            .background(
                Color(uiColor: NotesTheme.Colors.controlSurface),
                in: RoundedRectangle(cornerRadius: NotesTheme.Radius.card, style: .continuous)
            )
            .padding(.horizontal, NotesTheme.Spacing.xl)
            .padding(.vertical, NotesTheme.Spacing.sm)
        }
    }
}

/// The iCloud sync status and a way to sync right away.
struct SyncSettingsView: View {
    @ObservedObject var sync: NoteCloudSyncManager

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Status") {
                        Label(sync.statusText, systemImage: sync.needsAttention ? "exclamationmark.icloud" : "icloud")
                    }
                } footer: {
                    Text("Notes sync through your private iCloud database to every Mac, iPhone and iPad signed in to the same Apple Account.")
                }
                Section {
                    Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") {
                        Task { await sync.syncNow() }
                    }
                    .disabled(sync.isWorking || sync.account != .available)
                }
            }
            .navigationTitle("Sync")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
