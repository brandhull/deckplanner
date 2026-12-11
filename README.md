# DeckPlanner

<p align="center"><img src="Design/ios-1024.png" width="128" alt="DeckPlanner icon"></p>

A small, local-only Mac app for planning how you'll lay out an Elgato Stream Deck **before**
you open Elgato's software, or before the device even arrives. Type a name into each key, color
it, group keys by row and column, spread a plan across pages and folders, and save the whole
thing to a file.

> **A personal project, shared as-is.** I built this for myself and use it to plan my own
> Stream Deck XL. There is no support and no promised timeline, but bug reports and ideas are
> welcome: please [open an issue](../../issues). MIT licensed, so you are free to fork it.
> DeckPlanner is not affiliated with or endorsed by Elgato or Corsair. "Stream Deck" is a
> trademark of its owner.

<p align="center">
  <img src="Design/screenshots/dark.png" width="800" alt="A streaming layout planned in DeckPlanner (dark)">
</p>

DeckPlanner **does not talk to a Stream Deck or to Elgato's software**. It is a planning
board: nothing here is sent to your device, and nothing leaves your Mac.

## What it does

- **An 8 × 4 grid** that matches the Stream Deck XL's 32 keys (other models are planned, see the
  [roadmap](#roadmap-other-stream-deck-models)).
- **Type into any key.** Select a key and start typing, or press Return or double-click.
  Names are centered and can use up to **two lines** (Shift-Return or Option-Return adds the second).
- **Color keys.** Twelve colors along the bottom bar. Select several keys and one click colors
  them all.
- **Select many keys at once.** Drag to select a block, Shift-click for a range, Command-click to
  add or remove keys, or click a row or column number to select the whole line.
- **Name rows and columns.** Type straight into the labels beside and above the grid.
- **Pages.** Add as many pages as you like with **+** and step between them with the arrows. One
  grid shows at a time, just like the device.
- **Folders.** Turn any key into a folder. Open it (double-click or ⌘↓) and you get its own
  blank page, or the page you planned there earlier. Folders nest, and a breadcrumb plus **Back**
  (⌘↑) gets you out.
- **Hover notes.** Right-click a key and choose **Add Note…** to explain what the shortcut will
  do. The note shows when you hover that key, and a small speech-bubble marks keys that have one.
- **Copy, cut and paste** keys (text, color, notes and folders, including everything inside a
  folder). Copy a block and paste it somewhere else, or copy one key and paste it over many.
- **Undo and redo** (⌘Z, ⇧⌘Z) for key changes, page changes and pastes.
- **Save the whole set of layouts** to a single file (⌘S), and open one later (⌘O).
- **Light and dark mode**, with a toggle in the top right. It follows your Mac until you choose.
- **Automatic saving.** Everything is also saved as you work, so quitting never loses a plan.

## Screenshots

| | |
|---|---|
| ![Folder view](Design/screenshots/folder.png) | ![Light mode](Design/screenshots/light.png) |
| Opening a folder gives you its own page, with a breadcrumb and Back. | Light mode, with a key selected. |

## Keyboard shortcuts

| | |
|---|---|
| Type, or ↩ / double-click | Edit the selected key |
| ⇧↩ or ⌥↩ | Add the second line (while editing) |
| ↩ or Esc | Finish editing, or cancel it |
| Arrow keys, ⇧+arrows | Move the selection, or extend it |
| ⌘A | Select all keys on the page |
| ⌫ | Clear the text of the selected keys |
| ⌘C, ⌘X, ⌘V | Copy, cut, paste keys |
| ⌘Z, ⇧⌘Z | Undo, redo |
| ⌘↓ / ⌘↑ | Open the selected folder / go back |
| ⌘← / ⌘→ | Previous / next page |
| ⌘S, ⇧⌘S | Save all layouts, save as… |
| ⌘O | Open a saved set of layouts |

## Saving and where your data lives

DeckPlanner saves automatically to
`~/Library/Application Support/DeckPlanner/plan.json`. That is the working copy.

**File ▸ Save Layouts** (⌘S) writes the whole set (every page and every folder) to a
`.deckplanner` file you choose, so you can keep named copies, back them up, or move them to
another Mac. The first save asks where; after that ⌘S saves to the same file. **Open Layouts…**
loads one (it asks before replacing what's in the app). A `.deckplanner` file is plain, readable
JSON.

## Install

You need a Mac on macOS 14 or later with the Swift toolchain (Xcode or the command line tools).

```bash
git clone https://github.com/brandhull/deckplanner.git
cd deckplanner
./build.sh                       # makes DeckPlanner.app in this folder
cp -R DeckPlanner.app /Applications/
```

`build.sh` signs with the first "Apple Development" certificate in your keychain, and falls back
to an ad-hoc signature (fine on your own Mac) if there isn't one. Set
`DECKPLANNER_SIGN_IDENTITY` to choose another.

**Versions.** The version is set at the top of `build.sh` and the build number is the git commit
count, so commit first and then build.

## How it's built

A single SwiftUI app with no dependencies and no network access, built with Swift Package
Manager and wrapped into an `.app` by `build.sh`.

- `Sources/DeckPlanner/DeckPlannerApp.swift`: the model (`Tile`, `Page`, `Doc`), the `Store`
  (selection, editing, pages and folders, undo, copy and paste, saving) and all the views.
- `scripts/`: the icon pipeline. `trace_hand.py` and `build_icon_svg.py` turn a reference
  drawing into the icon's vector art, and `generate_icon.swift` renders `AppIcon.icns` (it needs
  `rsvg-convert` from `librsvg`). You only need these if you want to redraw the icon.

## Roadmap: other Stream Deck models

Today DeckPlanner plans the **Stream Deck XL** (8 × 4, 32 keys). The plan for supporting the
rest of the family:

| Model | Keys | Grid | Besides the keys |
|---|---|---|---|
| Stream Deck Mini | 6 | 3 × 2 | |
| Stream Deck (original / Classic) | 15 | 5 × 3 | |
| Stream Deck Neo | 8 | 4 × 2 | Info screen and two touch buttons |
| Stream Deck + (Classic) | 8 | 4 × 2 | Dials and a touch strip |
| **Stream Deck XL** *(supported)* | 32 | 8 × 4 | |
| Stream Deck + XL | 36 | 9 × 4 | Dials and a touch strip |

(The extras on the Neo and the + models need checking against Elgato's current specs before
anything is built for them.)

**1. Device profiles under the hood.** Add a `DeviceModel` (name, columns, rows, extras) and
replace the fixed 8 × 4 constants in `Store` with the current model's size. Tile arrays, row and
column labels, selection, rectangle selection, arrow-key movement, copy and paste, and the
window's tile-size calculation all already work from columns and rows, so they follow.

**2. A model per layout set.** `Doc` gains a `device` field and a file format version.
Existing files and saves count as the XL, so nothing already planned breaks. One model per set,
so every page and folder in it shares the same grid, as on the real device.

**3. Changing model without losing work.** Switching a set to a smaller model keeps keys by their
(row, column) position. Keys that no longer fit aren't deleted: they're parked and come back if
you switch to a bigger model again. Pasting a block bigger than the grid is clipped at the edge,
as it is today.

**4. Choosing a model.** A model dropdown in the top-left corner of the window, the empty space
opposite the theme and delete buttons. Picking a model switches the layout immediately, with no
separate setup step. If the current layout set has changes that haven't been saved to a
`.deckplanner` file, switching first prompts to save them (save, discard, or cancel), so nothing
is lost by accident. A new layout set starts from the same dropdown. The window shows the right
grid for the chosen model, with larger keys on the small models.

**5. The extras.** Dials and the touch strip (Stream Deck +, + XL) get their own row under the
keys: a dial has a turn, a press and a touch, and the strip is one wide, plannable area. The
Neo's info screen and touch buttons would be small fixed tiles. These are stored per page as
extra tiles next to the keys.

**6. Checks.** Each model at the smallest window size, saving and reopening a set for each
model, and switching models back and forth.

## License

The code is [MIT](LICENSE) licensed. The app icon artwork (`Design/`, `Resources/AppIcon.icns`)
is part of this personal project but is **not** covered by that license; if you fork DeckPlanner,
please use your own icon.
