# Jotter

Standalone floating Markdown notes for macOS 26 and iOS 26. The two targets compile the same Shared sources. No running launcher is required.

Use Xcode 26 and XcodeGen. Run `xcodegen generate` after adding files, then build Jotter or JotterMobile. Run `bash Tools/test.sh` for the standalone harnesses.

On Mac, Control-Option-Command-Period toggles the window. Add Shift to create a note. Command-0 shows the window. Use the Notes menu to switch notes and Settings to connect a Markdown folder. Select that same folder on iPhone or iPad. The hidden .spotter-notes.json deletion ledger and existing Markdown format remain compatible.

## One-time Mac migration

Before first launch, quit both apps. Run the following from this directory.

```sh
mkdir -p build
swiftc -swift-version 6 Shared/Note{Engine,Store,SyncDocument}.swift Tools/migrate.swift -o build/migrate
build/migrate
build/migrate --apply
```

The first run validates the source with a temporary copy. Applying requires a nonempty v2 archive, refuses to replace existing notes, and transfers display preferences, shortcuts and the selected sync folder. Keep the previous desktop editor closed to avoid two sync clients. The old local archive stays in place. iOS uses a new app container and requires selecting the shared folder again.
