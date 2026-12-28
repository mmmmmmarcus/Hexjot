import AppKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var hotKeys: HotKeyCenter
    @ObservedObject var sync: NoteCloudSyncManager
    @ObservedObject var updates: UpdateChecker

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Settings")
                .font(.system(size: 24, weight: .bold))
                .padding(.horizontal, Theme.Spacing.xxl)
                .padding(.top, Theme.Spacing.xl)
            preferences.scrollContentBackground(.hidden)
        }
        .padding(.top, Theme.Size.noteToolbarHeight)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var preferences: some View {
        Form {
            Section("Shortcut") {
                LabeledContent("Show or hide notes") {
                    ShortcutRecorder(hotKeys: hotKeys)
                }
                if hotKeys.registrationFailed {
                    Text("That shortcut is already used by another app. The previous one is kept.")
                        .foregroundStyle(.red)
                }
            }

            Section("iCloud Sync") {
                LabeledContent("Status") {
                    Label(sync.statusText, systemImage: sync.needsAttention ? "exclamationmark.icloud" : "icloud")
                        .foregroundStyle(sync.needsAttention ? .orange : .secondary)
                }
                HStack {
                    Text("Notes sync through your private iCloud database to every Mac, iPhone and iPad signed in to the same Apple Account.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Sync Now") { Task { await sync.syncNow() } }
                        .disabled(sync.isWorking || sync.account != .available)
                }
            }

            Section {
                LabeledContent("Version", value: updates.currentVersion)
                HStack {
                    Text(updates.statusText)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if case .available(let version, _) = updates.state {
                        Button("Download \(version)") { updates.download() }
                            .buttonStyle(.borderedProminent)
                    } else {
                        Button("Check Now") { Task { await updates.check() } }
                            .disabled(updates.state == .checking)
                    }
                }
                Toggle("Check for updates automatically", isOn: $updates.checksAutomatically)
            } header: {
                Text("Updates")
            } footer: {
                ReplayOnboardingButton()
            }
        }
        .formStyle(.grouped)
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
