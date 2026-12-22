import Carbon
import SwiftUI

@main
struct HexjotApp: App {
    @NSApplicationDelegateAdaptor(Workspace.self) var workspace

    var body: some Scene {
        Settings { SyncSettings(sync: workspace.sync) }
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("New Note") { workspace.show(new: true) }.keyboardShortcut("n")
                    Button("Show Notes") { workspace.show() }.keyboardShortcut("0")
                }
                CommandMenu("Notes") { NoteList(store: workspace.store, workspace: workspace) }
            }
    }
}

private struct NoteList: View {
    @ObservedObject var store: NoteStore
    let workspace: Workspace

    var body: some View {
        ForEach(store.notes) { note in
            Button(note.label) {
                store.select(note)
                workspace.show()
            }
        }
    }
}

private struct SyncSettings: View {
    @ObservedObject var sync: NoteCloudSyncManager

    var body: some View {
        Form {
            Section("iCloud") {
                Text("Notes sync through your private iCloud database to every Mac, iPhone and iPad signed in to the same Apple Account.")
                    .font(.callout)
                Label(sync.statusText, systemImage: sync.needsAttention ? "exclamationmark.icloud" : "icloud")
                    .foregroundStyle(.secondary)
                Button("Sync Now") { Task { await sync.syncNow() } }
                    .disabled(sync.isWorking || sync.account != .available)
            }
        }.formStyle(.grouped).frame(width: 480, height: 220)
    }
}

@MainActor
final class Workspace: NSObject, NSApplicationDelegate {
    let store: NoteStore
    lazy var sync = NoteCloudSyncManager(store: store)

    override init() {
        // Before the store opens, so it reads the Notes carried over from Jotter.
        JotterRenameMigration.run()
        store = NoteStore()
        super.init()
    }
    private var window: NSWindow?
    private var keys: [EventHotKeyRef] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        sync.start()
        show()
        installKeys()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await sync.syncNow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }

    func show(new: Bool = false) {
        if new { _ = store.createNote() }
        if window == nil {
            let view = NoteView(store: store) { [weak self] in self?.window?.close() }
            let host = NSHostingView(rootView: view)
            host.sizingOptions = []
            // The custom toolbar occupies the transparent title bar inside the window frame.
            host.safeAreaRegions = []
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Theme.Size.noteWindowWidth,
                                                     height: Theme.Size.noteWindowHeight),
                                 styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.titlebarSeparatorStyle = .none
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.isMovableByWindowBackground = true
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                panel.standardWindowButton(button)?.isHidden = true
            }
            panel.minSize = NSSize(width: Theme.Size.noteWindowMinimumWidth, height: Theme.Size.noteWindowMinimumHeight)
            panel.contentView = ResizableContentView(content: host)
            panel.center()
            panel.setFrameAutosaveName("HexjotNotes")
            panel.resetFrameIfOffscreen(
                defaultSize: NSSize(width: Theme.Size.noteWindowWidth, height: Theme.Size.noteWindowHeight))
            window = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        // A new Note starts at its title; an existing one returns to its body.
        if new { store.requestTitleFocus() } else { store.requestEditorFocus() }
    }

    private func installKeys() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr,
                  key.signature == 0x4A4F5452 else { return OSStatus(eventNotHandledErr) }
            MainActor.assumeIsolated {
                let app = Unmanaged<Workspace>.fromOpaque(context).takeUnretainedValue()
                if key.id == 1, let window = app.window, window.isVisible { window.close() }
                else { app.show(new: key.id == 2) }
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), nil)
        for (index, action) in ["open", "new"].enumerated() {
            let saved = UserDefaults.standard.dictionary(forKey: "shortcut." + action)
            let code = saved?["carbonKeyCode"] as? Int ?? kVK_ANSI_Period
            let flags = saved?["carbonModifiers"] as? Int ?? (cmdKey | optionKey | controlKey | (index == 1 ? shiftKey : 0))
            var ref: EventHotKeyRef?
            let key = EventHotKeyID(signature: 0x4A4F5452, id: UInt32(index + 1))
            if RegisterEventHotKey(UInt32(code), UInt32(flags), key, GetApplicationEventTarget(), 0, &ref) == noErr,
               let ref { keys.append(ref) }
            else { NSLog("Could not register shortcut for %@", action) }
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await store.flush()
            if case .failed(let message) = store.saveState {
                let alert = NSAlert()
                alert.messageText = message
                alert.runModal()
                sender.reply(toApplicationShouldTerminate: false)
            } else {
                await sync.sendPendingChanges()
                sync.stop()
                sender.reply(toApplicationShouldTerminate: true)
            }
        }
        return .terminateLater
    }
}
