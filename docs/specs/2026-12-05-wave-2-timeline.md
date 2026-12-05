# Wave 2: The timeline window

**Status:** approved 5 Dec 2026 (after the Wave 2 spec review and decisions B5–B8; user confirmed the automatic-zoom quick GIF, remembered export choice and disclosure-first "Sent to Claude") · **Date:** 5 December 2026 · **Process:** spec (this) → plan → execution → final review → fix pass → Mac batch → manual pass

The timeline window is where a recording is edited: it grows `design/04`'s trim window into one window with a preview, a filmstrip with trim handles, a **Zoom** lane and a **Captions** lane, an inspector, and an **Export…** sheet. It opens on a recording from Quick Access, with the automatic zoom plan already in place; captions arrive while you work. Exports are delivered like captures. Quick Access ⋯ → `Export GIF…` exports a recording as a GIF without opening the window (contracts B8). This epic owns the window, its editing model, the per-recording store, delivery, and the wiring that installs the motion engine, the caption pipeline and the exporter (`docs/specs/2026-12-05-wave-2-contracts.md`; motion, captions and export are their own specs).

## 1. Decisions

| # | Decision |
|---|---|
| B1 | Zoom segments are planned after recording, shown on the timeline, dragged, deleted or added, previewed, and baked in on export. The default plan must look good with no edits. |
| B2 | Captions come from the caption pipeline (on-device transcription, cleanup on device or by Claude, fallbacks); the window shows what happened in one line. |
| B3 | English only. |
| B4 | One window: trim the ends, edit zoom segments, edit caption text and timing, preview, export MP4 (captions off / burned in / `.srt`) or GIF. No transcript cutting, no silence cuts. |
| B5 | Silent recordings get template action captions, on by default (the Captions pane's toggle turns them off). |
| B6 | Captions are prepared the first time a recording is opened in this window (captions S1). |
| B7 | The MP4 export's Captions option defaults to `Burned in` when the recording has captions, `Off` when it has none (L11, L23). |
| B8 | Quick Access ⋯ → `Export GIF…` on recordings: the whole recording, the window's GIF settings, a new capture, with progress and the window's GIF failure strings. This epic owns it (contracts N33, L20). |

Rulings (cost if wrong in brackets):

| # | Ruling | Why |
|---|---|---|
| L1 | **Entry points:** Quick Access's primary button `Edit` on recordings (and double-click), and Open Last Capture on a recording (`router.onOpen(.recording)`). One window per capture: opening it again brings it forward. Quick Access ⋯ → `Export GIF…` exports without a window (L20). | `design/04` §1.7 put Trim there; the editor uses `Edit` for screenshots, so one word for "open it to change it". [Low] |
| L2 | **The window is usable at once:** video, trim and the zoom plan (pure, instant) appear immediately; captions are prepared in the background on the first open (captions S1, contracts B6) and fill the lane when ready. Export works meanwhile, with the captions there are. | You never wait on transcription to trim or zoom. [Low] |
| L3 | **No Save:** the document (`RecordingEdit`) autosaves 1 s after each change and when the window closes, under the capture's identity (contracts N12), written to a temp name and renamed. Reopening restores everything. | It is an edit list, never the movie; the movie only changes by exporting a new file. [Low] |
| L4 | **Undo is per window**, up to 100 steps, each a whole-document snapshot; one user action is one step (a drag is one step, at its end). | Simple and exact; documents are small. [Low] |
| L5 | **Exports are new captures**, never a change to the source: `<source stem> (edited).mp4` and `<source stem>.gif`, ` (2)` on a clash (the writer), delivered like a recording (save folder or temp per the Capture pane's toggles, clipboard, badge, `created`), and the window stays open. | `design/04` §1.7 and §5.3 ("name copies after the recording"). [Low] |
| L6 | **The `.srt` sidecar** is moved beside the delivered MP4 with the same stem; a stale `.srt` of exactly that name is replaced. It is not a capture (no identity, no thumbnail). | Players load `<movie>.srt` only by name. [Low: a stale sidecar of a deleted export is overwritten.] |
| L7 | **The preview always shows captions burned in** and plays only inside the trim. | You check captions where they'll be; the sheet decides whether they're exported. [Low] |
| L8 | **A caption result that arrives after you edited captions is not applied**; the lane says so and ⋯ → Redo Captions replaces yours on request. An automatic result applied to an untouched track is not an undo step: it replaces the captions in every undo snapshot too. | Late async results never overwrite newer state (`design/11` §6). [Low] |
| L9 | **Recordings without a timeline** (timeline off, recovered takes, exported copies) open with no automatic zoom and a one-line note; Add Zoom still works, centred. | Exports have no timeline by design (contracts N12). [Low] |
| L10 | **While a zoom segment is selected and the preview is paused, the preview shows the frame unzoomed with a yellow frame** marking that segment's view; dragging the frame sets its focus. | The one direct way to say "zoom here". [Low] |
| L11 | **The export sheet remembers** its format and choices (`timeline.*`, `recording.gifWidth`, `recording.gifFps`). The MP4 Captions option defaults to `Burned in` (contracts B7, L23); with no captions to export it shows `Off` (L24). | `design/04` §1.8 remembered GIF choices; B7. [Low] |
| L12 | **One export at a time per window.** Closing the window or quitting during an export asks first. | A window owns its export's lifetime. [Low] |
| L13 | **The window follows its file:** `moved` and `saved` update its URL; `deleted` closes it, cancels its work and deletes its edit and transcript. | Quick Access can save or delete a recording while it is open (`design/04` §2.13's `MediaWindows`). [Low] |
| L14 | **The portable `TimelineSession`** owns every decision (opening, preparation, editing, export flow, delivery) as testable code; AppKit only draws and forwards input. | Wave 1's reducer lesson (`design/04` §5.3). [Low] |

Rulings added after the Wave 2 spec review and your decisions B7–B8 (each cites its source; cost if wrong in brackets):

| # | Ruling | Why |
|---|---|---|
| L15 | **The window tells Quick Access it is editing.** Opening: `documentWindows.opened()`, then `editingStarted` for the capture (origin `timeline`). Closing, however it closes (the user, `deleted`, quit): `editingEnded`, then `documentWindows.closed()`, exactly once per opened window (§5.1, §5.7). | Wave 2 spec review, finding 6: Quick Access pauses a thumbnail's auto-dismiss only on these events, and an unbalanced `closed()` logs a fault (K37). [Low] |
| L16 | **`deleted` wins over late writes.** The store first marks the capture deleted: pending and later writes for it (autosave, the close's save, a transcript cache write) are dropped, and the close the deletion triggers doesn't save; then it deletes both files (§5.7). | Wave 2 spec review, finding 7: a 1 s autosave or a cache write landing after the delete left orphan files (`design/11` §6, late async results). [Low] |
| L17 | **Exports keep the source's provenance:** delivery moves the output with `CaptureFileWriter.move(…, identity: .new(id), attributesFrom: source)` (contracts A7), so the new capture carries the recording's preserved attributes (`isPreserved`) with a new identity. | Wave 2 spec review, finding 8: AVFoundation and ImageIO write fresh files, so `move` alone dropped the provenance and `kMDItemWhereFroms` the first build carried (`design/04` §2.13, `design/11` §6). [Low] |
| L18 | **`TimelineSession` reaches macOS code only through ports:** `measurer: any TextMeasuring` (the wiring passes `CoreTextMeasurer()`, Linux tests `FakeTextMeasurer`) and `previewSize: (viewPixels: Size2D, source: Size2D) -> Size2D` (the wiring passes `PreviewComposition.renderSize`). | Wave 2 spec review, finding 5: the session is portable (`RecordingCore/Timeline/`) and the guards forbid CoreText and AppKit there. [Low] |
| L19 | **An Add Caption removed empty on deselect restores `captionsEdited`** to its value before the Add, as it leaves no undo step. | Wave 2 spec review, finding 16: otherwise an arriving result was discarded although the track was unchanged. [Low] |
| L20 | **Quick Access ⋯ → `Export GIF…` (contracts B8, N33) is a windowless export by this epic** (§5.9): the whole recording (trim ignored, always), with the zooms and captions of its document (the open window's current document, else the stored one), or with the automatic plan and no captions when it has none; width, frame rate and burn-in from the sheet's remembered GIF choices; a small night progress panel; delivered like the window's exports; the window's GIF failure strings. Nothing is saved to `Edits/`. | B8 asks for the first build's ⋯ item without its pickers. The document's zooms are what you'd get from the window; with no document the automatic plan is what the window would show (B1: the default plan must look good unedited); captions exist only once the window has prepared them (B6). [Medium: if you want an unzoomed GIF from a never-opened recording, `QuickGifExport` uses `[]` instead of the plan.] |
| L21 | **A failed save is retried and shown.** A failed autosave is retried at the next change and at close; from the first failure the status line shows `Changes couldn't be saved. Check free disk space.` until a save succeeds. A failed transcript cache write is only logged (`save failed: <errno>`). | Wave 2 spec review, finding 17: nothing said what a full disk did. [Low] |
| L22 | **The preview's composer is also rebuilt when the preview's pixel size changes** (resize, a move to a display with another backing scale), under the same generation check, at most 10 times a second. | Wave 2 spec review, finding 18: the render size went stale. [Low] |
| L23 | **`timeline.captionExport` defaults to `burnedIn`** (contracts B7): the sheet shows your last MP4 caption choice, `Burned in` until you pick another. | Your decision B7 (was `Off`). [Low: if you meant "Burned in every time, whatever you chose last", the sheet stops remembering this one choice.] |
| L24 | **With no non-empty cue inside the trim, the export runs as `off` (MP4) or without burn-in (GIF)**; the sheet shows `Off` and an unchecked `Burn in captions`, both disabled, with `No captions yet.`; the saved choice is unchanged and no `.srt` is written. | Wave 2 spec review, finding 29; B7's "Off when it has none". [Low] |
| L25 | **The captions notice is shown for the window session that received it**; it isn't stored, so a reopened window's status line has no caption line (the "Sent to Claude" line was shown when the result arrived, `design/13` §5 rule 2). | Wave 2 spec review, finding 30, text-only option. [Low: storing it is one optional field in `RecordingEdit`, a contract amendment.] |
| L26 | **At install, `Export-*` folders in `CaptureFolders.temp` older than 24 h are removed** (`TempJanitor` skips folders). | Wave 2 spec review, finding 31: a crash or force quit left work folders behind. [Low] |
| L27 | **Debug commands parse unambiguously** (§5.8): `timeline.set`'s file name is everything before the first ` {`; `timeline.export`'s mode is the last word; `timeline.open` and `timeline.exportGif` answer `started` or `error: no such recording`, and load errors appear in `timeline.state` / `timeline.lastExport`. | Wave 2 spec review, finding 28: file names have spaces and handlers are synchronous. [Low] |
| L28 | **The macOS end-to-end test with the real `Motion()` and `MediaExporter()` lands in the wiring PR**, after motion's and export's last PRs. | Wave 2 spec review, finding 36: it needs export's `SyntheticMovie` and `EncoderProbe` and motion's `Motion`. [Low] |
| L29 | **`TimelineSession`, `QuickGifExport` and `EditStore` log through an injected `log` closure** (contracts N27), mapped to Logger category `timeline` by the wiring. | Wave 2 spec review, finding 20: `import os` is forbidden in `RecordingCore`. [Low] |
| L30 | **The timeline file is `EventTimeline.url(for: item.id, home: context.home)`** (§5.1). | Wave 2 spec review, finding 27: the draft dropped the `home:` argument. [Low] |
| L31 | **The preview's composer passes `captionScaleHeight` = the source's pixel height** (contracts N21), so the preview shows the burned-in MP4's captions at any view size; exports pass nil. | Wave 2 spec review, finding 11: L7 promises captions "where they'll be". [Low] |
| L32 | **The status line shows `result.message`** (contracts N20), which adds `Sent to Claude: transcript text and matching on-screen words.` after any send. | Wave 2 spec review, finding 2. [Low] |

## 2. Scope

In scope: `TimelineModule`; the window (preview, transport, lanes, inspector, ⋯ menu, export sheet); Quick Access ⋯ → `Export GIF…` (`QuickGifExport`, `GifExportPanel`, L20); `TimelineSession`, `TimelineEditor`, `TimelineLayout`, `TimelineTime`, `TimelineStrings`, `TimelineSettings`, `EditStore`, `TimelineDelivery`, `ExportNaming`; filmstrip; main-menu integration; termination; debug commands; `TimelineWiring` (which installs `Motion()`, the caption pipeline from `CaptionsWiring` and `MediaExporter`).

Out of scope: zoom planning, caption timing and frame drawing (motion); transcription and cleanup (captions); encoding and the compositor (export); a Settings pane (none in this epic); multi-range cuts and silence cuts (M13); a GIF recording format (contracts N14).

## 3. Uses from the contracts

From `docs/specs/2026-12-05-wave-2-contracts.md`:
- §4.1–4.2: `RecordingEdit` (+ `normalized()`, `minimumTrim`), `ZoomSegment`, `CaptionCue`, `CaptionOrigin`, `MediaRange`, `VideoGeometry`, `MotionEngine` (`zoomPlan`, `zoomSegment(at:)`, `captionLines`, `subtitles`, `composer`), `ComposerRequest` (with `captionScaleHeight`, N21), `FrameComposing`, `FakeMotionEngine`, `FakeFrameComposer`.
- §4.3: `CaptionPreparing`, `CaptionRequest`, `CaptionStage`, `CaptionResult` (`message`, `sentToClaude`, N20), `CaptionNotice.message`, `FakeCaptionPreparer`.
- A7: `CaptureFileWriter.move(_:into:named:identity:attributesFrom:)`; A8: `TimelineFile.init(header:lines:)` (tests).
- §4.5: `GifPlan`, `MediaExporting`, `ExportJob`, `ExportFormat`, `CaptionExport`, `GifWidth`, `ExportOutput`, `ExportError` (descriptions), `FakeMediaExporter`.
- §4.7: `TimelineWiring.install(_:captions:)`.
- Export's `PreviewComposition` (`playerItem`, `update`) and `MediaExporter` (export §4), used only by the window and the wiring.
- Wave 1 contract: `CaptureEventBus`, `CaptureItem`, `CaptureEvent` (`previewMaxWidth`; `editingStarted`, `editingEnded`, L15), `CaptureFileWriter.move` (+ its errors), `CaptureFolders`, `OutputSettings`, `OutputStrings`, `ClipboardWriter`, `Notifier`, `ThumbnailDecorations` (`mediaBadge`), `ActionRouter` (`onQuickAccessAction`, `onOpen`), `QuickAccessActionSpec` (`.primary`, `.menu`), `QuickAccessActionHandler` (`state`), `DocumentWindows`, `MainMenu` selectors, `TerminationGate` (`addAsk`, `addFinish`), `NightChrome`, `DebugCommands`, `MediaTime`, `EventTimeline.url(for:home:)`, `TimelineReader`, `TextMeasuring` + `CoreTextMeasurer`, `PixelBufferImages`, `FakeGate`, `AppContext.testing`.

## 4. Settings

No pane. Keys this epic writes (contracts §6):

| Key | Type | Default |
|---|---|---|
| `timeline.exportFormat` | String: `mp4`, `gif` | `mp4` |
| `timeline.captionExport` | String: `off`, `burnedIn`, `sidecar` | `burnedIn` (contracts B7, L23) |
| `timeline.gifCaptions` | Bool | false |
| `recording.gifWidth` | Int: 480, 720, 0 (original) | 480 |
| `recording.gifFps` | Int: 10, 15, 24 | 15 |

Invalid values fall back to defaults. The GIF keys (`recording.gifWidth`, `recording.gifFps`, `timeline.gifCaptions`) are also what Quick Access `Export GIF…` uses (L20).

## 5. Behaviour

### 5.1 Opening

1. `Edit` (Quick Access primary, id `timeline.edit`, order 0, kinds `[.recording]`), double-click, or Open Last Capture on a recording → `TimelineSession.open(item)`. An open window for that capture comes forward instead.
2. Off the main actor: load the asset (duration, first video track's natural size and nominal frame rate); read the timeline (`EventTimeline.url(for: item.id, home: context.home)`, L30; `TimelineReader`; any failure → none); read `Edits/<id>.edit.json` and `Transcripts/<id>.transcript.json` (unknown version or unreadable → none). Not readable, no video track, or not ready within 10 s → alert `Couldn't open this recording` / `It may have been moved, deleted or damaged.` / `OK`; no window.
3. Geometry: `pixelSize` = natural size; `pointSize` = the timeline header's area size, else `pixelSize ÷ item.pixelsPerPoint`; `frameRate` = nominal (30 if unknown).
4. Document: the stored one (`normalized()`), else a new `RecordingEdit` whose `zoom = motion.zoomPlan(timeline:geometry:duration:)` (empty without a timeline).
5. The window opens: `documentWindows.opened()`, then `editingStarted` for the capture (origin `timeline`, L15); the preview at the trim start, nothing selected. On close, however it happens: `editingEnded`, then `documentWindows.closed()`, exactly once.
6. If `captionOrigin == .none` and `!captionsEdited`: preparation starts (§5.3).

### 5.2 The window

Standard titled, closable, resizable, miniaturizable window, dark appearance, NightChrome tokens; title = the file name (`Recording 2026-12-05 at 10.03.12.mp4`); default 1080 × 720 pt, minimum 760 × 560, centred on first show, frame remembered per window by AppKit's autosave name `Timeline`. Top to bottom:

1. **Preview** (fills the remaining height): the composed video (export §4, L7), aspect fit on black. Click toggles play.
2. **Transport bar** (40 pt): play/pause button (SF Symbols `play.fill` / `pause.fill`, tooltip `Play (Space)` / `Pause (Space)`); time `0:12.4 / 1:30.0` (playhead / source duration, `TimelineTime`); flexible space; `Add Zoom` (tooltip `Add a zoom at the playhead (Z)`); `Add Caption` (tooltip `Add a caption at the playhead (C)`); `⋯` (tooltip `More`); `Export…` (accent, tooltip `Export a video or GIF (⌘E)`).
3. **Lanes** (ruler 20 pt, `Video` 52 pt filmstrip, `Zoom` 28 pt, `Captions` 36 pt; a 64 pt label column on the left with `Video`, `Zoom`, `Captions`), then the **status line** (18 pt), then the **inspector** (64 pt).

**Lanes.** Time runs left to right across the lanes' width (`TimelineLayout`); View ▸ Zoom In / Zoom Out / Zoom to Fit (⌘= ⌘− ⌘0, the shell's main-menu selectors) scale it ×1.5 / ÷1.5 / back to fit, with horizontal scrolling. The ruler shows ticks every 1, 5, 10, 30 or 60 s (the smallest step leaving ≥ 60 pt between labels), labelled `TimelineTime` without tenths. The filmstrip shows frames every 80 pt, generated off the main actor and cached. The trim is two accent-yellow handles 8 pt wide on the filmstrip; outside the trim every lane is dimmed (black 50 %). **Zoom blocks**: accent fill 35 %, 1 pt accent border, label `2×` (`1.25×`, `1.5×`, `2×`, `2.5×`; `2× · follow` when following). **Caption blocks**: white 12 % fill, its text in one line, cut with `…`; empty text shows `(empty)`. The selected block has a 2 pt white border. The playhead is a 1 pt white line through all lanes with a handle on the ruler.

**Status line:** the save-failure line while saves fail (L21: `Changes couldn't be saved. Check free disk space.`), else the captions line (§5.3), else the zoom note: without a timeline `No pointer activity was recorded, so nothing is zoomed automatically.`; with a timeline and an empty plan `No clicks to zoom on. Use Add Zoom to add one.` Otherwise empty.

**Inspector**, by selection:
- None: `Drag the yellow handles to trim. Click a zoom or a caption to edit it.`
- Zoom: label `Zoom`; a segmented control of `geometry.zoomChoices` (`1.5×` `2×` `2.5×`, or `1.25×` `1.5×`); checkbox `Follow the pointer`; its range `0:12.4 – 0:16.0`; hint `Drag the yellow frame in the preview to choose where it zooms.`; button `Delete`.
- Caption: a text field (placeholder `Caption text`, at most 84 characters, Return commits, no newlines), counter `<n>/84`, its range, button `Delete`.

**⋯ menu:** `Re-plan Zoom` (disabled without a timeline) · `Remove All Zooms` · separator · `Redo Captions` (disabled while preparing) · `Remove All Captions` · separator · `Reset Trim`.

**Keys** (when the caption field isn't editing): Space play/pause; ← / → one frame; ⇧← / ⇧→ one second; I / O set the trim start / end at the playhead; Z Add Zoom; C Add Caption; Delete or ⌫ delete the selection; Esc deselect; ⌘E Export…; ⌘Z / ⇧⌘Z through Edit ▸ Undo / Redo (the shell's main menu); Edit ▸ Delete deletes the selection.

**Mouse:** click or drag on the ruler or filmstrip moves the playhead (pausing playback); drag a trim handle; click a block to select it; drag its body to move it, within 6 pt of an edge to resize it; edges snap to the playhead, the trim and other blocks' edges within 6 pt; double-click an empty spot of the Zoom lane = Add Zoom there; of the Captions lane = Add Caption there. With a zoom selected and paused, drag the yellow frame in the preview (L10).

### 5.3 Captions preparation

`TimelineSession` calls `captions.prepare(CaptionRequest(movie:, capture:, duration:, timeline:, transcript: cached))` in a task with a generation number; the window's close cancels it. While it runs the status line shows the stage: `Reading the screen…` · `Downloading the English speech model… <n> %` (`Downloading the English speech model…` without a fraction) · `Transcribing… <n> %` · `Cleaning up captions… <n> %` (`<n>` = whole percent). On the result, if the generation still matches and the window is open:
- The transcript, when present, is cached (`Transcripts/<id>.transcript.json`; a failed write is only logged, L21; dropped if the capture was deleted, L16).
- `!captionsEdited`: captions, `captionOrigin` replaced (L8: also in every undo and redo snapshot); the status line shows `result.message` (contracts N20, L32: the notice, plus `Sent to Claude: transcript text and matching on-screen words.` after any send). The line lasts for this window session only (L25).
- `captionsEdited`: nothing replaced; status `Captions were ready, but you had already edited yours. Use ⋯ → Redo Captions to replace them.`

**Redo Captions** runs the same with the cached transcript (or none), and on its result replaces the captions whatever `captionsEdited` says, sets it false, and records one undo step.

### 5.4 Editing (`TimelineEditor`, portable)

Every operation takes the document and returns it normalised (contracts N4); the session pushes one undo step per committed operation (L4). Drags show live and commit once at mouse-up.

| Operation | Rule |
|---|---|
| Trim start / end | start ∈ [0, end − 0.1], end ∈ [start + 0.1, duration]. I / O at the playhead follow the same clamps. Reset Trim = the whole source. |
| Move a zoom | keeps its length; stops against its neighbours and [0, duration]. |
| Resize a zoom | start edge ∈ [previous end, end − 1], end edge ∈ [start + 1, next start or duration]. |
| Scale, follow, focus | scale from `zoomChoices`; focus clamped into the area. |
| Add Zoom at `t` | `motion.zoomSegment(at:in:timeline:)`; nil → system beep, nothing else. The new segment is selected. |
| Any change to a zoom | sets `isAutomatic` false. |
| Re-plan Zoom | removes every automatic segment, adds the new plan's segments that don't overlap a user segment. One step. |
| Remove All Zooms / Captions | one step each. |
| Move / resize a caption | as zooms, with a 0.3 s minimum and its caption neighbours. |
| Caption text | committed on Return or when the field ends editing; whitespace normalised. |
| Add Caption at `t` | range [t, t + 2], ended at the next cue's start; inside a cue or less than 0.3 s free → beep. Kind `manual`, text empty, selected, the field focused. |
| Deselecting an empty caption | deletes it; together with its Add it leaves no undo step, and `captionsEdited` returns to its value before the Add (L19). |
| Delete | removes the selection. |
| Any caption change | sets `captionsEdited` true. |

The preview's composer is rebuilt off the main actor after each committed change, at most 10 times a second during a drag, and at most 10 times a second when the preview view's pixel size changes (resize, a backing-scale change, L22): `motion.composer(ComposerRequest(edit:, timeline:, outputSize: previewSize(viewPixels, geometry.pixelSize), burnCaptions: true, measurer: measurer, captionScaleHeight: geometry.pixelSize.height))` (the session's ports, L18; the MP4 caption size, L31), then the window's `update` closure (`PreviewComposition.update`); only the newest build is applied (generation check). With a zoom selected and paused, the composer is built from the document without zooms and the yellow frame is drawn over the preview (L10).

**Playback** plays from the playhead, or from the trim start if the playhead is outside the trim, and stops at the trim end.

### 5.5 Exporting

**Export…** (⌘E) opens a sheet `Export`:
- `Format`: segmented `MP4` | `GIF`.
- MP4: `Captions`: segmented `Off` | `Burned in` | `.srt file`; selected: the saved `timeline.captionExport`, `Burned in` until you choose another (contracts B7, L23).
- GIF: `Width`: `480 px` | `720 px` | `Original`; `Frame rate`: `10 fps` | `15 fps` | `24 fps`; checkbox `Burn in captions`.
- With no non-empty cue inside the trim, the caption controls show `Off` and an unchecked `Burn in captions`, disabled, with the note `No captions yet.`; that export runs as `.mp4(captions: .off)` or a GIF without burn-in, writes no `.srt`, and leaves the saved choices unchanged (L24).
- Summary line: MP4 `<w> × <h> · <duration>`; GIF `<w> × <h> · <fps> fps · <duration>` (`GifPlan.budgetedSize(GifPlan.outputSize(…))`), `<duration>` = `MediaTime.text(seconds: trim.duration)`.
- Buttons `Cancel` and `Export` (default). Choices are saved on Export (L11), except caption choices the sheet showed disabled (L24).

On Export the sheet shows a progress bar, `Exporting… <n> %` and `Cancel`. The session: creates `CaptureFolders.temp/Export-<uuid>/`; stem (`ExportNaming`): MP4 `<source stem> (edited)` (no second ` (edited)` if the stem already ends with it), GIF `<source stem>`; runs `exporter.export(ExportJob(…, composer: { size in motion.composer(ComposerRequest(edit: snapshot, timeline:, outputSize: size, burnCaptions: <choice>, measurer: measurer)) }, subtitles: sidecar ? motion.subtitles(snapshot) : nil))` (no `captionScaleHeight`: captions size to the export's own height, L31) on the document as it was at Export; then delivers (§5.6); then removes the work folder. Cancel → task cancelled, the sheet closes, nothing delivered.

Failures: an `ExportError` other than `cancelled` → the sheet closes and an alert on the window: `Couldn't export` / `<errorDescription>` / `OK`.

Closing the window during an export: alert `Stop the export?` / `The export in progress will be cancelled.` / `Stop Export`, `Keep Exporting` (default). Quitting: the same alert from the termination gate's `addAsk`, app-modal; `Keep Exporting` cancels the quit.

### 5.6 Delivery (`TimelineDelivery`, portable)

As Wave 1's `RecordingDelivery`, in order, file work off the main actor:
1. `CaptureFileWriter.move(output.file, into: folder, named: output.file.lastPathComponent, identity: .new(id), attributesFrom: source)` (contracts A7, L17: the source recording's preserved attributes, a new identity), `folder` = the save folder if `OutputSettings.saveToFolder`, else the temp folder; a missing, unwritable or full-of-names save folder → the temp folder and `OutputStrings` `Couldn't save to folder` notice. The temp folder refusing too → alert `Couldn't export` / the writer error's description.
2. Sidecar (L6): `<final stem>.srt` beside it (an existing file of that name is removed first).
3. Clipboard: the file reference, if `OutputSettings.copyToClipboard`.
4. Decoration: `mediaBadge("▶ " + MediaTime.text(seconds: duration))` for an MP4, `mediaBadge("GIF")` for a GIF (`from: "timeline"`).
5. `created` with `CaptureItem(id:, fileURL:, isSaved:, kind: .recording | .gif, createdAt: now, pixelsPerPoint: source × output width ÷ source width, duration:)`, `preview: output.preview`, origin `timeline`.

### 5.7 Files and identity (`EditStore`)

- `<Application Support>/dev.msenechal.bugeye/Edits/<id>.edit.json` (`RecordingEdit`, JSON, sorted keys) and `Transcripts/<id>.transcript.json` (`SpeechTranscript`). Written to `.<name>.tmp` in the same folder, then `rename(2)` (not a capture file; no `.atomic`, per the guards). Off the main actor, serialised per capture.
- Subscribes to the bus: `moved` / `saved` update an open window's URL and title; `deleted` of a `.recording` first marks the capture deleted in the store (pending and later writes for it, the close's save included, are dropped, L16), then closes its window (cancelling its preparation and export, `editingEnded` and `closed()` once, L15), cancels a Quick Access GIF export of it (§5.9), and deletes both files (L13).
- Write failures (L21): an edit save that fails is kept pending and retried at the next change and at close; the status line shows `Changes couldn't be saved. Check free disk space.` from the first failure until a save succeeds; a transcript write failure is logged `save failed: <errno>` and not retried.
- Quit: `addFinish` flushes pending saves.
- Install: `Export-*` folders in `CaptureFolders.temp` whose modification date is over 24 h old are removed, off the main actor (L26).

### 5.8 Debug commands and logging

Debug builds, through `context.debugCommands` (L27: handlers are synchronous, so long work answers `started` and reports through `timeline.state` / `timeline.lastExport`; file names may contain spaces):
- `timeline.open <file name | last>` → `started` or `error: no such recording`; a load failure then shows in `timeline.state` as `{"file":…,"error":"<reason>"}`.
- `timeline.state` → `[{"file":…,"trim":[s,e],"zooms":n,"automaticZooms":n,"captions":n,"origin":…,"notice":…,"preparing":bool,"exporting":fraction|null,"saveFailed":bool}]` (`notice` = the status line's caption text).
- `timeline.set <file name> <RecordingEdit JSON>`: the file name is everything before the first ` {`; replaces the document (one undo step); `ok` or `error: <reason>`.
- `timeline.export <file name> <mode>`: the mode is the last word, one of `mp4-off | mp4-burn | mp4-srt | gif-<480|720|original>-<10|15|24>[-captions]`; → `started` or `error: <reason>`.
- `timeline.exportGif <file name | last>`: runs Quick Access `Export GIF…` (§5.9) on that recording → `started` or `error: no such recording`.
- `timeline.lastExport` → `running`, the delivered file name, or `error: <description>` (the last export from a window or from §5.9).

Logging goes through the injected `log` closure (L29) to Logger category `timeline`: `open <file name> timeline=<bool> zooms=<n>` · `captions <origin> <n> cues` · `captions discarded (edited)` · `export <format> started` · `quick gif started <file name>` · `delivered <file name>` · `export failed: <error case>` · `save failed: <errno>` · `closed <file name>`. Never logged: caption text.

### 5.9 Quick Access `Export GIF…` (`QuickGifExport`, `GifExportPanel`; contracts B8, N33, L20)

- **Registration:** `TimelineModule.quickAccessActions()` returns `timeline.edit` and `QuickAccessActionSpec(id: "timeline.exportGif", title: "Export GIF…", order: 850, placement: .menu, kinds: [.recording])`. Its handler's `state` is `.disabled` while a Quick Access GIF export of that capture runs, else `.enabled`.
- **Perform** (`QuickGifExport`, portable, the session's ports: `MovieInfo`, the store, `MotionEngine`, `MediaExporting`, delivery, settings, `log`): off the main actor, load the recording as §5.1 step 2 (a failure → app-modal alert, Bugeye activated: `Couldn't open this recording` / `It may have been moved, deleted or damaged.` / `OK`). The document: the open window's current document if its window is open, else the stored `Edits/<id>.edit.json` (`normalized()`), else a new one with `zoom = motion.zoomPlan(…)` (empty without a timeline) and no captions (captions are made only in the window, B6). Its trim is set to the whole source for this export only; nothing is written to `Edits/`.
- **Job:** format `.gif(width: recording.gifWidth, fps: recording.gifFps, burnCaptions: timeline.gifCaptions && the document has a non-empty cue)`, a new `Export-<uuid>` work folder, stem `<source stem>` (`ExportNaming`), the composer closure as §5.5's. Delivery as §5.6 (the source's attributes, L17; `mediaBadge("GIF")`, `created`, origin `timeline`), then the work folder is removed.
- **Panel** (`GifExportPanel`, a non-activating floating `NSPanel` in NightChrome, as `design/04` §1.8's, without the pickers): title `Export GIF — <file name>`; summary `<w> × <h> · <fps> fps · <duration>` (as the sheet's); a progress bar and `Exporting… <n> %`; button `Cancel`. It stays visible when you switch apps and closes itself when the GIF is delivered. `Cancel` or closing it cancels the export: no file, nothing on the clipboard.
- **Failures:** an `ExportError` other than `cancelled` closes the panel and shows the window's GIF failure alert, app-modal (Bugeye activated): `Couldn't export` / `<errorDescription>` / `OK`. A delivery failure as §5.6.
- **Lifetime:** `deleted` of the source cancels it and closes the panel. Quitting while it runs: the termination gate's `addAsk` shows `Stop the export?` / `The export in progress will be cancelled.` / `Stop Export`, `Keep Exporting` (default; cancels the quit): one termination participant for every running timeline export, window or Quick Access, so you see one alert. A window export of the same capture may run at the same time (each has its own work folder).

## 6. Architecture

| Target | Content |
|---|---|
| `RecordingCore` (`Timeline/`, portable) | `TimelineModule` (id `timeline`, the `timeline.edit` spec), `TimelineStrings`, `TimelineSettings`, `TimelineTime` (`m:ss.t`, `h:mm:ss.t` from an hour, truncating), `TimelineEditor`, `UndoStack`, `TimelineLayout` (time ↔ x, ticks, hit testing, snapping), `ExportNaming`, `EditStore`, `TimelineDelivery`, `TimelineSession` (`@MainActor`; ports: `MotionEngine`, `CaptionPreparing`, `MediaExporting`, a `MovieInfo` port for step 2's asset facts, `measurer: any TextMeasuring` and `previewSize: (viewPixels: Size2D, source: Size2D) -> Size2D` (L18), the store, the bus, `DocumentWindows`, writer, clipboard, notifier, decorations, settings, `log` (L29), a `now` clock); `QuickGifExport` (§5.9, the same ports minus captions and the preview's) |
| `BugeyeApp` (`Timeline/`) | The window code reaches export's `PreviewComposition` only through three closures it is built with (`makePlayerItem`, `update`, `renderSize`), so it compiles and is tested before export's PRs land; the wiring passes the real ones. `TimelineWindows` (one controller per capture), `TimelineWindowController`, `PreviewView` (`AVPlayerLayer` + the yellow-frame overlay), `LanesView` (AppKit drawing from `TimelineLayout`), `InspectorView`, `ExportSheet` (SwiftUI), `GifExportPanel` (§5.9), `FilmstripLoader`, `AssetMovieInfo` (the `MovieInfo` adapter), `DebugTimelineCommands.swift` |
| `BugeyeApp` (`Wiring/TimelineWiring.swift`) | `modules = [TimelineModule()]`; `install(context, captions:)` builds `TimelineWindows` and `QuickGifExport` with `Motion()`, `captions`, `MediaExporter()`, `PreviewComposition`, `CoreTextMeasurer()`, `PreviewComposition.renderSize` and a `timeline` Logger closure; registers both Quick Access handlers (`timeline.edit`: enabled for `.recording`; `timeline.exportGif`: §5.9), `onOpen(.recording)`, the termination participants, the store's bus subscription, the debug commands; removes stale `Export-*` folders (L26); retains them. Nothing shown at install. |

Main thread: windows, the session's state, the bus. Asset loading, timeline and document reads and writes, composer builds, filmstrip frames, exports and delivery file work run off it.

## 7. Testing

- **Linux:** `TimelineEditor`, one test per §5.4 row and its clamps; `UndoStack` (limit, drag = one step, add + empty delete = none and `captionsEdited` restored (L19), L8's snapshot rewrite); `TimelineLayout` (time ↔ x at fit and zoomed, tick steps, hit testing of edges vs bodies, snapping); `TimelineTime`; `ExportNaming` (both formats, existing ` (edited)`); `EditStore` (round trip, unknown version ignored, temp-then-rename leaves no temp file, deletion on `deleted`, serialised writes; an edit then `deleted` within 1 s: after 2 s neither file exists, and a transcript write finishing after `deleted` leaves no file (L16); a failing write retried at the next change and at close, with the status line until success (L21); stale `Export-*` folders removed, fresh ones kept (L26)); `TimelineDelivery` (every step and the folder fallbacks, the `.srt` beside the delivered name, the badge text, `created` fields, `attributesFrom` = the source (L17); a writer failure path); `TimelineSession` with fakes (`FakeTextMeasurer`, a fixed `previewSize`): open (new, stored, unreadable, timeline missing → note; `opened()` then `editingStarted`, and `editingEnded` then `closed()` exactly once on every close path, L15), preparation (stages to status strings, `result.message` with and without the Sent line (L32), result applied, discarded after an edit, applied after an Add Caption removed empty (L19), cancelled at close, Redo Captions), the preview composer (`captionScaleHeight` = the source height (L31); rebuilt on a pixel-size change, throttled, L22), export flow (sheet choices saved; the MP4 caption control defaults to `Burned in` with captions and shows `Off`, disabled, without, exporting `off` and leaving the saved choice (B7, L23, L24); every cue outside the trim behaves as none; progress, cancel, error alert, close and quit while exporting), `moved` / `deleted` during work, a late composer build discarded; `QuickGifExport` (§5.9: stored document → its zooms and captions with the trim ignored; open window → its current document; no document → the plan and no captions; the remembered GIF choices; disabled state while running; cancel; `ExportError` → the alert strings; `deleted` cancels; nothing written to `Edits/`); `TimelineSettings` defaults (`timeline.captionExport` = `burnedIn`); every string in §5 character for character.
- **macOS CI:** the window's layout at the minimum size (nothing negative, `design/11` §6); keys reach the session (Space, arrows, I/O, Z, C, Delete, Esc, ⌘E) and the caption field swallows them while editing; Edit ▸ Undo/Redo and View ▸ Zoom In/Out/Fit reach the window through the responder chain; the sheet's controls and disabled states; the yellow frame drag sets the focus; `TimelineWiring` with `AppContext.testing` registers both Quick Access actions (`timeline.edit` primary, `timeline.exportGif` in ⋯ at 850) and the opener and shows nothing; the GIF panel's progress and Cancel; a full open → edit → export → `created` run with `FakeCaptionPreparer`, `FakeMediaExporter` and `FakeMotionEngine` (the delivered file carries the source's preserved attributes, L17). In the wiring PR only (L28): the same run with the real `Motion()` and `MediaExporter()` on export's synthetic movie behind its `EncoderProbe`.
- **Mac batch** (§9 item 4).

## 8. Uses of the other epics at wiring time

The wiring PR is the first place the four epics run together; it merges only after the captions wiring PR, motion's last PR and export's last PR are on `main` with `main` green (contracts §9, N15).

## 9. Done when

1. The contracts PR has merged; §3's names checked. Branches `feat/wave2-timeline-<slice>`; ledger `docs/ledgers/wave-2-timeline.md`; merging and order: contracts §9 (the wiring PR is second, rebased on a green `main`).
2. Every PR ready with green `linux` and `macos` and a `claude-review`; pushes batched.
3. Final review Critical and Important findings fixed, each with a test that failed first.
4. **Mac batch** (`needs-mac-check` on the wiring PR), on the wiring PR rebased on `main`, driven by the fixture app and the debug channel: first export's `EncoderProbe`-gated tests in full with `BUGEYE_REQUIRE_ENCODER=1` (contracts N24) and its two speed bars (export X6), then:
   1. A 30 s area recording of the fixture app on the Retina display, mic on, reading a short script while clicking `Play Click` and the fixture's buttons; `timeline.open last`: zooms planned around the click groups (`automaticZooms` ≥ 1); captions arrive with origin `onDevice`.
   2. `timeline.export` in `mp4-off`, `mp4-burn`, `mp4-srt`: each delivered with ` (edited)` names and ` (2)` for the repeats, durations equal to the trim ± one frame, the `.srt` beside the third with the same stem; in the burned one, Vision reads a caption's words in a frame where that cue is active and none in a frame before the first cue; zoom visible (the frame at a segment's middle shows the clicked button larger than at 0 s).
   3. `gif-480-15` and `gif-original-10`: sizes, frame counts, delays, infinite loop; opens in Safari.
   4. The same gestures recorded on the 1× external display: automatic scales 1.5×.
   5. An HEVC recording exports HEVC.
   6. Quick Access Delete on the source while its window is open: the window closes and `Edits/<id>.edit.json` is gone; the same within 1 s of an edit: after 2 s neither file exists (L16).
   7. Close and reopen: the document (a moved zoom, an edited caption, a trim) is restored.
   8. While the window is open, the recording's Quick Access thumbnail doesn't auto-dismiss; after closing, it does (L15).
   9. `timeline.exportGif` on the item 1 recording (its document trimmed): a `.gif` of the whole source at the remembered width and fps, ` (2)` on a repeat, the source's `dev.msenechal.bugeye.*` attributes on it with a new identity (`xattr -l`), the same on an MP4 export (L17); on a fresh recording never opened: the automatic zooms are visible, there are no captions and `Edits/` has no file for it. (The failure alerts are tested in CI with `FakeMediaExporter`.)
5. **Manual pass**, `docs/checklists/wave-2-timeline.md` (`design/11` §5 format): Before you start (Apple Intelligence on; record three real 1–3 minute demos of your own work, speaking) · How to check (`ls ~/Library/Application\ Support/dev.msenechal.bugeye/Edits`, the `timeline`, `captions` and `export` log categories) · A. Opening: Edit, double-click, Open Last Capture, a second Edit · B. Preview and transport: play, pause, keys, playing stops at the trim · C. Trim: handles, I/O, Reset Trim · **D. Zoom with no edits: export each of the three demos as-is and say whether the zoom looks good (B1); note any moment that zooms too much, too often or in the wrong place** · E. Zoom editing: drag, resize, delete, Add Zoom, scale, follow, the yellow frame, Re-plan Zoom · F. Captions: arrival, notices, edit text, retime, add, delete, empty removed, Redo Captions; with Claude (Captions pane) on one demo · G. Export: every format and caption mode (MP4 opens on `Burned in` with captions, on a disabled `Off` without), Cancel, close and quit during an export, Quick Access thumbnails and names; Quick Access ⋯ → `Export GIF…` on an opened and a never-opened recording: the panel, its progress and Cancel, quitting during it, the GIF's size and zoom · H. Undo and redo across everything · I. A file saved by Quick Access while open; a file deleted while open · J. The 1× display.
6. You say "all good"; the wiring PR merges second, after the captions wiring PR, motion's last PR and export's last PR (contracts §9), its description ending with a `CLAUDE.md changes` block. Zoom or caption tuning found in D and F goes to motion as `feat/wave2-motion-tuning` (motion §8).
