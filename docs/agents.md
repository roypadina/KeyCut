# keycut — KeyCut for agents

`keycut` manages everything in KeyCut from a terminal or an agent (a Claude Code session, a script): shortcuts,
Review, the Library, presets, ignored shortcuts, clashes, Scan This Mac and every setting.

- It ships inside the app: `KeyCut.app/Contents/Helpers/keycut`. Link it onto your PATH:
  `ln -s /Applications/KeyCut.app/Contents/Helpers/keycut ~/.local/bin/keycut`.
- KeyCut must be running. `keycut` talks to the app over a local socket
  (`~/Library/Application Support/KeyCut/agent.sock`, readable by your user only, never the network); the app
  applies every change, so its windows update, ⌘Z in KeyCut undoes it, and nothing edits the JSON files behind its
  back. Not running → exit code 3 and `KeyCut is not running; open KeyCut first`. `keycut` never starts the app.
- `keycut help` (or `keycut <command> --help`) prints everything below.

## Output and exit codes

Text by default; add `--json` to any command for JSON (errors too: `{"code": 4, "error": "…"}`).

| Code | Meaning |
|---|---|
| 0 | ok |
| 1 | failed (for example: those keys are already in your list there) |
| 2 | usage error (unknown command or option, bad keys, missing `--name`) |
| 3 | KeyCut is not running |
| 4 | not found, or ambiguous (two shortcuts on those keys: give the id or `--in`) |

## Keys

