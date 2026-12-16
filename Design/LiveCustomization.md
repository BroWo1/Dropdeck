# Live deck customization

**Customize** expands the existing popover into two independently scrolling columns. Available Cards opens on the left. The live deck stays mounted on the right with **Done** in its footer. AppKit positions the wider popover around the menu bar icon.

## Layout

Both columns are 340 pt wide. With 12 pt insets and 10 pt gaps, full cards measure 316 pt and paired cards measure 153 pt each. The editor uses the visible height of the display under the status item with a 36 pt margin. Done restores the content-sized deck and its 680 pt cap. On displays too narrow for both columns, switch between Available and Deck in the footer.

A lone half in the library stays half width even when search returns one match. On the deck, it fills the row until a second half joins it. This keeps the layout consistent when leaving Customize.

## Available Cards

All sections start expanded. Click any heading to collapse or reopen just that section. Search shows all matching sections and lets you collapse them independently. Clearing the search restores the sections you had open. Only hidden cards appear. Quick Reminder is still a placeholder and stays out of the library.

| Section | Cards |
| --- | --- |
| Performance | Activity, Memory, Thermal, Battery, Storage, Network, Top Processes |
| Files & Drives | File Tray, Drives |
| Productivity | Next Event, Keep Awake, App Bundles |
| Custom Scripts | Saved scripts with their own names and symbols |

## Interactions

- **+** appends and reveals the card. **−** hides it and preserves its contents. Undo reverses layout changes during this edit session. The pencil opens a script's settings.
- Drag a card between columns or within the deck. The dashed slot shows its destination. A full card lands between rows. Drag a half to the right edge of a lone half to pair them. The deck scrolls near its edges.
- Escape cancels the drag, clears a search or exits Customize in that order. Done keeps completed changes. Closing the popover clears the search and undo history.
- Use the context menu, arrow keys on a focused removal button or VoiceOver actions to change the order. Reduce Motion suppresses the spring transitions.
- Live readings continue while card controls are inactive. Entering Customize releases a File Tray pin and preserves the files.

## Implementation

[DeckEditor](../Dropdeck/Deck/DeckEditor.swift) takes a snapshot of the mounted card for the lift. It tracks a temporary order while the pointer moves and writes to [DeckStore](../Dropdeck/Deck/DeckStore.swift) only on release. [DeckGeometry](../Dropdeck/Deck/DeckLayout.swift) uses the measured heights from the start of the drag and a 12 pt threshold to keep neighboring cards from oscillating. [DeckPanelView](../Dropdeck/DeckPanelView.swift) owns the network and process sampling tasks so moving between the library and deck does not start duplicate sampling loops.

## Checks

Test the joined popover with a pinned File Tray, search, add and undo, drag from the library, reorder across an uneven pair, then close and reopen. Also check a long scrolled deck, an empty deck, limited display space and Reduce Motion.
