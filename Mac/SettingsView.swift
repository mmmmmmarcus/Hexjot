import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var hotKeys: HotKeyCenter
    @ObservedObject var sync: NoteCloudSyncManager
    @ObservedObject var store: NoteStore
    let replay: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast

    @ViewBuilder private var rowBackground: some View {
        if colorScheme == .dark {
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(.white.opacity(contrast == .increased ? 0.26 : 0.18))
                .strokeBorder(.white.opacity(contrast == .increased ? 0.5 : 0.16))
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: Theme.Spacing.xl) {
                    GroupBox {
                        HStack {
                            Text("Open & close Hexjot")
                            Spacer()
                            ShortcutRecorder(hotKeys: hotKeys)
                        }
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, Theme.Spacing.lg)
                        if hotKeys.registrationFailed {
                            Text("That shortcut is already used by another app. The previous one is kept.")
                                .foregroundStyle(.red)
                        }
                    }
                    .background { rowBackground }

                    GroupBox {
                        HStack {
                            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                                Text("Status")
                                Label(sync.statusText, systemImage: sync.needsAttention ? "exclamationmark.icloud" : "icloud")
                                    .labelStyle(.titleAndIcon)
                                    .font(.callout)
                                    .foregroundStyle(sync.needsAttention ? Color.orange : Color.primary.opacity(0.80))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer()
                            Button("Sync Now") { Task { await sync.syncNow() } }
                                .disabled(sync.isWorking || sync.account != .available)
                        }
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, Theme.Spacing.lg)
                    }
                    .background { rowBackground }
                }
                .padding(.horizontal, Theme.Spacing.xxl)
                .padding(.top, 32)
                .padding(.bottom, Theme.Spacing.xl)
            }

            HStack(spacing: Theme.Spacing.xl) {
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")")
                    .font(.caption)
                    .foregroundStyle(.primary.opacity(0.8))
                ReplayOnboardingButton(store: store, showNote: replay)
                PrivacyPolicyLink()
            }
            .padding(.bottom, Theme.Spacing.xxl)
        }
        .padding(.top, Theme.Size.noteToolbarHeight)
    }
}

/// Shows the current shortcut. Click it, then press a new combination; Escape cancels.
struct ShortcutRecorder: View {
    @ObservedObject var hotKeys: HotKeyCenter
    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        HStack(spacing: 6) {
            Button(action: toggleRecording) {
                Text(isRecording ? "Type shortcut…" : hotKeys.open.displayString)
                    .monospacedDigit()
                    .frame(minWidth: 110)
            }
            .buttonStyle(.bordered)
            .tint(isRecording ? .accentColor : nil)
            .help(isRecording ? "Press a key combination with ⌘, ⌥ or ⌃. Escape cancels." : "Click to change")
            if hotKeys.open != .defaultOpen && !isRecording {
                Button("Reset") { hotKeys.resetToDefault() }
                    .buttonStyle(.borderless)
            }
        }
        .onDisappear(perform: stopRecording)
    }

    private func toggleRecording() {
        isRecording ? stopRecording() : startRecording()
    }

    private func startRecording() {
        isRecording = true
        hotKeys.suspend()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Escape
                stopRecording()
                return nil
            }
            guard let key = HotKey(event: event) else {
                NSSound.beep()
                return nil
            }
            stopRecording(saving: key)
            return nil
        }
    }

    private func stopRecording() {
        stopRecording(saving: nil)
    }

    private func stopRecording(saving key: HotKey?) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        guard isRecording else { return }
        isRecording = false
        if let key { hotKeys.set(key) } else { hotKeys.resume() }
    }
}
