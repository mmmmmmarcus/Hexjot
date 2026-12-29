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
            .accessibilityHint("Opens Settings")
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

struct MobileSettingsView: View {
    @ObservedObject var sync: NoteCloudSyncManager

    @EnvironmentObject private var model: NotesModel
    let dismiss: () -> Void
    @State private var letter = AppIconPicker.currentLetter

    var body: some View {
        NavigationStack {
            Form {
                if UIApplication.shared.supportsAlternateIcons {
                    Section {
                        NavigationLink {
                            AppIconPicker(isWelcome: false)
                        } label: {
                            Label {
                                LabeledContent("App Icon", value: letter)
                            } icon: {
                                Image("Preview-\(letter)")
                                    .resizable()
                                    .frame(width: 32, height: 32)
                                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                            }
                        }
                    }
                }
                Section {
                    if model.setup == .local {
                        Button("Enable iCloud Sync", systemImage: "icloud") {
                            model.finishSetup(syncEnabled: true)
                        }
                    } else {
                        Label(sync.statusText, systemImage: sync.needsAttention ? "exclamationmark.icloud" : "icloud")
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Sync Now", systemImage: "arrow.triangle.2.circlepath") {
                            Task { await sync.syncNow() }
                        }
                        .disabled(sync.isWorking || sync.account != .available)
                    }
                } header: {
                    Text("iCloud Sync")
                } footer: {
                    Text("Notes sync through your private iCloud database to every Mac, iPhone and iPad signed in to the same Apple Account.")
                }
                Section {
                    LabeledContent("Version", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")
                } footer: {
                    ReplayOnboardingButton(store: model.store, showNote: dismiss)
                }
            }
            .onAppear { letter = AppIconPicker.currentLetter }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 15, weight: .medium))
                        .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Show Notes", systemImage: "chevron.right", action: dismiss)
                        .labelStyle(.iconOnly)
                }
            }
        }
    }
}
