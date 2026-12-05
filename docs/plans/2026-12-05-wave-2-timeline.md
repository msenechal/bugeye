# Wave 2 timeline: plan

**Goal:** the recording timeline window (preview, transport, trim, Zoom and Captions lanes, inspector, ⋯ menu, Export… sheet), its portable editing model and session, the per-recording edit store, delivery of exports as new captures, Quick Access `Edit` and ⋯ → `Export GIF…`, and the wiring that installs `Motion()`, the caption pipeline and `MediaExporter()`.

**Spec:** `docs/specs/2026-12-05-wave-2-timeline.md` (approved 5 Dec 2026), on the merged contracts `docs/specs/2026-12-05-wave-2-contracts.md`. Where this plan and a spec disagree, the spec wins; the contracts spec wins over the timeline spec. Deviations are ledgered.
**Ledger:** `docs/ledgers/wave-2-timeline.md`. **Commit trailers:** the session's `Co-Authored-By` and `Claude-Session` lines.
**Written and executed under R11** (no approval wait).

## Pull requests

The epic lands as five PRs to `main`, each on its own branch, each branched from the previous one while that one is unmerged (merge commits shrink the next PR's diff on merge). Every PR merges one at a time while `main` is green (contracts §9, N15).

| PR | Branch | Content | Tasks |
|---|---|---|---|
| 1 | `feat/wave2-timeline-core` | plan, ledger; `TimelineTime`, `TimelineStrings`, `TimelineSettings`, `TimelineModule`, `ExportNaming`, `TimelineEditor`, `UndoStack`, `TimelineLayout` | 1–8 |
| 2 | `feat/wave2-timeline-store` | `EditStore`, `TimelineDelivery`, `MovieInfo` port | 9–11 |
| 3 | `feat/wave2-timeline-session` | `TimelineSession`, `QuickGifExport` | 12–16 |
| 4 | `feat/wave2-timeline-window` | `BugeyeApp/Timeline/`: windows, views, sheet, panel, filmstrip, `AssetMovieInfo`, debug commands, their macOS tests (fakes, closures for `PreviewComposition`) | 17–21 |
| 5 | `feat/wave2-timeline-wiring` | `TimelineWiring.install`, the end-to-end tests with real `Motion()` and `MediaExporter()` (L28), the Mac batch list and `docs/checklists/wave-2-timeline.md`; `needs-mac-check`; merges last (after captions' wiring PR and motion's and export's last PRs) | 22–24 |

Draft while work continues; `make test-core lint guards` is the check on drafts (R10). PRs 1–3 are Linux-complete. PR 4 is macOS-only code: it is marked ready for the `macos` job. Each PR gets a fresh final review and one fix pass for Critical and Important findings.

## Facts

- Swift 6.4.3 on Linux (`swift --version`). `make test-core` runs `RecordingCoreTests` with the other portable targets.
- `RecordingCore` depends on `BugeyeCore` and `BugeyeFeatures`; its tests on `BugeyeTestSupport` (`FakeMotionEngine`, `FakeCaptionPreparer`, `FakeMediaExporter`, `FakeGate`, `FakeTextMeasurer`, `FakeFileMetadataStore`, `InMemorySettingsStore`, `FakeClipboard`, `FakeNotifier`, `CaptureEventRecorder`, `TempDirectory`).
- `CaptureFileWriter.move(_:into:named:identity:attributesFrom:)` (A7) copies every preserved attribute of `attributesFrom`, identity included, then applies `identity`: `.keep` would give the export the source's `CaptureID` (contracts ledger). Delivery always passes `.new(id)`.
- `RecordingEdit.normalized()` collapses caption whitespace and cuts at 84 characters, so `TimelineEditor` only sets fields and normalises.
- `MediaTime.text(seconds:)` gives the `▶ mm:ss` badge text; `RecordingDelivery` is the delivery model to follow (§5.6).
- `ActionRouter.onQuickAccessAction`, `QuickAccessActionHandler(state:perform:)`, `TerminationGate.addAsk/addFinish`, `DocumentWindows.opened/closed`, `ThumbnailDecorations.set(_:for:from:)` are the shell pieces.
- `RecordingOptions.Key.reserved` lists `recording.gifWidth` and `recording.gifFps`, now this epic's (N14).

## Plan rulings

- **P1 — The plan names shapes and tests; the code is written task by task in the repository**, test first and seen failing, as the contracts plan did (contracts ledger). (cost if wrong: low.)
- **P2 — Selection** is `TimelineSelection` (`.zoom(UUID)`, `.caption(UUID)`), portable, in `TimelineEditor.swift`. (cost if wrong: none.)
- **P3 — Neighbours** for move and resize are the blocks just before and after in the normalised order of the same lane. A move stops against them and against [0, duration]; the length is kept. (cost if wrong: low.)
- **P4 — Ruler steps beyond the spec's list:** after 1, 5, 10, 30, 60 s come 120, 300, 600, 1800 and 3600 s, so a long recording zoomed to fit still leaves ≥ 60 pt between labels. (cost if wrong: none.)
- **P5 — Re-plan overlap** is a strictly positive intersection: a planned segment that only touches a user segment's edge is kept, and `normalized()` keeps them apart. (cost if wrong: low.)
- **P6 — L19's "no undo step"** applies when the empty caption is still the one the last undo step added (nothing was recorded since its Add): that step is dropped and `captionsEdited` restored. A caption emptied by a later edit, or an added one moved before its text was typed, is deleted as its own undo step. (cost if wrong: low: an extra undo step in a rare sequence.)
- **P7 — L8's rewrite** replaces `captions` and `captionOrigin` in every undo and redo snapshot and leaves each snapshot's `captionsEdited` as it was. (cost if wrong: low.)
- **P8 — `TimelineTime`** truncates to tenths (`0:12.4`), `h:mm:ss.t` from an hour; non-finite or negative reads `0:00.0`; the ruler form drops the tenths (`0:12`, `1:00:00`). (cost if wrong: none.)
- **P9 — Zoom labels** print the scale without trailing zeros (`1.25×`, `1.5×`, `2×`, `2.5×`), `· follow` appended (`2× · follow`). (cost if wrong: none.)
- **P10 — `EditStore` serialises writes per capture with an actor**; `flush()` waits for queued writes; deletion marks the capture, then removes both files after queued writes finish. (cost if wrong: low.)
- **P11 — Ports for macOS facts:** `MovieInfo` (`load(_ url:) async throws -> MovieFacts`, facts = duration, natural size, nominal frame rate) in `RecordingCore/Timeline/`, with a scripted fake in the tests (`Tests/RecordingCoreTests/Timeline/`), since contracts own `BugeyeTestSupport`. (cost if wrong: none.)
- **P12 — Alerts and prompts are ports:** the session asks a `TimelinePresenter` (portable protocol: `alert(title:message:button:)`, `confirmStopExport() async -> Bool`, `beep()`) that the window implements; tests use a recording fake. (cost if wrong: none.)

## Steps only the user can do

- The Mac batch and manual pass (spec §9 items 4–5) on the wiring PR. The session keeps working on other PRs meanwhile and ledgers it under `Waiting on user`.

## Tasks

Each code task: write the tests listed, run `swift test --filter 'RecordingCoreTests\.<Suite>'` and see them fail (a compile error on the missing names counts), implement, run the filter green, then `make test-core lint guards`, commit.

### PR 1 — `feat/wave2-timeline-core`

1. **Plan and ledger.** This file, `docs/ledgers/wave-2-timeline.md`. Commit `Wave 2 timeline: plan and ledger`.
2. **`TimelineTime`** (`Sources/Core/RecordingCore/Timeline/TimelineTime.swift`; tests `Tests/RecordingCoreTests/Timeline/TimelineTimeTests.swift`): `text(seconds:)` (`0:00.0`, `0:12.4` for 12.49, `1:30.0`, `59:59.9`, `1:00:00.0`, NaN, negative, huge), `rulerText(seconds:)`. Commit `Wave 2 timeline: TimelineTime`.
3. **`TimelineStrings`** (every §5 string, the stage line, the summary lines, `zoomLabel`, the counter, the range) and **`TimelineSettings`** (keys, defaults, invalid → default, load/save, `gifFormat`), tests character for character. Commit `Wave 2 timeline: strings and settings`.
4. **`TimelineModule`** (`id` `timeline`; `quickAccessActions()` = `timeline.edit` primary order 0 kinds `[.recording]`, and `timeline.exportGif` `.menu` order 850 kinds `[.recording]`). Commit `Wave 2 timeline: TimelineModule`.
5. **`ExportNaming`**: `stem(for source: URL, format: ExportFormat)` (MP4 ` (edited)` once; GIF the stem). Commit `Wave 2 timeline: ExportNaming`.
6. **`TimelineEditor`** + `TimelineSelection`: one test per §5.4 row and its clamps (trim start/end, I/O, reset; zoom move/resize/scale/follow/focus, add, any change clears `isAutomatic`, re-plan, remove all; caption move/resize with 0.3 s, text, add (free space, inside a cue, end at next cue), `captionsEdited`; delete). Commit `Wave 2 timeline: TimelineEditor`.
7. **`UndoStack`** (generic, limit 100, record/undo/redo, `dropLastIfDepth`, `rewrite` for L8). Commit `Wave 2 timeline: UndoStack`.
8. **`TimelineLayout`** (constants of §5.2, time ↔ x at fit and zoomed, scroll, tick step and ticks, hit testing edges vs bodies, snapping within 6 pt, the view-zoom steps ×1.5 / ÷1.5 / fit). Commit `Wave 2 timeline: TimelineLayout`. Open the draft PR.

### PR 2 — `feat/wave2-timeline-store`

9. **`MovieInfo`** port and `MovieFacts`, plus the test fake. Commit `Wave 2 timeline: MovieInfo port`.
10. **`EditStore`**: paths; save (temp `.<name>.tmp` then rename, sorted keys), load (unknown version, unreadable → nil, `normalized()`), transcripts; serialised writes; `markDeleted` drops pending and later writes and deletes both files (L16); a failing write reported; `removeStaleExportFolders(now:)` (L26). Commit `Wave 2 timeline: EditStore`.
11. **`TimelineDelivery`**: §5.6 in order; folder fallback with Capture's notice; the temp folder refusing → a thrown error the caller shows; `.srt` beside the final stem replacing a stale one; clipboard; badge `▶ m:ss` / `GIF`; `created` fields (`kind`, `pixelsPerPoint` = source × output width ÷ source width, duration); `identity: .new(id)` and `attributesFrom` = the source (L17: a test that the delivered file has a new id and the source's preserved attributes). Commit `Wave 2 timeline: TimelineDelivery`.

### PR 3 — `feat/wave2-timeline-session`

12. **`TimelineSession` open/close** (§5.1, L15, L30): loads with `MovieInfo`, the timeline, the stored edit, the transcript; geometry; the new document with the plan; the load failure alert; `opened()` then `editingStarted`; every close path `editingEnded` then `closed()` once. Commit `Wave 2 timeline: session open and close`.
13. **Preparation** (§5.3, L8, L19, L25, L32): stage strings, result applied (snapshots rewritten), discarded after an edit, applied after an empty Add Caption removed, cancelled at close, Redo Captions, transcript cache. Commit `Wave 2 timeline: captions preparation`.
14. **Editing and preview** (§5.4): undo per committed operation, drags live then one step, selection, keys' operations, status line, inspector model; composer rebuild with generation check, throttle 10/s, `captionScaleHeight`, pixel-size changes (L22), the unzoomed composer with a zoom selected and paused (L10); autosave 1 s after a change and at close, failure retry and status (L21). Commit `Wave 2 timeline: editing, preview and autosave`.
15. **Export** (§5.5, §5.6, L11, L12, L23, L24): sheet model (format and choices from settings, disabled caption controls with no cue in the trim, summary), job (work folder, stem, format, composer, subtitles), progress, cancel, failure alert, delivery, work folder removed; close and quit while exporting. Commit `Wave 2 timeline: export flow`.
16. **`QuickGifExport`** (§5.9, L20): document choice (open window, stored, plan), trim ignored, nothing written to `Edits/`, the GIF settings, `state` while running, cancel, `deleted` cancels, failure alert, delivery; the shared quit participant. Commit `Wave 2 timeline: Quick Access Export GIF`.

### PR 4 — `feat/wave2-timeline-window` (not compiled here: verified by the macos CI job)

17. `TimelineWindows`, `TimelineWindowController` (window, title, size, autosave name, close prompt), `TimelinePresenter` adapter.
18. `PreviewView` (`AVPlayerLayer`, yellow-frame overlay and drag), `LanesView` (drawing from `TimelineLayout`, mouse), `InspectorView`, transport bar, ⋯ menu, keys and responder-chain actions.
19. `ExportSheet` (SwiftUI) and `GifExportPanel`.
20. `FilmstripLoader`, `AssetMovieInfo`.
21. `DebugTimelineCommands.swift` (§5.8) and macOS tests (§7: layout at minimum size, keys, menus, sheet, panel, fake end-to-end).

### PR 5 — `feat/wave2-timeline-wiring` (last)

22. `TimelineWiring.install(_:captions:)`, modules, handlers, opener, termination participants, store subscription, stale folders, logger; macOS test with `AppContext.testing`.
23. End-to-end with `Motion()` and `MediaExporter()` behind `EncoderProbe` (L28).
24. `docs/checklists/wave-2-timeline.md`, PR description with the Mac batch list and the `CLAUDE.md changes` block; `needs-mac-check`.

## Review Focus

- Late async results: composer builds, caption results, exports and saves arriving after close, delete or a newer change (generation checks).
- The identity rule: every delivered export is `.new(id)` with `attributesFrom` the source; nothing else ever reaches `CaptureFileWriter.move`.
- Exactly-once `editingEnded` / `closed()` on every close path, including `deleted` during an export and quit.
- Float edges in the editor's clamps (exactly 1 s zooms, 0.3 s captions, 0.1 s trims) against `normalized()`'s tolerance.
