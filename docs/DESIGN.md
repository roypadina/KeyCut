# KeyCut design plan

Written before the code (mac-design, Build mode). Rule IDs refer to the mac-design rule list.

1. **Archetype:** menu bar extra, panel style (look-up + triage) + a sidebar window "Shortcuts"
   + Settings. AppKit `@main`, `NSStatusItem` + non-activating `NSPanel`; every real window is
   AppKit-hosted (`NSHostingController`) and shown through `AccessoryWindows` (`.regular` while open,
   `.accessory` after). `LSUIElement`.
2. **Information architecture:** panel = search → Review (one folded row, collapsed at every open; expanded, the 3 newest and "+N more" into the window; a search shows every match) →
   the app you were in (yours, then its shown built-in rows) → Global → other apps A–Z → shown General, Edit,
   Windows & Tabs, macOS groups (8 built-in rows each before "Show N More") → the day's "Not used lately" row;
   while searching, a Built-in section of hidden matches (≤ 5). One keycap per row, description first. Window =
   sidebar [All Shortcuts · Review · Global · On This Mac · Not Used Lately | Apps: icon, name, count | Library ·
   Ignored] → that page's list. Built-in rows are view rows only (never kept, counted or offered); the active
   preset decides which list (display only: no engine reads it). One list builder (`KeptGroups.make`) serves both.
3. **Entry points:** status item left click (panel) · right/Control-click (menu; the panel's ⋯ is the same
   menu) · the user's hotkey (panel; no default) · reopening KeyCut from Finder/Raycast (Shortcuts window
  , Settings before).
4. **Command map:**

   | Command | Where | Keys |
   |---|---|---|
   | Open / close quick list | status click, hotkey, status menu | user's hotkey |
   | Open Shortcuts Window | status menu, panel footer, reopen | ⌘O in the panel |
   | Remember… | Review row button, Return on a Review row, window Review page, Shortcut menu | Return (row) |
   | Dismiss (this time) / Ignore Forever | one button each on a Review row, context menu, Shortcut menu; ⌫ in the window's Review list (Dismiss) | ⌫ (window list) |
   | Edit… | Return / double-click on a row, context menu, Shortcut menu | Return (row) |
   | Delete | context menu, Shortcut menu, ⌫ in the window list | ⌫ (window list) |
   | Undo / Redo | panel Undo strip; Edit menu | ⌘Z / ⇧⌘Z (window) |
   | New Shortcut… | panel +, status menu, File menu, window toolbar | ⌘N |
   | Find a Free Shortcut… | panel footer, status menu, File menu, window toolbar | — |
   | Filter by app / jump | panel filter menu, ⌘↑/⌘↓; window sidebar | ⌘↑ / ⌘↓ (panel) |
   | Search | panel field (always focused); window toolbar | ⌘F (window) |
   | Show/Hide Sidebar | View menu | ⌃⌘S |
   | Settings… | status menu, ⋯, App menu | ⌘, |
   | About KeyCut · Check for Updates… · Show Support Prompt Now (⌥) | status menu, ⋯ (About also App menu) | — |
   | KeyCut Guide | ? in the panel footer and window toolbar, Help menu, status menu, ⋯, Settings › General; once by itself for anyone who hasn't seen it | ← → Return Esc (in the guide) |
   | What's New in KeyCut | Help menu and status menu (once a released news page exists; "New" badge while pages wait); once by itself after an update with pages; ⌥ status menu › Show All What's New Pages | ← → Return Esc |
   | Quit KeyCut | status menu, ⋯, App menu | ⌘Q |
   | Close panel | Esc (after clearing search), click outside | Esc |

5. **States:** panel — no shortcuts yet (+ New Shortcut…), 0 kept + Review (the folded Review row + "Your list is empty"
   block), no match (+ Clear Search), filter empty (+ Show All Apps), permission missing / paused banner,
   inline Remember, Undo strip. Editor — no combo (Record), recording hint, Free / Also used by / May be
   shadowed line. Finder — no ⌘/⌃ chosen, nothing selected, taken key (owners + memorable keys), free key
   (Use …). Window — All empty, Review empty, search no result. Storage — unchanged (bad file moved
   aside, start empty).
