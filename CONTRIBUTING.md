# Contributing to KeyCut

Thanks for your interest! Bug reports, feature ideas, docs and code are all welcome.

## Ground rules

- **`main` is protected.** No direct pushes; changes land via Pull Request and are
  reviewed/merged by the maintainer ([@roypadina](https://github.com/roypadina)).
- Be respectful — see the [Code of Conduct](CODE_OF_CONDUCT.md).
- Keep changes focused. One logical change per PR, smallest diff that solves it.

## Getting started

```bash
git clone https://github.com/roypadina/KeyCut.git
cd KeyCut
swift test                 # core logic tests
Scripts/package_app.sh     # builds dist/KeyCut.app
```

Requirements: **macOS 14+** to run it; to build it, Xcode 26.5 / Swift 6.3.2 or later (CI pins Xcode 26.5 on the
`macos-26` runner).

`Scripts/package_app.sh` signs with the first code-signing identity in your keychain (or
`CODE_SIGN_IDENTITY` if set) and falls back to ad-hoc. Ad-hoc changes the code hash every
build, so macOS forgets the Input Monitoring grant after each rebuild. A self-signed
code-signing certificate avoids that.

## Layout

- `Sources/KeyCutCore` — pure, tested logic: key identity, registry (kept / pending / ignored),
  conflict engine, built-in catalogue, scanners and external source parsers, JSON storage, the agent
  socket protocol, support-card rules.
- `Sources/KeyCutApp` — the AppKit/SwiftUI menu bar app. `KeyWatcher.swift` is the only file that
  knows the event tap; everything else gets key combos. `GuideContent.swift` holds the Guide pages.
- `Sources/KeyCutCLI` — the `keycut` command for agents and scripts, shipped as
  `KeyCut.app/Contents/Helpers/keycut` (`docs/agents.md`).
- `Tests/KeyCutCoreTests` — Swift Testing suite for the core.
- `Tests/KeyCutScreenshotTests` — offscreen renders of the UI (`RENDER_SCREENSHOTS=<dir>`).
- `docs/demo/` — the README demo, rendered offscreen with fake data (`docs/demo/render.sh`).
- `Assets/icons` — SVG sources for the app and menu bar icons; regenerate the PNG/icns
  with `Scripts/make_icons.sh` (needs `brew install librsvg`).

## Workflow

1. **Fork** and branch: `git checkout -b feat/my-thing`.
2. Make your change; run `swift test` and try it in the packaged app.
3. Match the surrounding style; no drive-by refactors.
4. Open a **Pull Request** against `main`. CI must be green and the maintainer must approve.
5. **Guide + What's New:** a change users can see (new feature, changed behaviour, moved or renamed control) updates
   `Sources/KeyCutApp/GuideContent.swift` in the same PR: a `news` page stamped `"NEXT"` (or, for a feature that
   already has a page, `updated: "NEXT"` + `changed:`), every `tour` page that describes it, and the CHANGELOG
   `[Unreleased]` line. Each page opens with its list label, id and stamps on one line
   (`GuidePage(news: "key-filter", introduced: "NEXT",`). Then run the guide tests
   (`swift test --filter Guide`; renders: `RENDER_SCREENSHOTS=… swift test --filter ScreenshotRenderTests`, pages by id
   in `$RENDER_GUIDE`). Fixes get no page. `GuideState.swift` and `GuideWindow.swift` are the app-agnostic guide kit:
   no app code there.

## Commit messages

[Conventional Commits](https://www.conventionalcommits.org): `feat: ...`, `fix: ...`, `docs: ...`.

## Feature requests and bugs

- **Feature requests:** [open one](https://github.com/roypadina/KeyCut/issues/new?template=feature_request.yml) and say what you're trying to do; that matters more than the exact feature. Search the [open requests](https://github.com/roypadina/KeyCut/issues?q=is%3Aissue+is%3Aopen+label%3Aenhancement) first and 👍 an existing one if it's there.
- **Bugs:** use the [bug report](https://github.com/roypadina/KeyCut/issues/new?template=bug_report.yml).
- **Ko-fi supporters:** add your Ko-fi name to the request and it goes to the front of my queue. It's a thank-you, not a purchase: no promise on what ships or when.
- **Bigger changes:** open an issue before the PR so we agree on the shape first. Small, focused PRs can come straight in.
- Replies are best effort, evenings and weekends. I read everything.
