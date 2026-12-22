# Hexjot

Standalone floating Markdown notes for macOS 26 and iOS 26. The two targets compile the same Shared sources. No running launcher is required.

Use Xcode 26 and XcodeGen. Run `xcodegen generate` after adding files, then build Hexjot or HexjotMobile. Run `bash Tools/test.sh` for the standalone harnesses.

On Mac, Control-Option-Command-Period toggles the window. Add Shift to create a note. Command-0 shows the window. Use the Notes menu to switch notes. Settings shows the iCloud sync status.

## Renamed from Jotter

Hexjot was called Jotter. The bundle identifiers changed from `com.marcusfei.jotter` to `com.marcusfei.hexjot` (iOS: `com.marcusfei.hexjot.ios`), and the iCloud container changed from `iCloud.com.marcusfei.jotter` to `iCloud.com.marcusfei.hexjot`.

On first launch the Mac app copies Jotter's `notes.json` and display preferences, shortcuts and window frame into Hexjot's own locations. The originals stay where they were. Sync starts over in the new container: the Mac uploads every Note, and iPhone and iPad download them. The old container is no longer used. Quit Jotter before opening Hexjot, so the two apps don't both claim the keyboard shortcuts.

## iCloud sync

Notes sync through CloudKit, in the private database of container `iCloud.com.marcusfei.hexjot`. Every Mac, iPhone and iPad signed in to the same Apple Account syncs automatically. There is nothing to set up in the app.

- Each Note is one record in the `Notes` zone, named by the Note's id. The text and colour are stored as encrypted values.
- The newer edit wins. A deletion always wins: deleting a Note replaces its record with a deletion record, so a device that was offline cannot bring it back.
- `CKSyncEngine` handles scheduling, push notifications and retries. Its state and the last known server version of each Note are kept in `cloudkit-state.json` next to `notes.json`.
- On first launch each device uploads its local Notes and merges what is already in iCloud. When signed out of iCloud, Notes stay on the device and upload after signing in.
- Both targets use automatic signing (team Q9MD524YL5) with the iCloud (CloudKit) and push entitlements. A Developer ID release of the Mac app needs a Developer ID provisioning profile that includes the same iCloud container. Before shipping, deploy the CloudKit schema from Development to Production in CloudKit Console.

Earlier builds synced through a Markdown folder in iCloud Drive. That folder is no longer read or written, and it is left as it was.

## One-time Mac migration

Before first launch, quit both apps. Run the following from this directory.

```sh
mkdir -p build
swiftc -swift-version 6 Shared/Note{Engine,Store,SyncDocument}.swift Tools/migrate.swift -o build/migrate
build/migrate
build/migrate --apply
```

The first run validates the source with a temporary copy. Applying requires a nonempty v2 archive, refuses to replace existing notes, and transfers display preferences, shortcuts and the selected sync folder. Keep the previous desktop editor closed to avoid two sync clients. The old local archive stays in place. iOS uses a new app container and requires selecting the shared folder again.
