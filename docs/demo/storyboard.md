# KeyCut demo — storyboard (13.5 s, loops)

Real code: the quick list (`QuickPanel` with its `PanelState`: Review folded or open, the inline Remember editor, the search),
Find a Free Shortcut (`FreeShortcutView` in `ToolWindows.make`) and the name popup (`NameHUD.make`), compiled unchanged from
`Sources/KeyCutApp` + `Sources/KeyCutCore` as static modules (`render.sh`; the UI module with `-enable-testing`, the scene
`@testable import`s it). Views are captured from their own windows offscreen (`cacheDisplay`), like the app's
`ScreenshotRenderTests`. The data is the tests' `Fixture` (`Tests/KeyCutScreenshotTests/Fixtures.swift`, compiled next to the
scene): `AppController(store: nil, startsServices: false)` (no event tap, no hot key, no file read or written), five made-up
kept shortcuts on Apple apps and Global, and fake other-app sources (an NtfyBar topic on Hyper+C, a MaccyPlus rule on Hyper+N).
Hyper+K is the fixture's quick-list hotkey.

State machine (checked in source): a ⌘/⌃ combo that is neither kept nor ignored is queued (`Registry.observe` → `.queued`) and
`StatusController.updateIcon` swaps in `badgedIcon` (the dot). Left click = `togglePanel`: `prepare` sizes the panel from what
it shows (Review folded into one row, `reviewExpanded` false). A click on Review opens it (the newest waiting press, selected:
Remember… / Dismiss / Ignore Forever). Remember… opens the inline editor under its row with the default scope
(`Registry.defaultScope`: the app it was pressed in, as nothing else owns ⌥⌘L globally). Remember (`AppController.remember`)
moves the row into the list under Safari, and the dot goes (nothing left to review). The search field parses "hyper+c" into a
key identity (`ShortcutQuery`): one row, NtfyBar named as the other owner. Find a Free Shortcut for Hyper, Global, Hyper+C
selected: taken by the kept entry and NtfyBar; K is the quick-list hotkey, N the MaccyPlus rule. A kept shortcut with
"Show its name when I press it" shows `NameHUDView` low on the screen for about a second.

| # | Scene | Start | Dur | What happens | Caption |
|---|-------|-------|-----|--------------|---------|
| 1 | dot | 0.0 | 1.6 | Safari in front, menu bar only. At 0.6 s KeyCut's icon gets its dot. | A dot means KeyCut saw a new shortcut |
| 2 | quick list | 1.6 | 2.4 | Cursor to the icon, click at 0.7 s: the quick list opens (Review · 1 waiting, folded; five shortcuts, most used first). Cursor to Review. | Your shortcuts, most used first |
| 3 | remember | 4.0 | 2.2 | Click Review at 0.2 s: it opens (⌥⌘L "in Safari · 2×", Remember… / Dismiss / Ignore Forever). Click Remember… at 1.1 s: the inline editor ("Show the downloads", Works in Safari, Free in Safari). The cursor ends on Remember. | Remember it in a few words, or ignore it |
| 3b | kept | 6.2 | 1.2 | Click Remember at 0.12 s (as the old caption finishes fading out, so it never shows over the saved list): the row joins the list under Safari, the dot goes. | Now it's in your list |
| 4 | search | 7.4 | 2.2 | The search reads "hyper+c": one row, "Copy the login code from my phone", NtfyBar, Hyper C. | Search by name, app or the keys |
| 5 | finder | 9.6 | 2.1 | Find a Free Shortcut: Hyper, Global; 56 free · 3 taken (C, K, N with their owner's icon); Hyper C selected, its two owners listed. | Find a free shortcut before you pick one |
| 6 | name popup | 11.7 | 1.8 | The name popup for Hyper+C fades in low on the screen (0.3 s) and out (1.45 s). | Its name pops up when you press it |

Transitions: 0.2 s crossfade between scenes; captions fade old 0–0.12 s / new 0.12–0.35 s; the last 0.2 s dissolves into scene
1's first frame. Cursor: system arrow, eased glides, click = dip + ripple; visible only while it points at something.
Render: `./render.sh` (swiftc for the two static modules + kit + fixtures + scene, 30 fps frames, encode). Poster frame 165
(the Remember editor open).
Least real: the quick list is drawn at 0.82 and the finder window at 0.80 so they clear the caption pill; the search text and
the note are shown typed; no hover or pressed states inside SwiftUI views; scene 5 cuts to the finder window (in the app it
opens from the footer's Find a Free Shortcut…).
