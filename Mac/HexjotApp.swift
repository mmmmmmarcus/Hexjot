import SwiftUI

@main
struct HexjotApp: App {
    @NSApplicationDelegateAdaptor(Workspace.self) var workspace

    var body: some Scene {
        // AppKit owns the window. This scene hosts the application menu commands.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { workspace.show(settings: true) }
                        .keyboardShortcut(",", modifiers: .command)
                }
                #if !APP_STORE
                CommandGroup(after: .appInfo) {
                    Button("Check for Updates…") {
                        Task { await workspace.updates.checkFromMenu() }
                    }
                }
                #endif
                CommandGroup(replacing: .newItem) {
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
        ForEach(Array(store.notes.enumerated()), id: \.element.id) { index, note in
            Button(note.label) {
                guard workspace.presentation.historyPage == nil else { return }
                store.select(note)
                workspace.show()
            }
            .disabled(workspace.presentation.historyPage != nil)
            .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
        }
    }
}

@MainActor
final class Workspace: NSObject, NSApplicationDelegate {
    let store: NoteStore
    lazy var sync = NoteCloudSyncManager(store: store)
    let hotKeys = HotKeyCenter()
    // The App Store delivers its own updates, and the sandbox keeps Jotter's files out of reach.
    #if !APP_STORE
    let updates = UpdateChecker()
    #endif

    override init() {
        #if !APP_STORE
        // Before the store opens, so it reads the Notes carried over from Jotter.
        JotterRenameMigration.run()
        #endif
        store = NoteStore()
        super.init()
    }
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        sync.start()
        Task { await sync.syncNow() }
        show()
        hotKeys.onToggle = { [weak self] in
            guard let self else { return }
            if let window = self.window, window.isVisible { window.close() } else { self.show() }
        }
        hotKeys.start()
        #if !APP_STORE
        updates.checkIfDue()
        #endif
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await sync.syncNow() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return false
    }

    fileprivate let presentation = NotePresentation()

    func show(settings: Bool = false) {
        if presentation.historyPage == nil { presentation.showingSettings = settings }
        if window == nil {
            let panel = NoteWindow(contentRect: NSRect(x: 0, y: 0, width: Theme.Size.noteWindowWidth,
                                                     height: Theme.Size.noteWindowHeight),
                                 styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                                 backing: .buffered, defer: false)
            presentation.resizeForHistory = { [weak panel] open in panel?.resizeForHistory(open) ?? .zero }
            let view = NoteView(store: store, presentation: presentation, swipes: panel.swipes,
                                settings: SettingsView(hotKeys: hotKeys, sync: sync, store: store) { [presentation] in
                                    presentation.showingSettings = false
                                }) {
                [weak self] in self?.window?.close()
            }
            let host = NSHostingView(rootView: view)
            host.sizingOptions = []
            // The custom toolbar occupies the transparent title bar inside the window frame.
            host.safeAreaRegions = []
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
        if !settings && presentation.historyPage == nil { store.requestEditorFocus() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            store.checkpointEdits()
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
