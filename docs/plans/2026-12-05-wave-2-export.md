# Wave 2 Export: implementation plan

**Goal:** implement the export epic (`docs/specs/2026-12-05-wave-2-export.md`) on top of the merged Wave 2 contracts (`docs/specs/2026-12-05-wave-2-contracts.md`): `ExportBudget` (portable), the custom compositor, the preview composition, and `MediaExporter` (MP4 with each caption mode, GIF), with the spec's §7 tests.

**Spec:** `docs/specs/2026-12-05-wave-2-export.md` · **Contracts:** §4.1, §4.2, §4.5, N8, N15, N17, N21, N24, N29, A7 · **Ledger:** `docs/ledgers/wave-2-export.md`

**Branches and PRs (contracts §9, N15).** Three PRs to `main`, merged one at a time, each only while `main` is green:

| PR | Branch | Content |
|---|---|---|
| 1 | `feat/wave2-export-core` | this plan, the ledger, `ExportBudget` and its Linux tests |
| 2 | `feat/wave2-export-compositor` | `FrameSourceImages`, `ComposerInstruction`, `FrameCompositor`, `CompositionBuilder`, `PreviewComposition`, `ExportLog`; test support (`SyntheticMovie`, `EncoderProbe`, test composers); preview, colour and compositor tests |
| 3 | `feat/wave2-export-exporter` | `MediaExporter` (MP4, sidecar, GIF, errors), its tests and the X6 speed bars. **Export's last PR** (spec §8 item 4); it must land before the timeline's wiring PR |

PR 2 is cut from PR 1's branch and PR 3 from PR 2's; each is opened as a draft and rebased (merge of `main`, no force push) once its predecessor merges.

**Commit trailers:** the session's `Co-Authored-By` and `Claude-Session` lines. **Draft PRs** are opened at the first push of each branch; `make test-core lint guards` is the check while a PR is a draft.

## Facts

