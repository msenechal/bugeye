# Wave 2 timeline ledger

Plan: `docs/plans/2026-12-05-wave-2-timeline.md` · Spec: `docs/specs/2026-12-05-wave-2-timeline.md` · Contracts: `docs/specs/2026-12-05-wave-2-contracts.md`

Trust this file and `git log` over memory.

## Tasks

| Task | Status | Commit | CI / notes |
|---|---|---|---|
| 1 | done | 216d153 | plan and ledger |
| 2 | done | 8efa769 | seen failing on the missing name; then on 2.3 (22.999… tenths), see ruling |
| 3 | done | 786ddad | seen failing (37 errors on the missing names) |
| 4–5 | done | 07a4f95 | tests and code written in one step; the compile error on the missing names was not run separately |
| 6 | done | cca8193 | seen failing on the missing names |
| 7 | done | 1687c45 | seen failing on the missing names; then the tests hoisted mutating calls out of `#expect` |
| review #37 | done | — | fresh final review: 0 Critical, 2 Important (I1, I2), 4 Minor |
| I1 | done | see log | `dropLast(ifToken:)`; test at the limit failed first (compile, then green) |
| I2, M1 | done | see log | no-op operations keep flags; Add Zoom refuses to push another segment; 10 issues seen failing first |
| 9 | done | 7ce7ea5 | `MovieInfo` port with `EditStore`; tests seen failing on the missing name |
| 10 | done | 7ce7ea5 | `EditStore`: 14 tests |
| 11 | done | 7887d44 | `TimelineDelivery`: 11 tests; written with the code, compile-red not run separately |
| 12–14 | done | see log | session open/close, captions, editing, preview, autosave: 40 tests; L8, L19 mutation-checked (removing the rewrite or the flag restore fails them) |
| 15–16 | done | see log | export flow and Quick Access Export GIF: 22 tests; two test bugs found by a 25× loop and fixed (a check before the export started; counting the source's own `created`) |
| debug | done | see log | `TimelineDebugParsing`, `TimelineDebugState`, lookups by name: portable, Linux-tested |
| 17–21 | done | #47 (merged 844a8df) | the window; macos CI the check; final review 7 Important fixed |
| 22 | done | see log | `TimelineWiring.install`; a manual macos run (47556130965) found `PreviewComposition.renderSize` main-actor isolated: the wiring calls `ExportBudget.previewSize`, see ruling |
| 23 | done | 44855c7 | L28 end-to-end with `Motion()`, `MediaExporter()`, `AssetMovieInfo` behind `EncoderProbe` |
| 24 | done | see log | checklist `docs/checklists/wave-2-timeline.md`; wiring PR opened with `needs-mac-check` |
| 8 | done | 1a88a17 | seen failing on the missing names; `TimelineWindowLayout` added (the macOS minimum-size check needs portable heights) |

## Rulings

Plan rulings P1–P12 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

Copied from the contracts ledger (Wave 1 K39):
- Ruling (contracts): A7 copies the source's identity attribute with the rest, then applies `identity`; `.keep` would give an export the source's `CaptureID`. Every timeline delivery passes `.new(id)` and a test checks it. (cost if wrong: two files sharing one id.)

- Ruling: `TimelineTime` adds 1e-6 tenths (0.1 µs) before truncating, so 2.3 s reads `0:02.3` (2.3 × 10 is 22.999… in `Double`). (cost if wrong: none.)
- Ruling: `<n> %` in the stage and export lines is the whole percent truncated and clamped to 0…100 (NaN reads 0): `Exporting… 100 %` appears only when done. (cost if wrong: none.)
- Ruling: the view zoom is capped at 64× fit (`TimelineLayout.maximumZoom`); the spec names no limit. (cost if wrong: none.)
- Ruling: a block's edge zone is 6 pt or a third of its width, whichever is smaller, so a narrow block can still be moved by its middle; touching edges at equal distance resolve to the block under the pointer. (cost if wrong: low.)
- Ruling: the summary's `<duration>` uses `MediaTime.text` (`01:15`), as the spec says, though the window's clock uses `TimelineTime`. (cost if wrong: none.)

- Ruling (final review I1): L19's "no undo step" uses a token naming the Add's step (bumped by every record, undo and redo), not a depth, which stays put at the 100-step limit. (cost if wrong: none.)
- Ruling (final review I2): an editor operation whose normalised result equals its input returns the input: no `isAutomatic` cleared, no `captionsEdited` set, so no undo step. (cost if wrong: none.)
- Ruling (final review M1): Add Zoom beeps when the engine's segment would move or drop another segment on normalising. (cost if wrong: low.)

- Ruling: `TimelineSessions` (the set of windows: open, bring forward, bus events, quit, debug state) sits beside `TimelineSession` (one window); `QuickGifExport` is owned by it so one quit alert covers both (§5.9). (cost if wrong: none.)
- Ruling: L16 is enforced in the store (writes after `markDeleted` are dropped) and in the session (no save on a deletion close); a mutation removing the session's check still passes because the store drops the write. Kept both. (cost if wrong: none.)
- Ruling: Redo Captions' result is one undo step and sets `captionsEdited` false (§5.3); an automatic result also replaces the captions of a drag in progress, so the drag's undo step keeps them. (cost if wrong: low.)
- Ruling: the open timeout (10 s) doesn't await the movie loader once it fires, so an adapter that ignores cancellation can't hold the window. (cost if wrong: none.)
- Ruling: `timeline.lastExport` reports `error: cancelled` after a cancel (the spec lists `running`, a name or `error: <description>`). (cost if wrong: none.)
- Ruling: one test failure was seen once in an early 3× run of the session suites and never reproduced in 40 later runs (25 of the session suites, 15 of all `RecordingCoreTests`); its message was not captured. (cost if wrong: a rare flake in CI, which would then be reproduced from its message.)
- Ruling (final review of #39, I1): L16 rests on the check and the rename running in one actor job and the removal queued on the same actor; a `beforeRename` hook test deletes mid-write and a mutation removing outside the actor fails it. (cost if wrong: none.)
- Ruling (final review of #39, M1, M4, M5): Cocoa errors without a POSIX cause map to the nearest errno; `markDeleted` also removes `.<name>.tmp`; a deleted capture loads as none. (cost if wrong: none.)

- Ruling (final review of #44, I1): the close's write is a task chained after any write in flight, kept by `TimelineSessions` and awaited by `finish()`, so the last edit survives a close during a save. (cost if wrong: none.)
- Ruling (final review of #44, I2): closing applies L19 to an empty caption still selected, as a deselect would. (cost if wrong: none.)
- Ruling (final review of #44, I3): `finish()` (the termination gate's finish) closes every window: `editingEnded`, `closed()`, its write; the window controller's `close()` runs first so AppKit's window goes too. (cost if wrong: low.)
- Ruling (final review of #44, M5): Quick GIF shows its panel after loading (≤ 10 s); backlog. (cost if wrong: low.)
- Ruling (final review of #44 M1, claude-review on #44): a cancel that lands while delivery moves the file removes the moved file and its `.srt` and delivers nothing (no clipboard, no badge, no `created`); the job reports it cancelled, with no alert. (cost if wrong: none.)

- Ruling (claude-review on #47): typed caption text is kept in the chrome model and committed by id before any lane or preview click, before the export sheet, and before the window closes; the preview's drain flag is set before its task; a player item made after teardown is dropped; the filmstrip retries failed frames and makes at most 4 at once. (cost if wrong: none.)
- Ruling (claude-review on #47): a stale `.srt` with the export's final stem is replaced, as L6 says; not changed. (cost if wrong: low, as L6 prices it.)
- Ruling (final review of #47, I1–I6): weak captures in the field-commit closure (a closed window was kept alive); the content view answers Undo, Redo, Delete and the zoom actions so NSWindow's own undo manager never takes them; the yellow frame is a `CAShapeLayer` above the player layer; the caption field reloads its text after undo/redo unless you are typing; playback starts only after its seek completes. (cost if wrong: none.)
- Ruling (final review of #47, M4): ⌘E opens the sheet while the caption field is editing too, after committing the field's text (the spec lists ⌘E with the keys the field takes; opening the sheet loses nothing now). (cost if wrong: low.)
- Ruling (final review of #47, M8): a second timeline window open at once doesn't save its frame (AppKit allows one window per autosave name); the first one's frame is what is remembered. (cost if wrong: none.)
- Ruling (final review of #47, I7): "the caption field swallows keys while editing" is tested through the chrome model's `isEditingCaption`, not a real field editor; the Mac batch covers it by hand (checklist F2). (cost if wrong: low.)

- Ruling: the wiring's `previewSize` is `ExportBudget.previewSize(viewPixels:source:)`, the pure function `PreviewComposition.renderSize` forwards to (export §4 says so): `PreviewComposition` is main-actor isolated and the port is `@Sendable`. (cost if wrong: none.)

- Ruling (final review of #53): timeline log lines are `.notice` (as captions'), so `log show` finds them; file names are logged `.public` like captions' lines (Recording's are `.private`), because the checklists read them; never caption text. (cost if wrong: low: file names in the unified log.)
- Ruling (final review of #53): the stale `Export-*` sweep runs at launch (`context.onLaunch`), not inside `install`, so building the services in tests touches no files. (cost if wrong: none.)
- Ruling (final review of #53, 12): `finish()` drops loads in flight, and a load whose entry was dropped opens nothing, so quitting can't open a window. (cost if wrong: none.)

## Waiting on user

- The Mac batch (spec §9 item 4, with `BUGEYE_REQUIRE_ENCODER=1`) and the manual pass (`docs/checklists/wave-2-timeline.md`) on the wiring PR.

## Backlog

- 2026-12-05, claude-review on #47: the filmstrip serves its queue first in, first out; serve the newest (visible) requests first after a fast scroll.
- 2026-12-05, #47 final review M7: the filmstrip makes a new asset and generator per frame and its cache has no bound; reuse one generator, bound the cache.
- 2026-12-05, #44 final review M5: show the Quick GIF panel before loading, with a placeholder summary.
- 2026-12-05, #44 final review M6: a test with a window export and a Quick GIF running together (one quit alert); a test where the preparer ignores cancellation (the `!isClosed` guard).
- 2026-12-05, #39 final review M6: an MP4 delivered to the temp folder leaves its `.srt` there; Quick Access's Save moves only the movie, so the subtitles are purged with the temp folder.
- 2026-12-05, #37 final review M2: seeded property tests of the editor's float edges (normalised, id survives, counts kept, trim ≥ 0.1).
- 2026-12-05, #37 final review M3: a test where the engine's segment normalises away; deleting a zoom leaves the others' `isAutomatic`.
