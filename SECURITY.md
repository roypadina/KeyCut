# Security Policy

## Reporting a Vulnerability

KeyCut runs un-sandboxed with Input Monitoring permission and sees keyboard shortcuts system-wide,
so security reports are taken seriously.
Please **do not** open a public issue for security problems.

Instead, use GitHub's private vulnerability reporting
(**Security → Report a vulnerability** on this repository).

You'll get an acknowledgement within a few days. Once a fix is available it will be released
and the report disclosed, with credit unless you prefer otherwise.

## Scope

KeyCut runs entirely on-device; its only network access is the Sparkle update check. Relevant areas:
the listen-only event tap (`KeyWatcher.swift`, which must drop every key press without ⌘ or ⌃ before
reading it, except the ⌥ presses compared with kept ⌥ shortcuts), the JSON files in
`~/Library/Application Support/KeyCut/`, the local agent socket `agent.sock` there (owner-only, used by the
`keycut` command), and the read-only parsers of other apps' settings.
