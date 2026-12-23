# Hexjot

Standalone floating Markdown notes for macOS 26 and iOS 26. The two targets compile the same Shared sources. No running launcher is required.

Use Xcode 26 and XcodeGen. Run `xcodegen generate` after adding files, then build Hexjot or HexjotMobile. Run `bash Tools/test.sh` for the standalone harnesses.

Hexjot has six reusable notes in a fixed order. A fresh install starts with a welcome, advanced tips and four blank pages. Use the numbered emoji to switch pages. Clear Note removes the title, body and images while keeping the page, emoji and color. Untouched pages are local defaults until edited. Existing notes keep their IDs and customizations. If an older archive exceeds the available spaces, the most recently created legacy notes are shown and the rest remain in the archive and sync data.

On Mac, Control-Option-Command-Period toggles the window. Command-0 shows the window. Use the Notes menu to switch notes. Settings shows the iCloud sync status.

On iPhone and iPad, pick a single letter A–Z for the Home Screen icon when you first open Hexjot, or use **… → Settings → App Icon** at any time. Tap a letter to preview it, then confirm to apply. Choose J to restore the default. Each device keeps its own icon. The Mac uses J. See the [Blender source and export instructions](Design/MetalStud/V4/README.md).

## Editing

Each device remembers the caret and vertical scroll offset of each page independently. With the editor focused, use these shortcuts on Mac or an iPhone or iPad with a hardware keyboard.

| Shortcut | Action |
| --- | --- |
| ⌘1 through ⌘6 | Open a page by number |
| ⌘F | Find text in the current body |
| ⌘Return | Check or uncheck the task on the current line |
| ⇧⌘M | Toggle Markdown highlighting around a selection with `==text==` |
| ⌃⌘↑ or ⌃⌘↓ | Move a list item with its children among siblings |

Drag a bullet, number or checkbox on Mac to reorder items. On touch screens use the move buttons above the keyboard. Numbered lists renumber automatically. Fenced code blocks get basic keyword, type, string, number and comment colors.

Open the palette in the toolbar to customize the current page. Translucent offers a transparency slider and a tint. Clear reveals the desktop on Mac or the app background on iOS. Notebook offers blank, lined, dotted and grid paper. Each device remembers each page’s background, paper and transparency. Preset and custom tints sync with the note. On Mac, Auto Highlight increases contrast while the pointer is over the window.

On Mac, Auto-Size Window Height follows the content up to the available screen space or 85% of the usable display. Resizing vertically by hand turns it off. Enable it again in the appearance panel.

Open Recently Cleared from the page menu to preview and restore a previous title, body and attachments. A restore saves the current nonempty contents first. This history stays on the device for 60 days. Clears and restores sync as ordinary edits.

Use the page menu to attach images from files, or on iOS from Photos. Pasting images also works. Attachments appear under the title and open in a larger preview. Each image can be up to 20 MiB. The original bytes are stored once per device in `notes.images` beside `notes.json`. Back up both together.

## Renamed from Jotter

Hexjot was called Jotter. The bundle identifiers changed from `com.marcusfei.jotter` to `com.marcusfei.hexjot` (iOS: `com.marcusfei.hexjot.ios`), and the iCloud container changed from `iCloud.com.marcusfei.jotter` to `iCloud.com.marcusfei.hexjot`.

On first launch the Mac app copies Jotter's `notes.json` and display preferences, shortcuts and window frame into Hexjot's own locations. The originals stay where they were. Sync starts over in the new container: the Mac uploads every Note, and iPhone and iPad download them. The old container is no longer used. Quit Jotter before opening Hexjot, so the two apps don't both claim the keyboard shortcuts.

## iCloud sync

Notes sync through CloudKit, in the private database of container `iCloud.com.marcusfei.hexjot`. Every Mac, iPhone and iPad signed in to the same Apple Account syncs automatically. There is nothing to set up in the app.

- Each Note is one record in the `Notes` zone, named by the Note's id. The text and colour are stored as encrypted values.
- Each page uses an ordered `images` asset list and an encrypted `imageIDs` string on its own Note record. A receiver verifies the SHA-256 identifiers before adopting new files. Deploy both fields in the production schema before release. Update all clients together so older builds do not drop attachment references.
- The newer edit wins. A deletion always wins: deleting a Note replaces its record with a deletion record, so a device that was offline cannot bring it back.
- `CKSyncEngine` handles scheduling, push notifications and retries. Its state and the last known server version of each Note are kept in `cloudkit-state-production.json` next to `notes.json`. Both targets explicitly use Production even when built locally. The first launch rebuilds sync state from the cloud and local notes, leaving the previous `cloudkit-state.json` untouched.
- On first launch each device uploads its local Notes and merges what is already in iCloud. When signed out of iCloud, Notes stay on the device and upload after signing in.
- Both targets use automatic signing (team Q9MD524YL5) with the iCloud (CloudKit) and push entitlements. A Developer ID release of the Mac app needs a Developer ID provisioning profile that includes the same iCloud container. Before shipping, deploy the CloudKit schema from Development to Production in CloudKit Console.

Earlier builds synced through a Markdown folder in iCloud Drive. That folder is no longer read or written, and it is left as it was.

## One-time Mac migration

Before first launch, quit both apps. Run the following from this directory.

```sh
mkdir -p build
swiftc -swift-version 6 Shared/Note{Engine,Editing,Images,Store,SyncDocument}.swift Tools/migrate.swift -o build/migrate
build/migrate
build/migrate --apply
```

The first run validates the source with a temporary copy. Applying requires a nonempty v2 archive, refuses to replace existing notes, and transfers display preferences, shortcuts and the selected sync folder. Keep the previous desktop editor closed to avoid two sync clients. The old local archive stays in place. iOS uses a new app container and requires selecting the shared folder again.