6. **Permissions:** Input Monitoring, asked from Welcome step 1, Settings › General row with state + one deep link,
   Secure Input footnote. Accessibility, optional, only for reading open apps' menus: asked only from Allow… (On This
   Mac's explainer row or Settings › General), never at launch or in Welcome; the toggle "Read app menus" turns the
   feature off without revoking the grant. `MenuScanner` is the only AX code: attribute reads only, a messaging
   timeout, a privacy filter before anything is kept, off the main thread.
   **Guide:** the KeyCut Guide is a six-page tour, which FLW-1 (no tours) argues against; Roy asked for it. It keeps to
   FLW-2. It follows the Padina guides design (GuideKit: `GuideState.swift` + `GuideWindow.swift`, app-agnostic;
   `GuideContent.swift` holds KeyCut's pages). Pages carry `introduced` and, once changed, `updated` + `changed`; an
   upgrade from F to T shows every news page with F < stamp ≤ T once, oldest first ("New in …" / "Updated in …");
   unreleased pages are stamped `NEXT` and get the version at the bump. A fresh install gets the tour after Welcome;
   What's New opens 3 s after a launch the user made when pages wait (always on: no Settings switch). A launch the system made (login item, read from the launch Apple event) opens nothing: a "New"
   badge waits in the status menu until the user opens KeyCut again. Done, Skip, ✕, ⌘W or Esc mark everything shown
   as seen; quitting with it open does not. State: five UserDefaults keys (`guide.tourDue`, `guide.tourSeenVersion`,
   `guide.newsSeenVersion`, `guide.newsFrom`, `guide.autoOpenedAt` for the support card's quiet day); the pilot's `guide.json` is migrated once.
   Both wait while Welcome, the support card, a recording or a Sparkle window is up. Pictures are KeyCut's own row
   views with made-up data, inert (no clicks, one VoiceOver label each); ← → Return Esc are handled by the window.
7. **Deployment floor:** macOS 14 (`NSMenuItem.subtitle` is 14.4, so not used). APIs at the floor: `ContentUnavailableView`, `.onKeyPress`,
   `NSMenuItemBadge`, `List(selection:)` + `contextMenu(forSelectionType:primaryAction:)`,
   `NSSearchToolbarItem`. Nothing 15+ or 26+; panel keeps `.regularMaterial`. Availability checked in
   Apple's docs JSON on 2026-12-03: `onKeyPress` 14.0 · `NSMenuItemBadge` 14.0 · `ContentUnavailableView`
   and `.search(text:)` 14.0 · `sceneBridgingOptions` 14.0 · `contextMenu(forSelectionType:menu:
   primaryAction:)` 13.0 · `formStyle(.columns)` 13.0 · `sizingOptions` 13.0 · `scrollContentBackground`
   13.0 · `beginSearchInteraction()` 11.0 · `onMoveCommand` 10.15. SF Symbols used (`keyboard`,
   `tray.and.arrow.down`, `globe`, `square.grid.2x2`, `app.dashed`, `circle.lefthalf.filled`,
   `arrow.uturn.backward`, `checkmark.circle`, `exclamationmark.triangle.fill`, `exclamationmark.circle`,
   `ellipsis.circle`, `minus.circle`, `plus`).
8. **The one feeling:** quick and calm — the list you need first, everything else quiet.

   Implementation notes: the panel's search field is an AppKit `NSSearchField` (`control(_:textView:doCommandBy:)`
   for ↑/↓, ⌘↑/⌘↓, Return, Esc); the panel's pop-ups and row right-click menus are AppKit `NSMenu`s (SwiftUI menus
   close on the first click in a non-activating panel); rows are a `LazyVStack` with pinned headers and a manual
   highlight, not a `List`, so the field keeps focus. The Shortcuts window takes its minimum size from the view
   (`sizingOptions = .minSize`) and sets its title through the window (bridging set only the subtitle).

## Capture seam

