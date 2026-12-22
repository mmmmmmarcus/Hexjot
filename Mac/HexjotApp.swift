import SwiftUI

@main
struct HexjotApp: App {
    @NSApplicationDelegateAdaptor(Workspace.self) var workspace

    var body: some Scene {
        Settings { SettingsView(hotKeys: workspace.hotKeys, sync: workspace.sync, updates: workspace.updates) }
            .commands {
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…") {
                        workspace.showSettings()
                        Task { await workspace.updates.check() }
                    }
                }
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

@MainActor
final class Workspace: NSObject, NSApplicationDelegate {
    let store: NoteStore
    lazy var sync = NoteCloudSyncManager(store: store)
    let hotKeys = HotKeyCenter()
    let updates = UpdateChecker()

    override init() {
        // Before the store opens, so it reads the Notes carried over from Jotter.
        JotterRenameMigration.run()
        store = NoteStore()
        super.init()
    }
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        sync.start()
        show()
        hotKeys.onToggle = { [weak self] in
            guard let self else { return }
            if let window = self.window, window.isVisible { window.close() } else { self.show() }
        }
        hotKeys.onNewNote = { [weak self] in self?.show(new: true) }
        hotKeys.start()
        updates.checkIfDue()
        // The Notes window floats, so Settings floats too or it would open behind it.
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { notification in
            guard let window = notification.object as? NSWindow,
                  window.identifier?.rawValue.contains("Settings") == true else { return }
            MainActor.assumeIsolated { window.level = .floating }
        }
    }

    /// Opens the Settings window above the floating Notes window.
    func showSettings() {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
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