Modifiers first, joined by `+`: `cmd` (⌘), `ctrl` (⌃), `opt` (⌥, `alt`), `shift` (⇧), `hyper` (all four).
Keys: `a`–`z`, `0`–`9`, `f1`–`f20`, `space`, `return`, `tab`, `esc`, `delete`, `forwarddelete`, `left`, `right`,
`up`, `down`, `home`, `end`, `pageup`, `pagedown`, the punctuation keys `- = [ ] ; ' , . / \` and the backtick key.
Symbols work too.

| Typed | Means |
|---|---|
| `opt+m` or `⌥M` | ⌥M |
| `cmd+shift+s` or `⇧⌘S` | ⇧⌘S |
| `ctrl+opt+cmd+s` | ⌃⌥⌘S |
| `hyper+r` | ⌃⌥⇧⌘R |
| `cmd+shift` | ⇧⌘ held, no key (modifier-only, e.g. push to talk) |
| `cmd+shift+shift` | ⌘ held, ⇧ tapped twice (modifier-only) |

Lists print each shortcut's keys in this form (`"keys": "opt+m"`) next to the symbols (`"display": "⌥M"`).
`add` and `edit` refuse keys KeyCut never sees pressed (a key alone, ⇧ + a key): exit 2.

## Addressing

- `<shortcut>`: an id from `keycut shortcuts list` (the first 8 characters are enough), or its keys when they are
  unique. `--in <app>|global` narrows keys to one place.
- `<waiting>`: an id from `keycut review list`, or its keys.
- `<app>`: a bundle id (`com.apple.Safari`) or an app name (`Safari`).
- `<preset>`: a preset's name or id.
- `<row>`: a quick-list row: an id from `keycut order list` or `keycut library list --category <id>` (your shortcuts:
  the first 8 characters are enough), or its keys when they are unique.
- `<group>`: an app group of the quick list: `global`, a category id (`general`, `edit`, `windows`, `macos`) or an app.
- `<clash id>`: an id from `keycut clashes list`.

## Shortcuts

`keycut shortcuts list [--app <app>] [--global] [--search <text>]` — your shortcuts: id, keys, name, where, owner,
uses. `--app` matches the app a shortcut works in or its owner; `--global` lists every Global shortcut, owned or not;
`--search` matches the name, the app or the owner ("hex" finds every Hex shortcut).

```sh
keycut shortcuts list --app "Wispr Flow"
keycut shortcuts list --search notetaker --json
```

`keycut shortcuts add --keys <keys> --name <text> (--app <app> | --global [--owner <app>]) [--show-name on|off]` — add
one. `--owner` names the app a Global shortcut belongs to (it then lists under that app, and its name popup reads
"Wispr Flow: Start Notetaker"). `--owner none` says it belongs to no app; leave `--owner` out and, when exactly one
other app uses the same keys, the list may show that app as a guess ("NtfyBar?"). `--show-name on` pops its name up
each time it is pressed.

```sh
keycut shortcuts add --keys opt+m --name "Start Notetaker" --global --owner "Wispr Flow" --show-name on
keycut shortcuts add --keys cmd+shift --name "Push to Talk" --global --owner "Wispr Flow" --show-name on
```

`keycut shortcuts rename <shortcut> --name <text> [--in <app>|global]` — change its name.

```sh
keycut shortcuts rename opt+m --name "Start Notetaker"
```

`keycut shortcuts edit <shortcut> [--keys <keys>] [--name <text>] [--app <app> | --global] [--owner <app>|none] [--show-name on|off] [--in <app>|global]`
— change its keys, name, where it works, owner (Global only; `none` removes it) or show-name; what you leave out stays.

```sh
keycut shortcuts edit 3F2A9C1B --keys ctrl+opt+m --show-name off
keycut shortcuts edit opt+m --owner "Wispr Flow" --name "Start Notetaker"
```

`keycut shortcuts ignore-clash <shortcut> [--in <app>|global]` — another app or macOS uses the same keys and you don't
want the mark: hides it (`keycut clashes unignore <id>` lists it again).

```sh
keycut shortcuts ignore-clash hyper+c
```

`keycut shortcuts remove <shortcut> [--in <app>|global]` — remove it from your list.

```sh
keycut shortcuts remove cmd+shift+s --in Safari
```

## Review

`keycut review list` — shortcuts KeyCut saw that wait for a decision.

`keycut review remember <waiting> --name <text> [--app <app> | --global [--owner <app>|none]] [--show-name on|off]` —
keep it.

```sh
keycut review remember hyper+u --name "Open Ghostex" --global
```

`keycut review not-owner <waiting> [--in <app>]` — the app it is put under doesn't own it: it keeps waiting with no app.

```sh
keycut review not-owner hyper+c
```

`keycut review dismiss <waiting> [--in <app>]` — ask again the next time it is pressed.

```sh
keycut review dismiss hyper+u
```

`keycut review ignore-forever <waiting> [--in <app>]` — never ask again (it moves to the ignored list).

```sh
keycut review ignore-forever ctrl+cmd+n
```

## Library (built-in shortcuts)

`keycut library list [--category <id>] [--app <app>]` — without options, the categories with how many rows show;
with one, its rows (id, keys, title, shown).

```sh
keycut library list
keycut library list --category general
```

`keycut library show (--row <id> | --category <id> | --app <app>)` and
`keycut library hide (--row <id> | --category <id> | --app <app>)` — put built-in rows in your list or take them out
(this changes the preset in use).

```sh
keycut library show --category general
keycut library hide --app com.apple.Safari
keycut library hide --row 8-8-any
```

`keycut library offer <row> on|off` — Offer When Pressed: a built-in shortcut (row id or keys) waits in Review when
you press it (`on`), or stays silent as KeyCut knows it (`off`). `library list` marks offered rows.

```sh
keycut library offer cmd+shift+t on
```

`keycut library reset-offered` — Reset Built-in: stop offering every built-in shortcut you turned on.

```sh
keycut library reset-offered
```

## Presets

`keycut presets list` — `*` marks the one in use.

`keycut presets switch <preset>` · `keycut presets create <name> [--from <preset>]` ·
`keycut presets rename <preset> <name>` · `keycut presets delete <preset>` · `keycut presets reset <preset>`
(built-in presets reset; your own rename and delete).

```sh
keycut presets switch "Only Mine"
keycut presets create Work --from Default
keycut presets rename Work "Work Mac"
keycut presets delete "Work Mac"
keycut presets reset Default
```

## Ignored, clashes, scan

`keycut ignored list` · `keycut ignored remove <id>` — stop ignoring one; it is offered again when pressed.

```sh
keycut ignored remove 45-8-com.apple.Safari
```

`keycut clashes list [--ignored]` — two global owners on one key, a hotkey over an app's menu command, two commands
on one key; `--ignored` lists the ids you ignored.

`keycut clashes ignore <clash id>` · `keycut clashes unignore <clash id>` — take a clash off the list, or list it again.

```sh
keycut clashes ignore global-15-15
keycut clashes list --ignored
keycut clashes unignore global-15-15
```

`keycut scan run` — Scan This Mac: reads every source again (and open apps' menus when allowed), waits, then
reports what it found and the clashes.

```sh
keycut scan run --json
```

## Quick-list order

The manual order used by `sort` `manual` (rows) and `manual-by-app` (app groups, then rows inside each).

`keycut order list` — every row as Manual lists it, and the app groups as Manual by App lists them, with their ids.

`keycut order move <row> (--before <row> | --after <row>)` — put a row right before or after another.

`keycut order move-app <group> (--before <group> | --after <group>)` — put an app's group right before or after another.

`keycut order reset` — forget the manual order; rows and groups go back to their A–Z places.

```sh
keycut order list
keycut order move opt+m --before cmd+shift
keycut order move-app Safari --before global
keycut order reset
```

## Settings

`keycut settings list` · `keycut settings get <key>` · `keycut settings set <key> <value>`

| Key | Values | What |
|---|---|---|
| `quick-list-hotkey` | `<keys>` or `none` | Opens the quick list from any app (needs ⌘ or ⌃ and a key) |
| `window-hotkey` | `<keys>` or `none` | Opens the Shortcuts window from any app |
| `sort` | `most-used`, `recently-used`, `manual`, `manual-by-app` | How the quick list is ordered |
| `usage-counts` | `on`/`off` | Each shortcut's use count in the quick list |
| `show-stale` | `on`/`off` | One shortcut you haven't used lately in the quick list |
| `watching` | `on`/`off` | Watch for new shortcuts |
| `read-menus` | `on`/`off` | Read open apps' menus (Accessibility is still allowed in the app) |
| `read-sandboxed-apps` | `on`/`off` | Also read sandboxed apps' hotkeys (macOS asks once) |
| `launch-at-login` | `on`/`off` | Open KeyCut at login |
| `updates.automatic` | `on`/`off` | Check for updates automatically |
| `guide.tour-due` | `on`/`off` | Show the KeyCut Guide at the next launch |
| `preset.search-hidden` | `on`/`off` | Search finds hidden built-in shortcuts (preset in use) |
| `preset.pc-keys` | `on`/`off` | Show PC keys (preset in use) |
| `preset.apps` | `all` or `<bundle id>,<bundle id>…` | Which apps the lists hold (preset in use) |
| `source.<name>` | `on`/`off` | Read shortcuts from a source: `system`, `appShortcuts`, `services`, `siri`, `hotkeyApps`, `raycast`, `rectangle`, `ntfyBar`, `maccyPlus`, `karabiner`, `skhd`, `vsCode`, `ghostty` |

```sh
keycut settings set sort manual-by-app
keycut settings set quick-list-hotkey hyper+k
keycut settings set source.raycast off
keycut settings get launch-at-login
```