`KeyWatcher.swift` is the only file that knows the tap (`KeyWatcher.tapLocation = .cgSessionEventTap`; the HID tap
is the fallback). It hands `KeyCombo` (virtual key code + ⌃⌥⇧⌘ mask) to the app. Identity never uses characters,
so Hebrew and English layouts give the same combo. Events without ⌘ or ⌃ are dropped as the first statement of
the callback, before anything is read, stored or printed.

## Conflicts

Same `KeyCombo` with overlapping scope:
- Global + Global, or the same app twice → **conflict** ("also used by …").
- Global vs one app → **may be shadowed** (softer).
- Two different apps → fine.

Display (D1): each `Conflict` carries its `source` (nil = another kept entry). A kept row whose only hard clash is
one external owner shows that owner (icon + name, neutral): the entry documents that app's own shortcut. ⚠ stays
for kept-vs-kept and for two different owners; ⓘ for may-be-shadowed (`ClashBadge`, app target, tested).

Sources: KeyCut's own list and hotkey; macOS symbolic hotkeys merged by id (the system's defaults table, or the
bundled copy, under the user's plist: factory keys are built in, changed ones are the user's); App Shortcuts;
Services; KeyboardShortcuts-library hotkeys of any installed app; Raycast; Rectangle; NtfyBar; MaccyPlus. Each is
toggled in Settings > Sources, optional and fail-soft; containers are never read (MaccyPlus's only on demand; sandboxed apps' own Preferences plist only with the opt-in
"Also read sandboxed apps' hotkeys", off by default, installed apps only, scanned with the hourly pass; an id with both files is read from the one written last).

## Built-in catalogue and silence

`BuiltinCatalog` (a Swift literal, one row per line) lists the shortcuts every Mac has; `KnownIndex` answers "is this
key silent here" for intake: a built-in key is never offered unless the user set up a shortcut on the same keys
(D-B) or turned it on (`known.json › offered`); the 76 keys of the 0.1.0 ignore list stay silent whoever owns them.
Catalogue rows never put a badge on a kept row; the Free finder names standard keys and marks app commands.
0.1.0's `ignored.json` migrates by content (no `known.json` + a legacy combo ignored everywhere).

## Scan This Mac

Files (no permission): everything in Sources plus a generic scanner over `~/Library/Preferences` that recognises
stored hotkeys by value shape (KeyboardShortcuts JSON, MASShortcut keyed archives read as plain property lists,
`{keyCode, modifierFlags}`, `{keyCode, modifiers}`, `words:keyCode` and `keyCode:mask` strings), Siri, Zoom keys and
small config parsers (skhd, Karabiner, VS Code/Cursor, Ghostty). Shape-guessed rows are "probable": soft clashes
only. Menus (opt-in, Accessibility; the same row in Settings > General and Sources): open regular apps, read again when an app's version changes, cached in
`menus.json`. Menu rows are tier M: built-in rows of their app (category `menu:<bundle id>`), silent in that app,
shown (never kept) when ticked, never a badge on a kept row. `ScanClashes`: two global owners, a global hotkey that
blocks a menu command (macOS factory keys excluded), two commands on one key in an app. On This Mac is the setup
page (Welcome step 3 opens it with a Done banner).

## Usage counts

Every row KeyCut counts shows its uses, quietly: a secondary `.callout` count in tabular digits (`.monospacedDigit()`,
TYP-5) in a fixed 40 pt column just before the keycap, so counts and keys line up; a tooltip with the exact count and
the last use ("Used 113 times · last today"); the count in the row's one accessibility label (A11Y-4). Kept rows use
their own counters, listed built-in and menu rows `usage.json`; rows never counted (hidden, found in another app's
settings) keep the column empty. The quick list shows nothing for 0 (Settings › General › Show usage counts, also in
⋯ › Sort Quick List); the Shortcuts window's columns show "—" and sort from their headers (Shortcut, Uses, Last Used,
like the Sort menu, LST-2), mixing built-in rows in when sorted by use. Library, On This Mac and Not Used Lately show
the count only. The name popup stays a name: a count there would be noise.
