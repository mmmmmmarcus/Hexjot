# Hexjot

Standalone floating Markdown notes for macOS 26 and iOS 26. The two targets compile the same Shared sources. No running launcher is required.

Use Xcode 26 and XcodeGen. Run `xcodegen generate` after adding files, then build Hexjot or HexjotMobile. Run `bash Tools/test.sh` for the standalone harnesses.

Hexjot has six reusable notes in a fixed order. On a fresh install the first note is an editable Markdown welcome on black glass. Use the emoji to switch pages. Settings can reopen the welcome or restore it in an empty note. Clear Note removes the title, body and images while keeping the page, emoji and color. Untouched pages are local defaults until edited. Existing notes keep their IDs and customizations. If an older archive exceeds the available spaces, the most recently created legacy notes are shown and the rest remain in the archive and sync data.

On Mac, Control-Option-Command-Period toggles the window. Command-0 shows the window. Use the Notes menu to switch notes, or swipe horizontally over the editor to slide the title, images and text together with the paper and preview the adjacent page. Release after a fifth of the window width (up to 112 pt) or flick to switch. A short, slow swipe returns to the current note. Press Command-Comma (⌘,), swipe right from the first note, or choose Settings from the three-dot button’s context menu to open Settings in the same window. Swiping past the last note springs back. Settings shows the iCloud sync status.

On iPhone and iPad, open **… → Settings → App Icon** to pick a single letter A–Z for the Home Screen icon. Tap a letter to preview it, then confirm to apply. Choose J to restore the default. Each device keeps its own icon. The Mac uses J. See the [Blender source and export instructions](Design/MetalStud/V4/README.md).

## Editing

Each device remembers the caret and vertical scroll offset of each page independently. With the editor focused, use these shortcuts on Mac or an iPhone or iPad with a hardware keyboard.

| Shortcut | Action |
| --- | --- |
| ⌘1 through ⌘6 | Open a page by number |
| ⌘F | Find text in the current body on iPhone and iPad |
| ⌘Return | Check or uncheck the task on the current line |
| ⇧⌘M | Toggle Markdown highlighting around a selection with `==text==` |
| ⌃⌘↑ or ⌃⌘↓ | Move a list item with its children among siblings |

Drag a bullet, number or checkbox on Mac to reorder items. On touch screens use the move buttons above the keyboard. Numbered lists renumber automatically. Fenced code blocks get basic keyword, type, string, number and comment colors.

On Mac, the first line is a fixed-style title. Return or Down moves to the start of the body. Up on the first body line or Backspace at the start returns to the title. Drag an edge or corner to resize the window. Long notes scroll within it.

On Mac, click the three-dot button to change the emoji, choose a background, adjust tint strength, clear the note or view its cleared versions. Right-click the glass preview for Clear, the blank preview for Dots or Grid, or the three-dot button for Add Image and Settings. Only Glass shows color controls. Tint strength snaps from 10% to 100% in 10% steps. The selected color syncs with the note, and tint strength stays on this Mac.

On iPhone and iPad, swipe horizontally to turn the entire page. Pull the first note to the right about half a page to reveal Settings. A shorter swipe to the left takes you back. Tap **…** to change the emoji, choose a background, adjust the glass tint in 10% steps, or open history in the customization sheet. The system navigation bar places **…** at its trailing edge. Long-press the glass preview for Clear or the blank preview for Dots and Grid. Long-press **…** for Photos, Files, Find, Search and Settings.

**Dark Glass** syncs as a per-note style. On Mac it blurs the desktop behind the window. On iPhone and iPad, select Dark Glass to request camera access. If you decline, the previous background stays selected. Tap Dark Glass again to open Settings. Once authorized, active Dark Glass notes show a blurred rear-camera preview under a dark wash. No video is saved or synced. The background stays dark when the camera is off or unavailable, or when Reduce Transparency is enabled.

Choose **… → Time Machine…** to search the last 60 days, select a timestamp and preview or restore the title, text and images. On iPhone and iPad, drag down the right-hand scale for older drafts or up for newer ones. Tap the magnifier to search titles and text, then tap Revert to restore the visible card. Restoring backs up the current nonempty contents and keeps the page’s emoji and color. Hexjot saves versions after 30 seconds of inactivity, at five-minute intervals while typing, and before clearing or removing images.

On Mac, drag down on the right-hand scale for older versions or up for newer ones. Press Command-F to search. Note switching is locked while browsing. Use Revert to restore the preview or the back arrow to leave without changes.

With iCloud enabled, versions (including older Recently Cleared copies) sync through the same private CloudKit database as notes. Each version is a separate immutable Note record with a non-UUID name so older clients ignore it. Offline changes are queued. Expired versions are removed from iCloud on a subsequent sync. Local-only devices keep their own history.

Use the page menu to attach images from files, or on iOS from Photos. Pasting images also works. Attachments appear under the title and open in a larger preview. Each image can be up to 20 MiB. The original bytes are stored once per device in `notes.images` beside `notes.json`. Back up both together.

## Renamed from Jotter

Hexjot was called Jotter. The bundle identifiers changed from `com.marcusfei.jotter` to `com.marcusfei.hexjot` (iOS: `com.marcusfei.hexjot.ios`), and the iCloud container changed from `iCloud.com.marcusfei.jotter` to `iCloud.com.marcusfei.hexjot`.

On first launch the Mac app copies Jotter's `notes.json` and display preferences, shortcuts and window frame into Hexjot's own locations. The originals stay where they were. Sync starts over in the new container: the Mac uploads every Note, and iPhone and iPad download them. The old container is no longer used. Quit Jotter before opening Hexjot, so the two apps don't both claim the keyboard shortcuts.

## iCloud sync

Notes sync through CloudKit, in the private database of container `iCloud.com.marcusfei.hexjot`. The Mac syncs automatically. On a new iPhone or iPad installation, choose Enable iCloud Sync in Settings to sync with devices signed in to the same Apple Account.

- Each Note is one record in the `Notes` zone, named by the Note's id. The text and colour are stored as encrypted values.
- Each page uses an ordered `images` asset list and an encrypted `imageIDs` string on its own Note record. A receiver verifies the SHA-256 identifiers before adopting new files. Deploy both fields in the production schema before release. Update all clients together so older builds do not drop attachment references.
- The newer edit wins. A deletion always wins: deleting a Note replaces its record with a deletion record, so a device that was offline cannot bring it back.
- `CKSyncEngine` handles scheduling, push notifications and retries. Its state and the last known server version of each Note are kept in `cloudkit-state-production.json` next to `notes.json`. Both targets explicitly use Production even when built locally. The first launch rebuilds sync state from the cloud and local notes, leaving the previous `cloudkit-state.json` untouched.
- When sync starts, each device uploads its local Notes and merges what is already in iCloud. When signed out of iCloud, Notes stay on the device and upload after signing in.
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
