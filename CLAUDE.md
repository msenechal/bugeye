# Bugeye

Bugeye is a personal macOS 26 menu-bar app for one user on one Apple Silicon Mac: screenshots, annotation, recording, OCR, provenance, search and collections, a replacement for CleanShot X. It is being rebuilt by Claude agents from the design atlas in `design/`, which holds everything the first build learned. Read `design/README.md` first; `design/14` holds the user's newest rulings and wins over older docs; `design/11` has the process, the toolchain traps and the recurring bug classes. Each wave is specified in `docs/specs/` and planned in `docs/plans/`.

## Commands

| Command | What | Where |
|---|---|---|
| `make test-core` | Build and test the portable targets | Linux and Mac (what CI's `linux` job runs) |
| `make lint` / `make format` | `swift format` check / fix (`.swift-format`) | Linux and Mac |
| `make guards` | Bug-class guards (`scripts/guards.sh`) and their self-test | Linux and Mac |
| `make build`, `make test` | Every target and every test | Mac with Xcode |
| `make bundle` | `build/Bugeye.app`, ad hoc signed (`CONFIG=debug` for a debug bundle) | Mac |
| `make cert` | Once: the self-signed "Bugeye Dev" signing identity | the user's Mac |
| `make install` | Bundle, sign with "Bugeye Dev", copy to `~/Applications`, relaunch | the user's Mac |
| `make fixture` | Run the fixture app | Mac |
| `make check-release-symbols` | Release builds contain no debug channel | Mac |

A cloud session runs on Linux: it can run the first three rows. Everything else is checked by the `macos` CI job on the pull request.

## Features

What `main` does today. Each wave's wiring PR adds its lines; the wave-closing PR applies them (contracts K26).

- **Shell (Wave 0, Wave 1 contracts):** menu-bar agent with a status menu (current hotkeys, Recording's override), Settings (General, AI and each module's pane), the main menu while a document window is open, quit through `TerminationGate`, the debug channel (debug builds), folder ownership checked on epic branches (`make ownership`).
- **Capture (Wave 1):** ⇧⌘3 full screen, ⌥⇧⌘3 every display (one timestamp), ⇧⌘4 area with Space for a window and Return for the last area (persisted in `capture.lastArea`); the selection overlay; save → copy (PNG + file URL) → `created` on the bus; temp folder `~/Library/Caches/dev.msenechal.bugeye/Captures/` purged at launch and hourly; the Screen Recording alert; Settings → Capture and Settings → Shortcuts (Carbon registrar, macOS conflict detection).
- **Quick Access (Wave 1):** a floating thumbnail per capture (a stack of up to 5, auto-dismiss, hover and Esc, ⇧-click selection) with Copy, Save, Save As…, Reveal in Finder, Delete and drag-out; Settings pane `Quick Access`.
- **Editor (Wave 1):** the annotation editor, opened from Quick Access's Edit or a double-click, or from Open Last Capture: 11 tools with letter keys, text entry, options, background frame, undo, zoom; Copy, Save, Save As… and a drag handle; gone-file and unsaved-changes prompts, and quit asks every dirty editor in turn. The canvas and exports draw from one display list.
- **Recording (Wave 1):** ⇧⌘5 / Record Screen: area, display or window; options bar (Mic, System audio, Cam, Keys, Clicks, ⚙); 3 · 2 · 1 countdown; ● menu (Pause, Stop, Restart, Discard); MP4 with one mixed audio track, `.mov` fallback; click rings, keystroke badge, webcam bubble; delivery like a capture with a `▶ mm:ss` badge; a silent event timeline per recording in `~/Library/Application Support/dev.msenechal.bugeye/Timelines/<CaptureID>.timeline.jsonl` (never typed text).
- **OCR word map (Wave 1):** every new screenshot is read in the background (Vision `.accurate`, off the main actor) into an in-memory `TextMap` keyed by capture id + file fingerprint (`TextServices.maps`); `TextLayout` gives the text map. Nothing user-visible until Wave 2's Capture Text, find, sweep and index.

## Next

- **Wave 2** consumes what Wave 1 left ready: `TextServices.maps` (`map(for:)`, `isCurrent`) for Capture Text, Copy Text, find, the sweep and the index; Recording's Trim + GIF (reserved keys `recording.format`, `.gifWidth`, `.gifFps`).
- Later epics plug into Quick Access through `QuickAccessActionSpec` (`.primary` Edit/Trim/Open, `.menu` items, `.selection` Combine) and `ThumbnailDecorations`, with no Quick Access edit.
- The Editor's later epics fill its reserved slots: Copy Text, Copy for AI, the source chip, the find and sweep bars, snapping, Live Text (Editor E8). E23: if the manual pass measures a Strong 5K blur at 300 ms or more, the gaussian moves to Core Image.
- Open items from every Wave 1 epic are in `docs/backlog.md` (among them: hotkey letters through the current keyboard layout, and Capture's adapters injectable through `AppServices`).

## Layout

```
Package.swift              every target is declared here; feature branches never edit it
Sources/BugeyeCore/        portable: geometry, PixelBuffer, display list, CaptureID, settings, ports, CaptureFileWriter,
                           captures and the event bus, selection, ScreenActivity
  Ports/Capture/           ScreenSource, WindowListReader, ImagePipeline, HotkeyRegistrar, SystemShortcutReader
  Ports/Text/              TextReader, OCRLine/OCRWord, ImageFileReader
  Ports/Recording/ Ports/Accessibility/   MediaPermissions; AXReader
  Timeline/                the recording timeline schema
Sources/BugeyeFeatures/    portable: FeatureModule, FeatureRegistry, ActionRouter, the status and main menus, Quick
                           Access action types, TerminationGate, shell strings
  Shortcuts/               ShortcutsModel, ShortcutConflicts, ShortcutStrings
Sources/BugeyeTestSupport/ portable: every fake, TempDirectory, the fixture app's content
Sources/Core/<Area>Core/   portable: one per area (Capture, QuickAccess, Editor, Recording, Motion, Text,
                           Provenance, Search, Collections, Guide, AI); empty until its wave
  CaptureCore/             CaptureFlow (the capture state machine, one owner), CaptureController (performs its
                           effects, implements AreaSelector), coordinates, SelectionGeometry, WindowShadow,
                           OutputRouter, TempJanitor, CaptureModule, CaptureStrings
  QuickAccessCore/         the QuickAccessModel view model, the strip/menu builder, file actions, settings, strings
  EditorCore/              the model and EditorDocument undo, InteractionController, EditorRenderer (builds the
                           display lists), RegionEffects (blur, pixelate), EditorSessions (open, save, close and quit
                           rules behind EditorHost), LastCapture, EditorStrings
  RecordingCore/           the flow reducer, clock, geometry, timeline recorder, delivery, overlays as display lists
  TextCore/                TextMap, TextMapBuilder, find, TextLayout, StripPlan, PixelResample, TextMapReader,
                           CaptureTextMaps, LatestReading, TextServices
Sources/Mac/MacAdapters/   macOS: the real adapters behind the ports
  Shared/                  pasteboard, notifier, Screen Recording permission, Core Text measurer, PixelBufferImages
  Capture/                 ScreenCaptureKit, CGWindowList, ImageIO, Carbon, symbolichotkeys adapters
  DisplayList/             the one Core Graphics executor for display lists (Editor and Recording's overlay)
  Text/ Images/            VisionTextReader, ImageIOFileReader
  Accessibility/ Permissions/   AXPointReader; SystemMediaPermissions (Recording)
Sources/BugeyeApp/         macOS: the app shell (menu bar, Settings, wiring, debug channel)
  Wiring/                  AppContext and one <Epic>Wiring.swift per epic
  Capture/                 overlay window and view, AppCaptureShell, alert, Capture pane, debug commands
  Shortcuts/               Shortcuts pane
  QuickAccess/             controller, panel, SwiftUI thumbnail, pane, the quickAccess.stack debug command
  Editor/                  window, canvas, text view, SwiftUI chrome, ImageIO export, prompts, EditorManager
  Recording/               controller, stream and writer, converter, windows, overlay, input monitor
Sources/BugeyeFixture/     macOS: the fixture app for smoke and end-to-end tests; never shipped
Sources/BugeyeIconTool/    macOS: draws the icon and the menu-bar glyph
Tests/<Target>Tests/       one test target per target; area tests keep recorded data in Fixtures/
                           (recorded OCR fixtures in Tests/TextCoreTests/Fixtures/)
scripts/                   guards, ownership, bundle, cert, install, CI helpers
docs/specs/ docs/plans/ docs/ledgers/ docs/checklists/ docs/backlog.md
design/                    the design atlas (read-only)
```

## Rules that cut across everything

- **Portable first.** Logic goes in a portable target with tests that run on Linux. macOS targets only adapt Apple frameworks and render. Portable targets import Foundation and Swift modules only (`make guards` checks).
- **One capture-file writer.** Only `CaptureFileWriter` writes or rewrites a capture file, so the `dev.msenechal.bugeye.*` attributes and `kMDItemWhereFroms` survive. No `.atomic`, `atomically: true` or `replaceItemAt` anywhere else (`make guards` checks).
- **Every system service behind a port.** A protocol in `BugeyeCore`, a fake in `BugeyeTestSupport`, the adapter in `MacAdapters`. Settings go through `SettingsStore`, secrets through `SecretStore` (the Keychain); `UserDefaults` appears only in `Sources/Mac`.
- **Nothing slow on the main thread.** Accessibility, Vision, ImageIO, export and network calls are slow; run them off the main actor with timeouts.
- **Identity checks on async results.** A result that arrives late checks a generation or identity before it changes state, so it never overwrites newer state (see `AIKeySettings.testKey`).
- **Settled strings.** Every user-visible string is copied exactly from the spec. Keep them in one place (`ShellStrings`, `AIKeyStatus.message`) and test them character for character.
- **Never store typed text.** Text-entry and secure fields are never read, stored or sent (`AXElementInfo.text` is nil for them).
- **No name clashes.** Darwin already has `Point` and `Rect`, SwiftUI has `Color` and `Path`, AppKit has `document`. Check before naming a type (`Point2D`, `Rect2D`, `RGBAColor`, `VectorPath` exist for this reason).
- **AI is opt-in per feature, off by default.** Before writing Claude API code, load the `claude-api` skill; `AnthropicClient` checks `stop_reason` and retries only 429, 5xx and connection errors.
- **Debug-only code** lives in files named `Debug*.swift` that start with `#if DEBUG`.

## Swift and tests

- Swift 6.4 (`.swift-version`), Swift 6 language mode in every target, deployment target macOS 26. The Mac uses Xcode; Linux uses the `swift:6.4.3-noble` image.
- Swift Testing only (`import Testing`). `#expect` can't take a `mutating` call: hoist it into a `let`. Never spin `RunLoop.main` in a test. Give each test its own `TempDirectory`. Import what you use.
- `swift test --filter` is a regex over `Target.Suite/test()` names.
- Vision-backed tests are skipped on hosted CI ("needs a real Mac") and run on the Mac with `BUGEYE_REQUIRE_VISION=1`; `BUGEYE_RECORD_OCR=<dir>` records OCR fixtures; `BUGEYE_UPDATE_GOLDENS=1` rewrites TextCore goldens.

## Git and process

- Work on a branch (`feat/<wave>-<slice>`), never on `main`. Push and open a draft pull request early. CI (`linux`, `macos`, `claude-review`) never runs on drafts: while the PR is a draft, `make test-core lint guards` is your check and you batch commits into few pushes. Mark the PR ready (or start a manual `workflow_dispatch` run) when you need the `macos` job; every push to a ready PR re-runs CI and the review. Never merge: the user merges.
- Commit messages end with the trailer lines your session's instructions give (Co-Authored-By, Claude-Session). Pull request descriptions end with the Claude Code line they give.
- The process is in `.claude/skills/`: `brainstorm` → `write-spec` → `write-plan` → `execute-plan` → `final-review` → fix pass → `manual-checklist`. During execution, decide ambiguities yourself, record each as `Ruling:` in the ledger (`docs/ledgers/`) and keep going.
- Leave `docs/rd/` and `t.md` untracked and untouched: they are the user's notes.
