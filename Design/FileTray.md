# File Tray

File Tray holds references to files while you switch windows. Clicking the header or the empty tray pins the **whole deck** under its menu bar icon. Closing the deck ends the pin. The files stay in the tray until you use them, remove them, or quit Dropdeck.

## A trip from Downloads to Mail

1. Find **File Tray** above **App Bundles** on first launch. On an existing deck, add it from **Customize → Available Cards → Files & Drives**.
2. Open Dropdeck and click the empty tray. The deck stays in place. The pin fills in the card header. The footer stays unchanged. Switch to Finder on the same desktop or another Space and select a PDF and a photo.
3. Drag both onto the tray. The whole card highlights. Release to see two named thumbnails. You can collect more files from another window without pinning again.
4. Click the menu bar icon to close the deck. Later, with the draft ready, press ⌃⌥D. Both files are visible immediately. Drag the photo straight into Mail. Only the PDF remains. To switch windows again before dragging, click the tray header to pin.

## Card and panel states

Use a full-width card, 316 pt inside the 340 pt panel, with the same 12 pt inset, 12 pt corner radius, quiet fill and semibold label as the other cards. Reserve a 76 pt content area in every state so the first drop doesn't shift adjacent cards. Use the system accent and native file icons.

| State | Card | Panel |
| --- | --- | --- |
| Empty | Tray symbol, **File Tray**, outline pin. **Click to pin the deck** in a dashed well. Click the header or the well to pin. | Normal outside-click dismissal. |
| Pinned | Filled pin. **Drop files here** with **Originals stay in place**. | Keep the same anchor, scroll position and other cards. The pin reflects only the hold requested by File Tray. macOS may independently keep the deck open. |
| Valid drag over card | Solid accent outline, soft accent fill, **Add 2 files** using the actual count. Overlay the well without reflow. | Give one light trackpad tap on entry. Leaving or cancelling restores the prior state. |
| Occupied | Count beside title and pin. One horizontal row of four 68 pt tiles with 6 pt gaps. Scroll horizontally for more. Show the newest addition. | Contents and pin are independent. The header toggles the pin. Dragging a tile never toggles it. |

Click the filled pin to return to ordinary dismissal without closing. The menu bar icon and ⌃⌥D close the panel and reset pinning. Entering Customize releases the hold. Preserve existing explicit close actions, including opening Settings. Escape cancels a drag first. Otherwise preserve existing editor and folder navigation, then close when Dropdeck has focus. Never capture Escape from another app.

## Selecting files

Click a tile to select just that file. Shift-click another tile to select the range between them. Shift-click again to adjust the range. Command-click adds or removes one file at a time. Command-Shift-click adds a range to the current selection. Space and Shift-Space work like click and Shift-click on a focused tile. Selected tiles have a tinted background, and the header shows how many are selected. Choose **Deselect All** from the context menu to clear the selection.

Press **⌘⌫** to remove all selected files from the tray. Originals stay on disk. Text fields keep their normal editing shortcuts.

Drag any selected file to take the group in tray order. Right-click a selected file to copy the group or remove it from the tray. On an unselected file these actions apply to that file alone. The **×** always removes just its own tile.

## What “temporary” means

- Accept one or more existing local file URLs from Finder. Keep ordered in-memory references only. No staging directory, persistent paths, automatic expiry or background copying. Edits to an original are reflected when it is dragged out. Closing, reordering or hiding the card preserves its contents for this app session.
- Keep one entry per file identity. Re-dropping a file shows **Already in tray**. Different files with the same name stay distinct. Preserve the extension when truncating names and show the full path on hover. Reject web links, text, folders and file promises in the first version. Accept valid items in a mixed drop and show a short skipped count.
- Offer a copy operation on drag out. A successful external drop removes only the dragged references. Cancelling, dropping back on the tray or dropping on a target that refuses the files preserves the selection. If a selected file is unavailable, block the group drag or copy until the user restores, removes or deselects that file. A destination may accept a drag before an upload finishes. Keep the deck pinned until explicitly dismissed, even after the last item leaves.
- A tile's **×** removes its reference. The original stays in place. If the original disappears or its identity changes, show **Unavailable** and allow removal. Never silently send another file now occupying the path.
- Use real buttons for pinning and individual removal. Expose the pin state, file count and full filenames to VoiceOver. Provide **Add Files…** via the tray context menu and **Copy** and **Remove from Tray** per item for keyboard users. Copying to the clipboard retains the item. Respect Reduce Motion.

## Implementation

- [DeckCard.swift](../Dropdeck/Deck/DeckCard.swift) registers the full-width card as `fileTray`. First launch and **Restore Defaults** place it in the former **Keep Awake** slot. Saved and legacy layouts stay unchanged. **Keep Awake** remains available through **Customize**.
- [PanelState](../Dropdeck/PanelState.swift) tracks the tray’s request to stay open. [PanelController](../Dropdeck/PanelController.swift) switches the popover to [application-defined dismissal](https://developer.apple.com/documentation/appkit/nspopover/behavior-swift.enum/applicationdefined) and raises its window to at least floating level for that request. The window joins all Spaces and eligible full-screen apps. Releasing the pin restores normal dismissal and the previous window settings.
- [FileTrayCard](../Dropdeck/FileTray/FileTrayCard.swift) uses a SwiftUI drop target and an AppKit drag handle for each tile. [FileTrayStore](../Dropdeck/FileTray/FileTrayStore.swift) keeps the file URLs, device and inode numbers for the session. Check identity when reopening and before exporting. Atomic file replacement can make a reference unavailable even if its filename stays the same.
- [FileTrayDrag](../Dropdeck/FileTray/FileTrayDrag.swift) reads file URLs in their original order and offers external destinations a [copy](https://developer.apple.com/documentation/appkit/nsdragoperation/copy). Only an accepted copy in [the drag completion callback](https://developer.apple.com/documentation/appkit/nsdraggingsource/draggingsession(_:endedat:operation:)) removes an entry.

## Manual checks

Exercise Finder → tray → Mail and Finder → tray → another folder. Include close/reopen, Escape during drag, a rejected drop and returning to normal outside-click dismissal. Test a long scrolled deck and a second display. Confirm quit/relaunch starts empty.