- `AVVideoCompositing` / `AVVideoCompositionInstructionProtocol` (AVFoundation, macOS 10.9+): a custom compositor gets `AVAsynchronousVideoCompositionRequest`s on an arbitrary thread; it must call exactly one of `finish(withComposedVideoFrame:)`, `finish(with:)`, `finishCancelledRequest()` per request. `cancelAllPendingVideoCompositionRequests` is optional. https://developer.apple.com/documentation/avfoundation/avvideocompositing
- `AVAssetExportSession.export(to:as:isolation:)` and `states(updateInterval:)` (macOS 15+): cancelling the calling task cancels the export. https://developer.apple.com/documentation/avfoundation/avassetexportsession/export(to:as:isolation:)
- `AVAssetImageGenerator.images(for:)` (macOS 13+): an async sequence of results in request order; `image` and `actualTime` throw per element.
- `VTCreateCGImageFromCVPixelBuffer` (VideoToolbox): a `CGImage` over a 32BGRA buffer.
- Hosted `macos` runner: `xcode-27` image (Apple Silicon VM). HEVC hardware encode may be absent (spec X9); `EncoderProbe` decides.
- `MotionCore` is empty on `main` (motion's last PR hasn't landed), so the export's tests use their own test composers (contracts N8: the composer is a display list; the exporter never looks inside it).
- Wave 1 lessons (`MovieConverter`, PR #35): never cancel an `AVAssetReader`/`AVAssetWriter` while a pump may be inside it; validate every sample buffer before `append` (the input raises Objective-C exceptions). The exporter uses neither reader nor writer; `SyntheticMovie` and `EncoderProbe` (tests) do, single-threaded, appending only buffers they made from the input's own pool or a format description they created, and only when `isReadyForMoreMediaData`.

## Plan rulings

- **P1** Three PRs as above. The first is small and Linux-only so the plan and ledger are on `main` early.
- **P2** macOS code can't compile on Linux. Its tasks are marked "Not compiled here"; the compile loop is a manual `macos` `workflow_dispatch` run on the branch (no review, no PR noise), then the PR is marked ready for the real CI. The code in this plan names the shapes; the executing session writes it in the repository and lets the `macos` job be the compiler (as the contracts plan did, its ledger's first ruling). (cost if wrong: low; more CI round trips.)
- **P3** `ExportBudget.previewSize` gives 2 × 2 for an empty or broken view and `.zero` for an empty source; `hasSpace` treats unknown free space (`freeBytes` returned nil) as enough. (cost if wrong: low; a volume that can't be asked can still fill up, and AVFoundation then fails with `encoderFailed`.)
- **P4** The exporter reads `job.edit.normalized()`, so a job with a broken trim exports what the window would show. (cost if wrong: none.)
- **P5** The deadline (X7) is an instant on the injected clock, checked between phases and on every progress tick or GIF frame, plus a watchdog that sleeps on the clock until it and cancels the work. The test clock (`JumpingClock`) moves an hour forward on every `now`, so the "past the deadline" test is deterministic. (cost if wrong: low.)
- **P6** `ComposerInstruction` carries an optional test observer (`@Sendable (FrameCompositor.Event) -> Void`, nil in the app) told `started`, `finished`, `failed`, `cancelled` per request; the compositor test asserts every started request ended. (cost if wrong: none; one nil closure per instruction.)
- **P7** The X6 speed bars run on every `macos` run where `EncoderProbe` passes: they measure and print `X6 preview frame: <ms> ms` and `X6 export: <s> s`; they assert the bars only with `BUGEYE_REQUIRE_ENCODER=1` (the timeline's Mac batch), because a hosted VM's speed says nothing about the user's Mac. The burned captions in the export bar are a test composer's two-line caption band of text runs, since `Motion` isn't on `main`. The runner's numbers are ledgered. (cost if wrong: low; the Mac batch still asserts.)
- **P8** The composition is an `AVMutableVideoComposition` (the configuration API of the macOS 26 SDK is newer than any code here). Deprecation warnings are accepted if the SDK has them; nothing builds with warnings as errors. (cost if wrong: low.)
- **P9** A GIF frame that can't be decoded draws the previous decoded source frame at its own time (so a zoom keeps moving); before any decoded frame, the composer's list draws over black with no image. (cost if wrong: low.)
- **P10** `FrameCompositor.compose(source:list:into:)` is a static function (the per-frame work: wrap, clear, execute) that the request path and the speed bar both call. (cost if wrong: none.)
- **P11** The output of an MP4 export is the source's pixel size as the video track reports it (`naturalSize`); an odd size is passed through (Wave 1 recordings are even). (cost if wrong: low.)

## Steps only the user can do

None before PR 3. The X6 bars and `BUGEYE_REQUIRE_ENCODER=1` run in the timeline's Mac batch (spec §7, §8 item 5); misses go in this ledger and a `feat/wave2-export-<slug>` PR.

## Tasks

### Task 1: plan and ledger (PR 1)

Files: this plan, `docs/ledgers/wave-2-export.md`. Commit: `Wave 2 export: plan and ledger`.

### Task 2: `ExportBudget` (PR 1)

Files: `Sources/Core/RecordingCore/Export/ExportBudget.swift`, `Tests/RecordingCoreTests/Export/ExportBudgetTests.swift`.

Step 1, the tests (12): MP4 estimate (half trim, whole, clamped share, unknown duration), GIF estimate (480 × 270 × 30 = 101 166 400 bytes), `hasSpace` (equal, one short, unknown), deadline (120, 120, 240, broken), preview size (fit by height, fit by width, never larger, even with an odd source, aspect within a pixel over a sweep, empty view, empty source, tiny view).
Step 2: `swift test --filter 'RecordingCoreTests.ExportBudgetTests'` fails: `cannot find 'ExportBudget' in scope`.
Step 3: `ExportBudget` with `marginBytes`, `minimumDeadline`, `mp4Bytes(sourceBytes:trim:duration:)`, `gifBytes(size:frames:)`, `hasSpace(needed:free:)`, `deadline(outputDuration:)`, `previewSize(viewPixels:source:)` (the code is in the repository at this task's commit).
Step 4: the filter passes; `make test-core lint guards`.
Step 5: `ExportBudget: disk estimates, deadline and preview size (export X5, X7)`.

### Task 3: test support (PR 2, not compiled here)

Files: `Tests/BugeyeAppTests/Export/SyntheticMovie.swift`, `EncoderProbe.swift`, `TestComposers.swift`, `FrameSampling.swift`.

- `SyntheticMovie.write(to:size:duration:fps:codec:content:tone:)`: `AVAssetWriter`, 32BGRA adaptor, BT.709 colour properties, `content` `.quadrants` (red, green, blue, yellow; a bottom bar of 8 cells, the frame index in binary, MSB first, white = 1) or `.solid(grey)`; with `tone`, a 1 kHz 16-bit mono 48 kHz sine as an AAC track, appended in time order with the video. Appends only when ready (bounded wait), only buffers from the adaptor's pool or `CMAudioSampleBufferCreateReadyWithPacketDescriptions` on its own format.
- `EncoderProbe`: encodes two 64 × 64 frames with H.264 and with HEVC once per process; `shouldRun(_ codec)` is `ProbeOverride.encoder.shouldRun { probe }`; the reason strings `Not run: this Mac can't encode H.264 here (hosted runners may lack it). Runs in the Mac batch.` and the same with `HEVC`.
- Test composers: `ZoomTopLeftComposer` (2× on the top-left quadrant for 1 ≤ t < 2), `SolidComposer(color)`, `CaptionBandComposer` (frame plus a two-line caption band of text runs, for X6).
- Frame sampling: decode a movie's frame at a time with `AVAssetImageGenerator` (zero tolerance) into an sRGB RGBA8 `PixelBuffer`; read a pixel; read the counter bar.

### Task 4: `FrameSourceImages`, `FrameCompositor.compose` (PR 2, not compiled here)

`FrameSourceImages.colorSpace` (`itur_709`), `cgImage(_ CVPixelBuffer) -> CGImage?` (`VTCreateCGImageFromCVPixelBuffer`, re-tagged `itur_709`), `withContext(_ CVPixelBuffer, body)` (locks the base address, `CGContext` premultiplied first, 32-bit little endian, `itur_709`, `.high`). `FrameCompositor.compose(source:list:into:) -> Bool` clears to black and runs `DisplayListExecutor(images: { $0 == FrameImage.id ? source : nil })`. Tests: a mid-grey BGRA buffer composed with `FakeFrameComposer` into a BGRA buffer keeps every channel within 2 levels; a 2× zoom list samples the top-left colour edge to edge.

### Task 5: compositor and composition (PR 2, not compiled here)

`ComposerInstruction` (§5.1 values, `composer`, `sourceTrackID`, `observer`), `FrameCompositor` (`AVVideoCompositing`, 32BGRA attributes, one serial queue, generation counter for `cancelAllPendingVideoCompositionRequests`), `CompositionBuilder.videoComposition(asset:composer:observer:)` (frame duration from the nominal frame rate, 30 when unknown; render size `composer.outputSize`; BT.709 primaries, transfer, matrix; no video track → `sourceUnreadable`), `ExportLog` (`Logger`, category `export`; the §5.5 lines; `preview frame <ms> ms` every 300th frame in debug builds).

### Task 6: `PreviewComposition` (PR 2, not compiled here)

`playerItem(source:composer:)`, `update(_:composer:)`, `renderSize(viewPixels:source:)` = `ExportBudget.previewSize`. Tests (behind `EncoderProbe` H.264, since they need a synthetic movie): a red composer's frame at 1 s through `AVPlayerItemVideoOutput` is red; `update` with green gives green at 1 s on the same item; a text file → `sourceUnreadable`; `renderSize` forwards.

### Task 7: MP4 export (PR 3, not compiled here)

`MediaExporter(freeBytes:clock:)`, `volumeFreeBytes`. §5.3 steps 1–7, P4, P5, X7, X8. Tests (behind `EncoderProbe`): the zoom test, the trim test, HEVC in → HEVC out, the sidecar, an audio track carried, the four errors, the compositor invariant under cancellation, the grey round trip through the exporter.

### Task 8: GIF export (PR 3, not compiled here)

§5.4 with P9. Tests: `w480` at 15 fps over a 2 s trim → 30 frames, 480 × 270, delays from `GifPlan`, loop count 0; `original` → 640 × 360; 400 × 300 at `w720` stays; free space 10 MB → `notEnoughSpace`, nothing written; cancellation → `cancelled`, empty folder.

### Task 9: X6 speed bars (PR 3, not compiled here)

`ExportSpeedTests`: 2560 × 1440 BGRA frame composed into 1280 × 720 through `FrameCompositor.compose` with a 2× zoom list, median of 60 frames after 5 warm-up frames; a 60 s 2560 × 1440 H.264 synthetic movie exported with `CaptionBandComposer` zooming. Print both; assert ≤ 15 ms and ≤ 60 s only with `BUGEYE_REQUIRE_ENCODER=1` (P7).

## Review Focus

- Every `AVAsynchronousVideoCompositionRequest` is finished exactly once, including when `cancelAllPendingVideoCompositionRequests` races the queue and when the instruction or source frame is missing.
- Nothing in the exporter or compositor touches the main actor; `PreviewComposition` builds the composition off it.
- Cancellation and the deadline remove every partial file (`.mp4`, `.srt`, `.gif`) and map to `cancelled` / `timedOut`, never `encoderFailed`.
- Colour: no conversion between the source `CGImage` and the output context (both `itur_709`); the composition carries BT.709 tags.
- `SyntheticMovie` and `EncoderProbe` append only ready inputs and valid buffers (Wave 1's crash class).
- No paths or caption text in logs beyond file names (§5.5).
