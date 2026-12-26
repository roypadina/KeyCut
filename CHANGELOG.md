# Changelog

All notable changes to KeyCut are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed
- A new look for the quick list, the Shortcuts window, Find a Free Shortcut, the shortcut sheet and the name popup: colours, cards, buttons and clash marks now come from the shared [PadinaDesignSystem](https://github.com/roypadina/PadinaDesignSystem). Everything works as before.
- Settings has a sidebar of pages, and Settings, Welcome and About use the shared look. KeyCut now shows macOS's current switches, buttons and menus in all its windows. Same settings, same words.

### Added
- Correct a shortcut's app: right-click a row for **Belongs To**, **Not <app>** and **Ignore This Clash** (the editor has the last two too); Review and On This Mac have **Not <app>**. Each can be undone. `keycut shortcuts ignore-clash` and `keycut review not-owner` do the same.

### Fixed
- The Guide and What's New windows use the app's own colours again.
- A Global shortcut you saved with **No app** no longer shows another app's icon and name because that app uses the same keys. It now shows a warning mark: "NtfyBar also uses these keys". A guess appears only for a shortcut you were never asked about, and is written as one ("NtfyBar?").

## [0.1.3] - 2026-12-25

### Fixed
- Maintenance release: small internal fixes, nothing changes in how you use the app.

## [0.1.2] - 2026-12-15

### Changed
- What's New now ends with a "Fixes in this update" page that lists the bug fixes of each release, starting with the fixes from 0.1.1.

## [0.1.1] - 2026-12-14

### Fixed
- Any window opened from the quick list (Settings, Shortcuts, About, Guide, an update) now closes the list right away instead of leaving it open until you click elsewhere.

## [0.1.0] - 2026-12-11

### Added
- Menu bar app that notices the ⌘ and ⌃ shortcuts you press (listen-only, Input Monitoring) and offers each new one in the quick list's Review section, saying where it came from ("in Slack", "NtfyBar's shortcut"). **Remember…** opens an inline form (describe it, pick where it works, Return); **Dismiss** (ask again next time) and **Ignore Forever** are one click each. A dot on the menu bar icon means new shortcuts are waiting.
- An optional second hotkey (Settings → General, or Welcome) opens the Shortcuts window from any app, ready to search; no default, checked against the quick-list hotkey and everything else, and never offered in Review.
- Quick list from your own global hotkey (no default, recorded in the Welcome window) or a click on the icon: search, Review (one folded row; open it for the 3 newest, or Open in Window), then your shortcuts with the app you were in first, then Global, then apps A–Z under their icons with counts. Rows read like a menu (description, then one keycap); the panel's height follows the list. ↑/↓, ⌘↑/⌘↓ and Return work from the search field; the ⋯ menu is the status menu.
- Shortcuts window: a sidebar with All Shortcuts, Review, Global and every app (icon and count) next to that page's list with use count and last use; multi-select, Delete, bulk triage of Review, File / View / Shortcut menus. Opens from the status menu (Open Shortcuts Window, Review N Shortcuts…), the quick list (Open Window, ⌘O) and by opening KeyCut again from Applications or Raycast.
- New Shortcut…, Edit… and Remember… with every option in one form, shown as a sheet: record the keys, describe it, pick Global or an app ("Other App…" picks any installed app), with a live Free / Also used by line.
- "Show its name when I press it", per kept shortcut (in the form, or right-click › Show Name When Used): a small popup with the description and keys appears low on the screen with the pointer for about a second each time you press it. Click-through, never takes focus, shows over full-screen apps, announced to VoiceOver; a new press replaces it.
- Ignored page in the Shortcuts window (bottom of the sidebar, with your count): your own ignores; Delete or right-click › Stop Ignoring offers a combo again. Also in the status menu (Ignored Shortcuts…) and the quick list's ⋯ (Show Ignored…).
- Undo for Remember, New Shortcut, Edit, Delete, Ignore and removing an ignored combo (each one undo step): an Undo strip in the quick list, Edit → Undo in the windows.
- Shortcut identity is the physical key plus ⌃⌥⇧⌘, never the character, so every keyboard layout gives the same entry; all four modifiers show as Hyper.
- Filter by keys: a button next to both search fields opens a bar under the search with ⌃ ⌥ ⇧ ⌘ and Hyper chips, one typed key (read by its physical key, any keyboard layout) and a pop-up of special keys (Space, Return, arrows, F1–F20…). It lists everything on exactly those modifiers and that key (kept, built-in incl. hidden, On This Mac, Review) with a count, together with the text search; Clear or Esc empties it. Nothing is pressed as a combo, so no shortcut fires elsewhere. Typing "=" before keys in search still means exactly those keys.
- App filter (All Apps, Global or one app) and one search field for app, description or keys; key queries work in any spelling (`hyper+c`, `⌃⌥⇧⌘C`, `cmd+shift+k`, `⌘⇧K`) and match the key itself, not text.
- Find a Free Shortcut: pick modifiers (Hyper, ⌃⌥⌘, ⌥⌘, ⌃⌘, ⇧⌘ or Custom) and a scope; free keys are plain, taken ones carry their owner's icon, may-be-shadowed and standard keys are marked. "What's it for?" puts the word's free letters first; arrow keys move across the keyboard; Use <keys>… keeps a free one.
- Duplicate warnings against your own list, macOS system shortcuts, NtfyBar topic hotkeys and MaccyPlus hotkeys and rule shortcuts; each source can be turned off in Settings → Sources. A kept entry that documents one other app's own shortcut shows that app's name instead of a warning.
- A built-in catalogue of the shortcuts every Mac has (General, Edit, Windows & Tabs, macOS, Finder, Safari, Chrome, Edge, Terminal, Mail, Xcode), checked against Apple's, Google's and Microsoft's shortcut pages. KeyCut never asks about them in Review; a shortcut you set up on the same keys still arrives, except on the most common keys (⌘C, ⌘Space, ⌃A…). macOS shortcuts are read by id from the system's defaults table and your settings, so the ones you turned off or changed are treated as yours. Right-click › Offer When Pressed turns one back on; Settings → Ignored › Reset Built-in undoes all of those.
- Library: every built-in and app-menu shortcut by category, each with an eye (open = in your list, slashed = not), "n of total in your list" per category, groups closed at first (Collapse All / Expand All), search over all of them. Built-in shortcuts start out of your list. Show one (eye or Return), a category or everything; shown ones list with your own (an app's inside its group), never offered and never counted. Searching adds a Built-in section of hidden matches.
- Presets: Default, New to Mac (the basics, each with its PC key, and a search typed the Windows way finds them), Only Mine (search finds only your shortcuts) and your own copies; switch them from the menu bar icon's menu, edit them in Settings → Presets (categories, which apps to list, search, PC keys). Welcome has "I'm new to the Mac".
- Scan This Mac (status menu, File menu, Welcome step 3, Settings › Sources › Scan Again): lists every shortcut already set up on this Mac on the On This Mac page, by app, with clashes first and a checkbox per row to put it in your list (Add All per app, filters All / Global / Apps You Use / Not in My List, every tick undoable). Reads other apps' stored global hotkeys by value shape, Siri, Zoom keys, skhd hotkeys, Karabiner-Elements rules with ⌘ or ⌃, your VS Code / Cursor keybindings.json and Ghostty keybinds (`global:` ones as Global), and, if you allow Accessibility, the menu shortcuts of open apps (names and keys only; it never clicks or opens anything, and skips document and window names). Reading runs off the main thread.
- On This Mac: App Shortcuts, Services, macOS shortcuts you changed, and the hotkeys of Raycast, Rectangle and apps that use the KeyboardShortcuts library, grouped by app, clashes first: a box per shortcut puts it in your list, Add All a whole group. A press of one arrives in Review with its name filled in.
- Hover tooltips on every control in the windows, the quick list and Settings, saying what happens and the shortcut when there is one (never on the menu-bar icon). A test fails when an icon-only button has none.
- Row icons explain themselves on hover and to VoiceOver: who else uses the keys and for what ("May not work in Slack: Slack uses ⌃⌥⌘S for “Snooze”"), the owner of a shortcut, "shows its name", Built-in tags and the use columns. The Shortcuts window list has column headers (Shortcut · Uses · Last Used · Keys, with an ⓘ legend for the row icons): click Shortcut, Uses or Last Used to sort by it, again to reverse (▲ / ▼); the window remembers it.
- Hide an app in one click: in the Shortcuts window's sidebar an eye on the app's row (while hovered or selected), or right-click › Hide <App>, hides its built-in and menu shortcuts; your own shortcuts for it stay, a shared category such as Browser keeps the other browsers, and Edit › Undo brings them back. Show them again from the Library.
- KeyCut Guide: six short pages on how to work with KeyCut (the menu-bar icon and quick list, Review, your list, finding shortcuts, Scan This Mac, making it yours), each with a picture built from KeyCut's own rows. Back / Next / Done, page dots, ← → and Esc. Opens by itself once for anyone who hasn't seen it (after Welcome on a new install, at the next launch on an older one), in front of other apps, with Skip on every page; it counts as seen only when you close it. Then from the ? button in the quick list and the Shortcuts window, Help › KeyCut Guide, the menu-bar menu or Settings › General. After an update, a short What's New in KeyCut shows the new-feature pages of every version since yours, once, oldest first (none in 0.1.0); it waits behind a "New" badge in the menu when your Mac started KeyCut at login. Help and the menu-bar menu open it again.
- Settings › Sources › Also read sandboxed apps' hotkeys (off by default): the hotkey scanner also reads each installed sandboxed app's own preference file (macOS asks once to let KeyCut read other apps' data); nothing else in a container, never Group Containers. The scanner also recognises hotkeys stored as `…KeyCode` + `…Modifiers` numbers.
- Not Used Lately: kept shortcuts you haven't pressed in a while (measured from your latest use, so a month away doesn't age everything) on their own page, and one a day at the end of the quick list (Settings → General). The window sorts by name, recently added or most used.
- Sort Quick List (the quick list's ⋯ menu or Settings › General): Most Used (the default), Recently Used, Manual (drag rows into your own order) or Manual by App (one group per app, the app you were in marked; drag groups and rows; ⌘↑/⌘↓ jump between apps). Right-click › Move Up / Move Down, also as VoiceOver actions. Uses are counted for every row the list shows, your own and the built-in and menu rows you show (`usage.json`, `order.json`).
- Usage counts everywhere: a quiet "113×" before the keys in the quick list (every sort) and the Shortcuts window, built-in and menu rows included, with "Used 113 times · last 2 hours ago" on hover and for VoiceOver. Show usage counts (on by default) in Settings › General and the quick list's ⋯ menu turns them off. The window's Sort menu has Recently Used too.
- Belongs to: a Global shortcut another app provides (Wispr Flow's ⌥M) can name that app in the editor; it then lists under the app's icon, the app filter offers the app, and its name popup reads "Wispr Flow: Start Notetaker". Search matches app names too.
- Kept ⌥ and ⌥⇧ shortcuts and modifier-only gestures (a held combo such as "⇧⌘ (hold)", which fires when you let go after at least 0.4 s with no key; or "⌘ + ⇧⇧", ⇧ tapped twice within 0.4 s while ⌘ is down) are counted and show their name when pressed. ⌥ presses are only compared with your kept ⌥ shortcuts, never stored and never offered in Review; gestures are told apart from typing by the modifier keys alone, and any key press or mouse click cancels them.
- `keycut` command-line tool for scripts and AI agents (`KeyCut.app/Contents/Helpers/keycut`): add, rename, edit and remove shortcuts, work through Review, show or hide built-in rows, switch presets, list and ignore clashes, set the quick-list order, run Scan This Mac and change every setting. It talks to the running app over a socket in KeyCut's data folder that only your user can open, the app applies each change (⌘Z undoes it), text or `--json` output, exit codes for scripts. `docs/agents.md` lists every command. Homebrew links it as `keycut`.
- `KeyCut --probe [seconds]` prints the combos the keyboard tap sees, to check what reaches it.
- In-app updates with Sparkle (asks before checking).
- Ko-fi support card: a small receipt that may show a few seconds after you close the quick list, only after 7 days and at least 30 quick-list opens, never while KeyCut can't see keys and not within a day of the Guide or What's New opening by itself, at most 3 times a year. "Ask me in 2 weeks" snoozes it; "Nope, don't ask again" lasts until the next major version. Opening the quick list or a KeyCut window while it is open, or leaving it unanswered for 5 minutes, counts as a snooze. Its answers are mirrored in the right-click menu; hold ⌥ in that menu for "Show Support Prompt Now" (a preview that is never recorded).
