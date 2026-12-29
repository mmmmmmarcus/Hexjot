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
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Settings")
                        .font(.system(size: 24, weight: .bold))
                        .frame(minHeight: 44)
                        .accessibilityAddTraits(.isHeader)
                    if UIApplication.shared.supportsAlternateIcons {
                        NavigationLink {
                            AppIconPicker(isWelcome: false)
                        } label: {
                            HStack(spacing: 12) {
                                Image("Preview-\(letter)")
                                    .resizable().frame(width: 36, height: 36)
                                    .clipShape(.rect(cornerRadius: 8))
                                Text("App Icon").fontWeight(.medium)
                                Spacer()
                                Text(letter).foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
                            }
                            .padding(.vertical, 16).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Divider()
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { cloudStatus; Spacer(); syncButton }
                        VStack(alignment: .leading, spacing: 12) { cloudStatus; syncButton }
                    }
                    .padding(.vertical, 18)
                }
                .padding(.top, 12)
            }
            .scrollBounceBehavior(.basedOnSize)
            ViewThatFits {
                HStack(spacing: 12) { footer }
                VStack(spacing: 6) { footer }
            }
            .padding(.vertical, 20)
        }
        .padding(.horizontal, NotesTheme.Spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { letter = AppIconPicker.currentLetter }
    }

    private var cloudStatus: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("iCloud Sync", systemImage: "icloud").fontWeight(.medium)
            if model.setup == .local {
                Text("Saved on this device").font(.footnote).foregroundStyle(.secondary)
            } else {
                Text(sync.statusText).font(.footnote)
                    .foregroundStyle(sync.needsAttention ? Color.orange : .secondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var syncButton: some View {
        if model.setup == .local {
            Button("Enable iCloud Sync") { model.finishSetup(syncEnabled: true) }
                .buttonStyle(.glass)
        } else {
            Button("Sync Now") { Task { await sync.syncNow() } }
                .buttonStyle(.glass)
                .disabled(sync.isWorking || sync.account != .available)
        }
    }

    @ViewBuilder private var footer: some View {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–"
        Text("Version \(version)").font(.footnote).foregroundStyle(.secondary)
        ReplayOnboardingButton(store: model.store, showNote: dismiss)
    }
}

// Decide direction before the page controller begins scrolling. Moving its
// coordinate space during a simultaneous pan can leave it between two notes.
struct SettingsPan: UIGestureRecognizerRepresentable {
    let width: CGFloat
    let sign: CGFloat
    let enabled: Bool
    @Binding var exiting: Bool
    @Binding var progress: CGFloat
    private var axis: CGFloat { sign * (exiting ? -1 : 1) }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        context.coordinator.axis = enabled ? axis : 0
        return pan
    }

    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) {
        context.coordinator.axis = enabled ? axis : 0
    }

    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let distance = pan.translation(in: nil).x * axis
        switch pan.state {
        case .began, .changed:
            progress = SettingsPull.progress(distance: distance, width: width, exiting: exiting)
        case .ended:
            let predicted = distance + pan.velocity(in: nil).x * axis * 0.15
            if SettingsPull.commits(distance: distance, predicted: predicted, width: width, exiting: exiting) {
                exiting.toggle()
            }
            progress = 0
        default:
            progress = 0
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var axis: CGFloat = 1
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let velocity = pan.velocity(in: nil)
            return velocity.x * axis > abs(velocity.y) * 1.35
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView else { return false }
            return scroll.isPagingEnabled && other === scroll.panGestureRecognizer
        }
    }
}
