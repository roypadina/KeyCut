<div align="center">

<img src="docs/AppIcon-1024.png" alt="KeyCut app icon" width="160">

# KeyCut

### Your shortcuts. Only the ones worth keeping.

A small native **macOS** menu bar app that notices the keyboard shortcuts you press, asks once whether to keep
each new one, and gives you a searchable list of **only the shortcuts you chose** — not every shortcut of every app.

[![macOS](https://img.shields.io/badge/macOS-14%2B-000000?logo=apple&logoColor=white)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Universal](https://img.shields.io/badge/Apple%20Silicon%20%2B%20Intel-universal-555555?logo=apple&logoColor=white)](#requirements)
[![Release](https://img.shields.io/github/v/release/roypadina/KeyCut?logo=github&label=release)](https://github.com/roypadina/KeyCut/releases/latest)
[![Homebrew](https://img.shields.io/badge/brew-roypadina%2Ftap-FBB040?logo=homebrew&logoColor=white)](https://github.com/roypadina/homebrew-tap)
[![CI](https://github.com/roypadina/KeyCut/actions/workflows/ci.yml/badge.svg)](https://github.com/roypadina/KeyCut/actions/workflows/ci.yml)
[![Website](https://img.shields.io/badge/website-apps.roypadina-2F62E6)](https://apps.roypadina.synology.me/apps/keycut/)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg?logo=opensourceinitiative&logoColor=white)](LICENSE)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-support-F16061?logo=ko-fi&logoColor=white)](https://ko-fi.com/roypadina)
[![PRs welcome](https://img.shields.io/badge/PRs-welcome-brightgreen.svg)](CONTRIBUTING.md)
[![Stars](https://img.shields.io/github/stars/roypadina/KeyCut?style=social)](https://github.com/roypadina/KeyCut/stargazers)

<br>

<img src="docs/demo.gif" alt="KeyCut in action: a dot on the menu bar icon, the quick list with a new ⌥⌘L from Safari in Review, Remember… keeps it, a search for hyper+c, and Find a Free Shortcut showing which Hyper keys are taken" width="720">

<br>

```bash
brew install --cask roypadina/tap/keycut
```

<img src="docs/screenshots/panel-60.png" alt="KeyCut quick list: Review folded into one row with 1 waiting, then your shortcuts in one list, most used first, each row with its app's icon and name, a description and one keycap; a warning mark on Hyper+C, which another app also uses" width="420">

<img src="docs/screenshots/window-all-60.png" alt="The Shortcuts window: a sidebar with All Shortcuts, Review and Global, then every app with its icon and count; the list shows Global and Calendar shortcuts with use counts, last use and keycaps" width="700">

<img src="docs/screenshots/finder.png" alt="Find a Free Shortcut for Hyper, Global: plain keys are free; C, K and N are tinted and carry their owner's icon; Hyper+C is selected and owned by a KeyCut entry and an NtfyBar topic" width="600">

</div>

---

## Why

Cheat-sheet apps list every menu shortcut of the app in front. That is hundreds of entries, and the few you
actually set up yourself (a global hotkey here, a clipboard action there, an app's hidden combo) get lost.
KeyCut works the other way round: it learns from what you press and keeps only what you say is worth keeping.

## Features

- **Watches, never types.** A listen-only keyboard tap sees shortcuts as you press them. A combo KeyCut doesn't know
  yet puts a dot on the menu bar icon.
- **Remember or Ignore.** Each new shortcut waits in the quick list's **Review** section, saying where it came from
  ("in Slack", "NtfyBar's shortcut"). **Remember…** opens a small inline form: describe it, pick where it works,
  press Return. **Dismiss** skips it until you press it again; **Ignore Forever** never asks again. Every action can be undone. The Shortcuts window has an
  **Ignored** page (status menu › Ignored Shortcuts…): select and press Delete to be offered a combo again, ⌘Z to undo.
- **Knows what every Mac has.** KeyCut already knows the shortcuts every Mac has (copy, paste, tabs, screenshots,
  Mission Control, Finder, Safari…) and never asks about them. They stay out of your list; search finds them when you
  need one. Want them in view? Show one, a whole category (Finder, Browser, macOS…) or everything from the **Library**
  (every shortcut KeyCut knows, each with an eye: open means it's in your list). **Presets** switch the setup: Default, New to Mac (the basics, each with its PC key), Only Mine, or your own.
- **Scan This Mac.** One scan lists what is already set up: App Shortcuts and Services you gave a shortcut, macOS
  shortcuts you changed, Siri, the global hotkeys other apps store in their preference files (Raycast, Rectangle and
  many more), skhd, Karabiner, VS Code and Ghostty bindings, and, if you allow Accessibility, the menu shortcuts of the
  apps you have open. **On This Mac** shows them by app with clashes first (two apps on one global key, a hotkey that
  blocks an app's menu command); tick what you want in your list. When you press one, it arrives in Review with its name
  filled in, and an app's own menu commands stop being asked about.
- **Not used lately.** Shortcuts you kept but haven't pressed in a while get their own page, and the quick list shows
  one a day as a gentle reminder (Settings › General). No notifications.
- **Belongs to.** A Global shortcut another app provides (Wispr Flow's ⌥M) can name that app under **Belongs to** in
  the editor: it then lists under the app's icon and name, the app filter offers the app, and its name popup reads
  "Wispr Flow: Start Notetaker". Search matches app names too: "hex" lists every Hex shortcut. What you choose wins,
  **No app** included. Right-click a row for **Belongs To**, **Not <app>** (on a guess) and **Ignore This Clash**.
- **Quick list.** Your own global hotkey (no default; you record it in the Welcome window) or a click on the icon
  opens a search field, the new shortcuts, then your shortcuts in one list, **most used first**, each with its app's
  icon and name and, quietly beside its keys, how often you used it (Settings › General › Show usage counts). Rows read like a menu: what it does, then the keys. ↑/↓ move, Return edits or remembers.
- **Sort it your way.** ⋯ › Sort Quick List (or Settings › General): **Most Used**, **Recently Used**, **Manual**
  (drag rows into your own order) or **Manual by App** (one group per app, the app you were in marked; drag the groups
  and the rows in each; ⌘↑/⌘↓ jump between apps). Right-click › Move Up / Move Down (also VoiceOver actions) reorders
  without dragging.
  Uses are counted for every row the list shows: your shortcuts and the built-in and menu rows you show.
- **⌥ keys and gestures.** Keep a ⌥ shortcut (Wispr Flow's ⌥M) or a modifier-only gesture, such as ⇧⌘ held for push
  to talk or ⌘ with ⇧ tapped twice, with the `keycut` CLI: it is counted and shows its name like any other.
- **Shortcuts window.** A sidebar of All Shortcuts, Review, Global and every app with its icon and count; the list
  shows how often you used each one and when, in Uses and Last Used columns: click a header to sort by it, again to
  reverse. Select several and press Delete, or triage Review in bulk; ⌘Z undoes.
  Opening KeyCut again from Applications or Raycast opens it.
- **Show its name when pressed.** Tick "Show its name when I press it" on any kept shortcut (or right-click it ›
  Show Name When Used) and a small popup with its description appears low on the screen for a moment each time you
  press it. It never takes a click or the keyboard, and VoiceOver reads it.
- **Filter by keys.** The ⌘ button next to either search field opens a key filter: click the ⌃ ⌥ ⇧ ⌘ chips (or Hyper)
  and, if you like, type one key or pick a special one (Space, arrows, F1–F20…). You get everything on exactly those
  modifiers and that key: your entries (with any clash), built-in commands (hidden ones too, labelled), what you set
  up, and presses waiting in Review, with a count. Nothing is pressed as a shortcut, so nothing fires in other apps.
  It works together with the text search; typing `=⇧⌘K` in search still means exactly those keys.
- **Filter and search.** Show All Apps, Global or one app's shortcuts. One search field finds an app, a description
  or the keys themselves, in any spelling: `hyper+c`, `Hyper C`, `⌃⌥⇧⌘C`, `cmd+shift+k`, `⌘⇧K`, `ctrl opt k`.
- **Find a free shortcut.** Pick modifiers (Hyper, ⌃⌥⌘, ⌥⌘, ⌃⌘, ⇧⌘ or Custom) and where it should work. Free keys
  are plain; taken ones carry their owner's icon, and may-be-shadowed and standard keys are marked too. Type what
  it's for ("clipboard") and its free letters come first. **Use Hyper+L…** keeps one before you assign it in the
  target app. **New Shortcut…** records one by hand; **Edit…** changes keys, note or scope and keeps the use count.
- **Duplicate warnings.** ⚠ when a kept shortcut clashes with another kept one, or with another owner among
  macOS system shortcuts, [NtfyBar](https://github.com/roypadina/NtfyBar) topic hotkeys and
  [MaccyPlus](https://github.com/roypadina/maccyplus) hotkeys and rule shortcuts. A shortcut that belongs
  to the app on the same keys has no warning. Only one you were never asked about (a one-click Keep or Remember, or `keycut` without
  `--owner`) shows a lone other app as a guess ("NtfyBar?"). Two global shortcuts on the same keys clash; a global one only *may shadow* an
  app's own (softer mark). Each source can be turned off in **Settings → Sources**.
- **Layout-proof.** A shortcut is the physical key plus ⌃⌥⇧⌘, never the typed character, so Hebrew, English
  or any other layout gives the same entry. All four modifiers show as **Hyper** (Caps Lock as Hyper).

## Requirements

macOS 14 or later, Apple Silicon or Intel.

## Install

### Homebrew

```bash
brew install --cask roypadina/tap/keycut
```

**Not notarized.** KeyCut is self-signed (no paid Apple Developer ID), so macOS may block the first launch. Open
**System Settings → Privacy & Security**, scroll down and click **Open Anyway**, or clear quarantine once:

```bash
xattr -dr com.apple.quarantine /Applications/KeyCut.app
```

### Build from source

Requires Xcode 26.5 (Swift 6.3.2) or later, or the matching command line tools.

```bash
git clone https://github.com/roypadina/KeyCut.git
cd KeyCut
swift test
Scripts/package_app.sh            # writes dist/KeyCut.app
```

`RELEASE=1 Scripts/package_app.sh` also writes `dist/KeyCut.zip`. Screenshots:
`RENDER_SCREENSHOTS=$PWD/docs/screenshots swift test --filter ScreenshotRenderTests`. See
[CONTRIBUTING.md](CONTRIBUTING.md).

## Usage

The same six steps as the KeyCut Guide, which opens once by itself (after Welcome on a new install) and any time from
the **?** button in the quick list and the Shortcuts window, **Help › KeyCut Guide** or the menu-bar menu. What's New shows changes since the version you last saw. At login, a **New** badge waits in the menu. Open the same changes again from **Help › What's New in KeyCut**.

1. **KeyCut lives in the menu bar.** A dot on its icon means shortcuts wait in Review. Click the icon, or press
   your quick-list keys, to see your list from any app, most used first. ⋯ › Sort Quick List picks Recently Used, or
   your own order by drag.
2. **Shortcuts wait in Review.** Press a ⌘ or ⌃ shortcut KeyCut doesn't know and it waits in Review, folded into one
   row. Remember… keeps it with a few words, Dismiss asks again next time, Ignore Forever never asks, and Undo takes any of them back.
3. **Your list, by app.** The Shortcuts window lists what you keep by app, with Global, Not Used Lately, Library and
   Ignored in the sidebar. Open it from the quick list or with your window keys.
4. **Find any shortcut.** Search by name, app or keys, like `hyper+c`. The ⌘ button opens the key filter: pick
   modifiers and a key to see everything on them. Find a Free Shortcut shows keys nothing uses yet.
5. **See what's already on this Mac.** Scan This Mac lists the shortcuts your apps and macOS already use, and where
   two of them clash. Allow Accessibility if you want app menus too; KeyCut reads only names and keys.
6. **Make it yours.** Presets switch what shows: New to Mac adds the basics with their PC keys, Only Mine shows just
   your own. The eye shows or hides a built-in shortcut, and "Show its name when I press it" pops up a reminder.

## Permissions

### Input Monitoring

KeyCut needs **Input Monitoring** (System Settings → Privacy & Security → Input Monitoring) to notice the shortcuts
you press. The Welcome window asks for it; **Settings → General** shows whether it is allowed and links to the
right pane. Without it the quick list and duplicate warnings still work; KeyCut just can't learn new shortcuts.

Password fields turn on **Secure Input**, which hides key presses from every app, so shortcuts pressed there are
not seen.

### Accessibility (optional)

Only for reading the menu shortcuts of the apps you have open (Scan This Mac, the Library's app rows). KeyCut reads
each command's name, keys and menu; it never clicks, opens menus or types. Without it, everything else works.

## Limitations

- **Secure Input hides keys.** Password fields (and apps that turn on Secure Input) hide key presses from every app,
  so a shortcut pressed there is never seen or counted.
- **Some hotkeys never reach KeyCut.** A global hotkey another app grabs can be swallowed before the keyboard tap sees
  it. `KeyCut --probe 20` prints what the tap does see:

  ```bash
  /Applications/KeyCut.app/Contents/MacOS/KeyCut --probe 20
  ```

  It prints each ⌘/⌃ combo for 20 seconds with the frontmost app's bundle id, nothing else. Started from a terminal,
  macOS may check Input Monitoring for the terminal app rather than for KeyCut.
- **Only ⌘ and ⌃ combos are offered.** ⌥ and ⌥⇧ keys type characters, so they are never offered in Review, and the
  recorder in **New Shortcut…** asks for ⌘ or ⌃. Keep a ⌥ shortcut or a modifier-only gesture (⇧⌘ held, ⌘ + ⇧⇧) with
  the [`keycut` CLI](#for-agents-cli) (`keycut shortcuts add --keys opt+m …`); KeyCut counts it from then on.
- **US key names.** Key equivalents read from other apps are characters; KeyCut maps them with the US keyboard layout.
  Globe (fn) shortcuts aren't listed.
- **Other apps' hotkeys are read, not asked.** macOS has no list of every app's global hotkeys: KeyCut reads the
  settings files it knows and, with Accessibility, the menus of open apps. A sandboxed app's hotkeys are read only if
  you turn on **Also read sandboxed apps' hotkeys**.
- **Not notarized.** See [Install](#install).

## Privacy

- **Only ⌘ and ⌃ combos are seen.** Every key press without ⌘ or ⌃ is dropped as the very first step, before KeyCut
  reads which key it was. Nothing you type is stored, logged or shown. Two exceptions, both only for shortcuts you
  kept: a ⌥ or ⌥⇧ key press is compared with your kept ⌥ shortcuts and counted only if it is one of them (never offered
  in Review), and modifier-only shortcuts (⇧⌘ held, ⌘ + ⇧⇧) are told apart from typing by watching the modifier keys
  and whether a key or mouse button went down, never which.
- **App menus (optional).** KeyCut reads shortcut settings from files on this Mac and, if you allow Accessibility, the
  menu bar of apps you have open: each command's name, keys and menu, nothing else. It never clicks, opens menus, types
  or changes anything in other apps. It skips document and window names. What it finds stays in
  `~/Library/Application Support/KeyCut/menus.json` (with each app's version, to know when to read it again) and never
  leaves your Mac. It reads other apps' sandbox containers only for MaccyPlus's settings (when you open Settings ›
  Sources) and, if you turn on **Also read sandboxed apps' hotkeys** there, each installed sandboxed app's own
  preference file (macOS asks once; nothing else in a container, never Group Containers).
- **Update checks** download the public release feed from GitHub. In **Settings → General → Updates**, choose when a pop-up tells you about a new version: **When it is out**, **Once a week** or **Never**. A new version always shows in Settings and the menu. Turn off **Check for new versions every day** to stop the checks. **Check for Updates…** checks now.
  Drag the update pop-up to move it, or choose **Later** for tomorrow or a week from now.
- Your shortcuts live in `~/Library/Application Support/KeyCut/` (`kept.json`, `ignored.json`, `pending.json`,
  `state.json`, `known.json`, `presets.json`, `usage.json`, `order.json`); settings in the defaults domain
  `com.padina.keycut`. `usage.json` holds only a row id, a count and the last use for each built-in or menu row the
  quick list shows that you pressed; `order.json` your manual order. A file that can't be
  read is kept as `<name>.bad-<date>.json`, never overwritten.
- To name shortcuts and warn about duplicates KeyCut reads, and never writes: the system's keyboard-shortcut defaults
  table, `~/Library/Preferences/com.apple.symbolichotkeys.plist`, the App Shortcuts in `.GlobalPreferences.plist` and
  the apps' own preference files System Settings lists, `pbs.plist` (Services), the plain preference files under
  `~/Library/Preferences` that hold KeyboardShortcuts-library hotkeys (scanned at most once an hour), Raycast's and
  Rectangle's preferences, NtfyBar's `config.json` and MaccyPlus's preferences. Apps' sandbox containers are not
  read, except MaccyPlus's when you open Settings › Sources and, after you opt in, sandboxed apps' preference files.
- Key equivalents read from other apps are characters; KeyCut maps them with the US keyboard layout, as it does
  everywhere. Globe (fn) shortcuts aren't listed.

## For agents (CLI)

`keycut` manages everything in KeyCut from a terminal, a script or an AI agent such as a Claude Code session: add,
rename, edit and remove shortcuts, work through Review, show or hide built-in shortcuts, switch presets, list clashes,
run Scan This Mac and change every setting.

```bash
ln -s /Applications/KeyCut.app/Contents/Helpers/keycut ~/.local/bin/keycut
keycut shortcuts add --keys opt+m --name "Wispr Flow: Start Notetaker" --global --show-name on
keycut shortcuts list --json
keycut settings set sort most-used
```

It talks to the running app over a socket in KeyCut's data folder that only your user can open (never the network),
and the app applies every change: the windows update and ⌘Z in KeyCut undoes it. Text by default, `--json` on every
command; exit codes 0 ok, 2 usage, 3 KeyCut not running, 4 not found or ambiguous. `keycut help` lists everything;
[docs/agents.md](docs/agents.md) has every command with an example.

## Uninstall

```bash
brew uninstall --zap --cask keycut
```

Or quit it, drag `/Applications/KeyCut.app` to the Trash, and remove `~/Library/Application Support/KeyCut`.

## Feature requests and contributions

Have an idea for KeyCut? [Request a feature](https://github.com/roypadina/KeyCut/issues/new?template=feature_request.yml) and say what you're trying to do; that matters more than the exact feature. Found a bug? [Report it](https://github.com/roypadina/KeyCut/issues/new?template=bug_report.yml).

Code is welcome too: small, focused pull requests, and an issue first for anything bigger. See [CONTRIBUTING.md](CONTRIBUTING.md).

Tipped on [Ko-fi](https://ko-fi.com/roypadina)? Add your Ko-fi name to the request and it goes to the front of my queue. It's a thank-you, not a purchase: no promise on what ships or when.

## More Mac apps by Roy

Free, open-source Mac menu-bar apps and terminal tools, all on one site: **[apps.roypadina.synology.me](https://apps.roypadina.synology.me/)**.

- [MaccyPlus](https://apps.roypadina.synology.me/apps/maccyplus/) — Maccy plus rules, hotkeys, plugins and a CLI for AI agents.
- [NtfyBar](https://apps.roypadina.synology.me/apps/ntfybar/) — ntfy notifications on your Mac: popups that stay, rules, commands and sandboxed plugins.
- [Window Organizer](https://apps.roypadina.synology.me/apps/window-organizer/) — Clear the desk in one keystroke.
- [SmartHiddenBar](https://apps.roypadina.synology.me/apps/smarthiddenbar/) — Hide the menu bar clutter. Reach it in one click.

## Support

If KeyCut keeps your shortcuts at your fingertips, you can support its development — it's optional and always appreciated.

Once in a while, KeyCut asks too. A small receipt card shows up a few seconds after you close the quick list. It only appears after a week and at least 30 quick-list opens, never while you are typing, in a call or away, never while KeyCut can't see keys, not within a day of the Guide or What's New opening by itself, and at most 3 times a year. "Ask me in 2 weeks" snoozes it, and "Nope, don't ask again" keeps it away until the next major version. If you open the quick list or a KeyCut window while the card is open, or leave it unanswered for 5 minutes, it closes and counts as a snooze. It never takes keyboard focus; its three answers are also in the right-click menu.

[![Support me on Ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/roypadina)

A ⭐ on the repo helps just as much.

## License

[MIT](LICENSE) © Roy Padina
