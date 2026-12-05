# Wave 2 timeline Mac batch

Spec §9 item 4, on the wiring PR (#53) rebased on `main`, driven by the fixture app and the debug channel. It runs export's encoder-gated tests and speed bars first, then the timeline's end-to-end list, which covers motion's and export's visible behaviour. Report each item as passed or failed with what you saw; write the X6 numbers.

## Before you start

```sh
cd ~/path/to/bugeye
git fetch origin && git checkout feat/wave2-timeline-wiring && git pull
CONFIG=debug SIGN_IDENTITY="Bugeye Dev" scripts/bundle.sh && scripts/install.sh ~/Applications   # debug build: the debug channel exists only there
make fixture &                                                                                      # the fixture app, for recordings
```

Grant the installed Bugeye Screen Recording and the microphone. Have the 1× external display connected for item 4.

## How to check

```sh
log show --last 10m --info --predicate 'subsystem == "dev.msenechal.bugeye" && (category == "timeline" || category == "captions" || category == "export")'
ls -l ~/Library/Application\ Support/dev.msenechal.bugeye/Edits
xattr -l <file>
```

Debug commands (the debug channel, `design/13` §4): `timeline.open <file name | last>`, `timeline.state`, `timeline.set <file name> <RecordingEdit JSON>`, `timeline.export <file name> <mp4-off | mp4-burn | mp4-srt | gif-<480|720|original>-<10|15|24>[-captions]>`, `timeline.exportGif <file name | last>`, `timeline.lastExport`.

## 0. Export's encoder-gated tests and speed bars (export §7, X6)

```sh
BUGEYE_REQUIRE_ENCODER=1 swift test --filter 'BugeyeAppTests\.(MediaExporterTests|GifExportTests|PreviewCompositionTests|CompositorTests|TimelineEndToEndTests|TimelineWiringTests)'
BUGEYE_REQUIRE_ENCODER=1 swift test --filter 'BugeyeAppTests\.ExportSpeedTests' 2>&1 | grep 'X6'
```

**Expected:** every test passes (none `Not run`). Write both X6 numbers: the preview frame median (bar ≤ 15 ms, 2560 × 1440 into 1280 × 720) and the 60 s 2560 × 1440 H.264 export with zoom and burned captions (bar ≤ 60 s).

## The end-to-end list (spec §9 item 4, word for word)

1. A 30 s area recording of the fixture app on the Retina display, mic on, reading a short script while clicking `Play Click` and the fixture's buttons; `timeline.open last`: zooms planned around the click groups (`automaticZooms` ≥ 1); captions arrive with origin `onDevice`.
2. `timeline.export` in `mp4-off`, `mp4-burn`, `mp4-srt`: each delivered with ` (edited)` names and ` (2)` for the repeats, durations equal to the trim ± one frame, the `.srt` beside the third with the same stem; in the burned one, Vision reads a caption's words in a frame where that cue is active and none in a frame before the first cue; zoom visible (the frame at a segment's middle shows the clicked button larger than at 0 s).
3. `gif-480-15` and `gif-original-10`: sizes, frame counts, delays, infinite loop; opens in Safari.
4. The same gestures recorded on the 1× external display: automatic scales 1.5×.
5. An HEVC recording exports HEVC.
6. Quick Access Delete on the source while its window is open: the window closes and `Edits/<id>.edit.json` is gone; the same within 1 s of an edit: after 2 s neither file exists (L16).
7. Close and reopen: the document (a moved zoom, an edited caption, a trim) is restored.
8. While the window is open, the recording's Quick Access thumbnail doesn't auto-dismiss; after closing, it does (L15).
9. `timeline.exportGif` on the item 1 recording (its document trimmed): a `.gif` of the whole source at the remembered width and fps, ` (2)` on a repeat, the source's `dev.msenechal.bugeye.*` attributes on it with a new identity (`xattr -l`), the same on an MP4 export (L17); on a fresh recording never opened: the automatic zooms are visible, there are no captions and `Edits/` has no file for it. (The failure alerts are tested in CI with `FakeMediaExporter`.)

When done, report each of 0 and 1–9 as passed or failed (with what you saw), and the two X6 numbers. Then do the manual pass, `docs/checklists/wave-2-timeline.md`.
