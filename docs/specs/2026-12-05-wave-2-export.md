# Wave 2: Export and preview

**Status:** approved 5 Dec 2026 (after the Wave 2 spec review and decisions B5–B8; user confirmed the automatic-zoom quick GIF, remembered export choice and disclosure-first "Sent to Claude") · **Date:** 5 December 2026 · **Process:** spec (this) → plan → execution → final review → fix pass (its Mac checks run in the timeline's batch)

This epic draws the motion core's frames onto real video. One custom AVFoundation compositor runs every frame of a recording through `FrameComposing.displayList(at:)` and the Editor's display-list executor, for the timeline window's live preview and for the trimmed MP4 export; the GIF encoder draws the same lists frame by frame, for the window's GIF export and for Quick Access ⋯ → `Export GIF…` (contracts B8). It implements the contract's `MediaExporting` (`docs/specs/2026-12-05-wave-2-contracts.md` §4.5) as `MediaExporter`, and provides `PreviewComposition` for the window. It has no window, no settings and no wiring: the timeline's wiring installs it.

## 1. Decisions

| # | Decision |
|---|---|
| B1 | Zoom segments are previewed and baked in on export. |
| B4 | Export MP4 (captions off / burned in / `.srt` sidecar) or GIF; trim the ends. |
| B7 | The MP4 captions option defaults to `Burned in` when the recording has captions (the timeline's sheet; no change here). |
| B8 | Quick Access `Export GIF…` exports the whole recording with the window's GIF settings; the timeline owns it and calls this epic's `MediaExporter` with an ordinary GIF job (X13). |

Rulings (cost if wrong in brackets):

| # | Ruling | Why |
|---|---|---|
| X1 | **One compositor for preview and MP4:** `FrameCompositor`, an `AVVideoCompositing` class whose instruction carries the `FrameComposing`; it wraps each source frame as a `CGImage`, draws the frame's display list with `DisplayListExecutor` into the output pixel buffer, and finishes the request. | Contracts N8; what you preview is what you export. [Medium: per-frame Core Graphics; X6 sets the bar and the fallback.] |
| X2 | **MP4 export always re-encodes** through `AVAssetExportSession` with the custom video composition and `timeRange` = the trim (timescale 600): `AVAssetExportPresetHEVCHighestQuality` when the source video is HEVC, else `AVAssetExportPresetHighestQuality`, file type `.mp4`. Output size = the source's pixel size. Audio tracks are carried as the source has them (one mixed track for a normal recording; a `.mov` fallback keeps its separate tracks). | Frame-accurate cuts need a re-encode (`design/04` §2.13); zoom and burn-in need one anyway. [Low] |
| X3 | **Colour:** the composition is tagged BT.709 (primaries, transfer, matrix), source and output buffers are 32BGRA, and both the source `CGImage` and the output `CGContext` use `CGColorSpace.itur_709`, so Core Graphics converts nothing. | Wave 1 tags recordings BT.709; a silent conversion would shift colours (`design/04` §3). [Low] |
| X4 | **GIF frames are composed directly**, not through `AVVideoComposition`: `AVAssetImageGenerator` decodes source frames at their full size, the composer draws each into an RGBA8 sRGB context of the GIF's size, and ImageIO's `CGImageDestination` writes them with spread centisecond delays and an infinite loop (`design/04` §2.14). The 150 M-pixel budget stays. | Proven in the first build; avoids relying on custom compositors inside the image generator. [Medium: long GIFs still shrink (`design/04` §4); a streaming core encoder is a later epic.] |
| X5 | **The preview renders at the view's size**, at most the source's size: `PreviewComposition` takes a `renderSize`, and the window builds the composer for it. An edit replaces the player item's `videoComposition` (same item, same playhead). | Drawing a 5K frame into a 5K buffer 30 times a second for a 1000-pixel view is waste. [Low] |
| X6 | **Speed bars** on your Mac, checked in the timeline's Mac batch: a 2560 × 1440 frame composed into a 1280 × 720 preview in ≤ 15 ms; a 60 s 2560 × 1440 H.264 recording with zoom and burned captions exports in ≤ 60 s. If either is missed, the session ledgers it and the fallback is a Core Image path inside `FrameCompositor` (same display list), an export PR; a contract amendment only if the display list or the executor must change (X10). | You asked for no slow paths on the main thread; the compositor runs on its own queue, but a stuttering preview is still a bug. [Medium] |
| X7 | **Disk check before export:** MP4 needs `2 × source bytes × (trim ÷ duration) + 100 MB` free on the work folder's volume, GIF `0.3 × width × height × frames + 100 MB`; otherwise `notEnoughSpace` before anything is written. Deadline: `max(120 s, 4 × output duration)`, then `timedOut`. | `DiskGuard`'s style; an export must fail fast, not halfway. [Low] |
| X8 | **The `.srt` sidecar** is the job's `subtitles` text written to `<workFolder>/<stem>.srt` (UTF-8, as given); the timeline moves it beside the delivered MP4. | Contracts N11: the exporter renders, the timeline delivers. [Low] |
| X9 | **No hardware-free fake of encoding:** encode tests run on hosted macOS behind `EncoderProbe` (contracts N17), which encodes two 64 × 64 frames with H.264 and with HEVC; a codec that fails reports `Not run: …` for its tests, unless `BUGEYE_REQUIRE_ENCODER=1` (X11). | Hosted runners are VMs; HEVC hardware encoding may be absent there. [Low] |

Rulings added after the Wave 2 spec review (each cites its finding; cost if wrong in brackets):

| # | Ruling | Why |
|---|---|---|
| X10 | **A Core Image fallback is this epic's PR** (contracts N29): `FrameCompositor` is export-owned; only a change to `DisplayList` or `DisplayListExecutor` would be a contract amendment. | Wave 2 spec review, finding 34: X6 and contracts N8 called it an amendment. [Low] |
| X11 | **`BUGEYE_REQUIRE_ENCODER=1` forces the `EncoderProbe`-gated tests to run, and fail, whatever the probe says** (contracts N24); the timeline's Mac batch sets it. | Wave 2 spec review, finding 15: otherwise a broken encoder on your Mac reads `Not run`. [Low] |
| X12 | **The exporter never sizes captions itself:** the job's `composer(size)` closure (the timeline's) decides `captionScaleHeight` (contracts N21; exports pass nil, so captions size to the export's own height). The preview's composer arrives already built with the MP4 height. | Wave 2 spec review, finding 11: preview and export captions must match. [Low] |
| X13 | **Output files carry no attributes; the timeline's delivery adds the source's** with `CaptureFileWriter.move(…, attributesFrom:)` (contracts A7). A Quick Access GIF (contracts N33) is an ordinary `.gif` job whose edit's trim is the whole source; nothing here knows where a job came from. | Wave 2 spec review, finding 8; contracts B8. [Low] |

## 2. Scope

In scope: `ExportBudget` (portable); `FrameCompositor`, `ComposerInstruction`, `CompositionBuilder`, `PreviewComposition`, `MediaExporter` (MP4 and GIF), `FrameSourceImages` (pixel buffer ↔ `CGImage`), `EncoderProbe`; the synthetic test movies.

Out of scope: delivery, naming, the export sheet and its remembered choices (timeline); the frame's content (motion); a streaming GIF encoder or palette work (X4); multi-range cuts (M13).

## 3. Uses from the contracts

From `docs/specs/2026-12-05-wave-2-contracts.md`:
- §4.1–4.2: `MediaRange`, `VideoGeometry`, `RecordingEdit` (trim, duration, geometry), `FrameComposing`, `FrameImage.id`, `FakeFrameComposer`.
- §4.2: `ComposerRequest.captionScaleHeight` (N21; decided by the caller's composer closure, X12).
- §4.5: `GifPlan`, `MediaExporting`, `ExportJob`, `ExportFormat`, `CaptionExport`, `GifWidth`, `ExportOutput`, `ExportError` (settled descriptions), `FakeMediaExporter` (for the timeline; not used here).
- Wave 1 contract, read only: `DisplayListExecutor` (`MacAdapters/DisplayList/`), `PixelBufferImages.preview` (`MacAdapters/Shared/`), `CaptureEvent.previewMaxWidth`, `PixelBuffer`, `DisplayList`; `DiskGuard` style constants (`RecordingCore`).

## 4. Interfaces the timeline uses

```swift
// Sources/BugeyeApp/Export/PreviewComposition.swift
@MainActor
enum PreviewComposition {
    /// A player item for `source` whose frames are drawn by `composer` at `composer.outputSize`.
    static func playerItem(source: URL, composer: any FrameComposing) async throws(ExportError) -> AVPlayerItem
    /// Replaces the item's video composition (same item, playhead and rate kept).
    static func update(_ item: AVPlayerItem, composer: any FrameComposing) async throws(ExportError)
    /// The render size for a view: `viewPixels` fitted to the source's aspect, never larger than `source`, even.
    static func renderSize(viewPixels: Size2D, source: Size2D) -> Size2D
}
// Sources/BugeyeApp/Export/MediaExporter.swift
struct MediaExporter: MediaExporting {
    /// `freeBytes` and `clock` are test seams (X7).
    init(freeBytes: @escaping @Sendable (URL) -> Int64? = MediaExporter.volumeFreeBytes,
         clock: any Clock<Duration> = ContinuousClock())
}
```

`renderSize` is a pure function and lives in `RecordingCore/Export/` as `ExportBudget.previewSize`, tested on Linux.

## 5. Behaviour

### 5.1 The compositor (`FrameCompositor`, `ComposerInstruction`, `CompositionBuilder`)

- `CompositionBuilder.videoComposition(asset:composer:)`: one `ComposerInstruction` (`AVVideoCompositionInstructionProtocol`: `timeRange` = the whole asset, `enablePostProcessing` false, `containsTweening` true, `requiredSourceTrackIDs` = the first video track, `passthroughTrackID` invalid, plus the `composer`); `frameDuration` = 1 ÷ the track's nominal frame rate (30 when unknown); `renderSize` = `composer.outputSize`; `customVideoCompositorClass = FrameCompositor.self`; colour properties BT.709 (X3). No video track → `sourceUnreadable`.
- `FrameCompositor`: `sourcePixelBufferAttributes` and `requiredPixelBufferAttributesForRenderContext` both 32BGRA (IOSurface-backed). `startRequest` hands the request to one serial queue; there: the instruction's composer; `t = request.compositionTime.seconds` (composition time is source time: the trim is the export session's `timeRange`, not a composition edit); the source buffer → `CGImage` (`VTCreateCGImageFromCVPixelBuffer`, tagged `itur_709`); a new buffer from the render context, locked, wrapped in a `CGContext` (premultiplied first, 32-bit little endian, `itur_709`), `interpolationQuality = .high`; `DisplayListExecutor(images: { $0 == FrameImage.id ? image : nil }).execute(list, in: context, contextIsFlipped: false)`; `finish(withComposedVideoFrame:)`. Any failure → `finish(with:)` an error. `cancelAllPendingVideoCompositionRequests` marks queued requests cancelled (`finishCancelledRequest`). Nothing on the main actor.

### 5.2 Preview (`PreviewComposition`, X5)

`playerItem` loads the asset's tracks off the main actor, builds the composition and returns an `AVPlayerItem` with it. `update` rebuilds the composition and assigns it to the same item. The window owns the `AVPlayer`, the play range (the trim) and the rebuilding rhythm (timeline §5.4).

### 5.3 MP4 export (`MediaExporter`, X2, X7, X8)

1. Load the source; no video track or not readable → `sourceUnreadable`.
2. Disk check (X7) on the work folder's volume → `notEnoughSpace`.
3. `composer = job.composer(source pixel size)`; composition (§5.1); export session (preset by codec), `timeRange` = trim, `outputURL = <workFolder>/<stem>.mp4`, `outputFileType .mp4`, `shouldOptimizeForNetworkUse` true.
4. Run with `export(to:as:)` while reading `states(updateInterval: 0.1)` for progress; deadline (X7) → cancel, `timedOut`; task cancellation → `cancelExport`, remove the partial file, `cancelled`; failure → `encoderFailed`.
5. For `.mp4(captions: .sidecar)`: write `job.subtitles` to `<stem>.srt`.
6. Preview: the output's frame at 0 through `AVAssetImageGenerator` and `PixelBufferImages.preview`; nil on failure.
7. Return `ExportOutput(file, sidecar, duration: trim.duration, pixelSize, preview)`.

### 5.4 GIF export (`GifPlan`, `MediaExporter`, X4)

Sizes, frame times and delays come from the contract's `GifPlan` (contracts §4.5, `design/04` §2.14).

Export: disk check; size = `GifPlan.budgetedSize(GifPlan.outputSize(source:width:), duration: trim.duration, fps:)`; `composer = job.composer(size)`; `AVAssetImageGenerator` (`appliesPreferredTrackTransform`, tolerance ± half a frame, no `maximumSize`) over `trim.start + GifPlan.frameTimes(duration: trim.duration, fps:)` with `images(for:)`; each frame drawn by the composer at its source time into an RGBA8 premultiplied sRGB `CGContext` of `size` (cleared to black first), then added to a `CGImageDestination` (`UTType.gif`, count known) with `kCGImagePropertyGIFDelayTime` and `kCGImagePropertyGIFUnclampedDelayTime` = delay ÷ 100; file properties `kCGImagePropertyGIFLoopCount` 0. A frame that can't be decoded repeats the previous one (the first one: a black frame). Progress per frame. `CGImageDestinationFinalize` false → `encoderFailed`. Cancellation removes the file. Preview = the first composed frame through `PixelBufferImages.preview`.

### 5.5 Logging

Category `export`: `export <mp4|gif> <w>x<h> <seconds> s captions=<off|burnedIn|sidecar>` · `exported in <ms> ms (<x.x>× realtime)` · `preview frame <ms> ms` (debug builds, every 300th frame) · `failed: <error>` · `cancelled`. Never logged: file paths beyond the file name, caption text.

## 6. Architecture

| Target | Content |
|---|---|
| `RecordingCore` (`Export/`, portable) | `ExportBudget` (disk estimates, deadline, `previewSize`) |
| `BugeyeApp` (`Export/`, macOS) | `FrameCompositor`, `ComposerInstruction`, `CompositionBuilder`, `PreviewComposition`, `MediaExporter`, `FrameSourceImages`, `ExportLog` |
| `Tests/BugeyeAppTests/Export/` | `SyntheticMovie` (writes test movies with `AVAssetWriter`: four coloured quadrants, a frame counter bar, a 1 kHz tone), `EncoderProbe`, the suites |

## 7. Testing

- **Linux:** `ExportBudget` (estimates, deadline, `previewSize` aspect, evenness, never larger than the source).
- **macOS CI, behind `EncoderProbe`** (`Not run: this Mac can't encode <H.264|HEVC> here (hosted runners may lack it). Runs in the Mac batch.`; forced with `BUGEYE_REQUIRE_ENCODER=1`, X11):
  - A 3 s 640 × 360 H.264 synthetic movie through `MediaExporter` with a test composer that zooms 2× on the top-left quadrant from 1 to 2 s: at 1.5 s the output frame is the top-left colour edge to edge (within 8 levels); at 0.5 s all four quadrants show; output size 640 × 360; BT.709 tags present.
  - Trim 0.5–2.5 s: duration 2.0 s ± one frame; the first frame's counter bar shows frame 15 ± 1.
  - Same with an HEVC source: the output is HEVC.
  - Sidecar: the `.srt` beside it holds exactly `job.subtitles`.
  - GIF `w480` at 15 fps of a 2 s trim: 30 frames, 480 × 270, delays 7, 6, 7, 7, 6, 7, … (`GifPlan`), loop count 0; `original` gives 640 × 360; a 400 × 300 source at `w720` stays 400 × 300.
  - Errors: a text file as source → `sourceUnreadable`; injected free space 10 MB → `notEnoughSpace` and nothing written; cancellation mid-export → `cancelled` and an empty work folder; an injected clock past the deadline → `timedOut`.
  - Preview: `playerItem` with a composer drawing a solid red rect; an `AVPlayerItemVideoOutput` frame at 1 s is red; `update` with a green composer gives green at the same time without a new item.
  - Colour: a mid-grey synthetic frame round-trips through the compositor within 2 levels per channel (X3).
  - The compositor finishes every request and handles cancellation (`cancelAllPendingVideoCompositionRequests` during an export).
- **Mac batch** (run by the timeline's wiring batch, timeline §9): the `EncoderProbe` tests in full with `BUGEYE_REQUIRE_ENCODER=1`, then X6's two speed bars, measured and written in the ledger.

## 8. Done when

1. The contracts PR has merged; §3's names checked. Branches `feat/wave2-export-<slice>`; ledger `docs/ledgers/wave-2-export.md`; merging: contracts §9.
2. Every PR ready with green `linux` and `macos` and a `claude-review`; pushes batched.
3. Final review Critical and Important findings fixed, each with a test that failed first.
4. **Export's last PR** completes `MediaExporter` (MP4 with each caption mode, GIF) and `PreviewComposition`, with §7's tests; its description says so and lists which tests reported `Not run` on CI. The timeline's wiring PR waits for it (contracts §9).
5. The timeline's Mac batch has run this epic's probe-gated tests and speed bars; misses are ledgered here and fixed in a `feat/wave2-export-<slug>` PR.
