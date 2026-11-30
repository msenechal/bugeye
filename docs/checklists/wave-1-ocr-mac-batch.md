# Wave 1 OCR: Mac batch

For the session (or person) running the `needs-mac-check` batch for PR #15 on the user's Mac (`design/14` §5, contracts §9, OCR spec §9.4). It runs on #15's head with Capture's and Quick Access's wiring already on `main` and merged in. There is no manual checklist for OCR: nothing in it is user-visible (OCR B1). The user says "all good" once the batch passes.

## Setup

```sh
cd ~/path/to/bugeye
git fetch origin && git checkout feat/wave1-ocr-wiring && git pull
CONFIG=debug SIGN_IDENTITY="Bugeye Dev" scripts/bundle.sh && scripts/install.sh ~/Applications   # debug build: the debug channel exists only there
SOCK="$(getconf DARWIN_USER_TEMP_DIR)bugeye-debug.sock"
dbg() { printf '%s\n' "$*" | nc -U "$SOCK"; }   # one command, one answer line
dbg ping                                         # expect: pong
textlog() { log show --last "${1:-10m}" --info --predicate 'subsystem == "dev.msenechal.bugeye" && category == "text"'; }
```

The first build's Bugeye must not be running, and Screen & System Audio Recording must be granted to the new Bugeye.

## Batch

0. **The Vision tests run and pass.** Hosted CI can't run Vision's `.accurate` recognition (it reports these tests as skipped, "needs a real Mac"); this is the only place they run.
   ```sh
   BUGEYE_REQUIRE_VISION=1 make test
   ```
   Pass: everything green, and in the output these six tests **passed** (not skipped):
   `VisionTextReaderTests.codeComesBackExactly`, `.frenchKeepsItsAccents`, `.wordBoxesLandOnTheGlyphs`;
   `TextPipelineTests.aOneXImageThroughTheMapReaderLandsInOriginalPixels`, `.aLineInsideTheStripOverlapIsReadOnce`;
   `TextWiringTests.installReadsFromTheContextsBus`.
   To rerun only them: `BUGEYE_REQUIRE_VISION=1 swift test --filter 'VisionTextReaderTests|TextPipelineTests|TextWiringTests'`.

1. **Ten captures are read in the background, quickly, with no hang.** Open the fixture app (`make fixture`) on the built-in 2× display. Take one area capture of its window (`dbg 'hotkey capture.area'`, then drag over the window with CGEvent mouse events), then repeat it nine times with `dbg 'hotkey capture.lastArea'`, a second apart.
   Pass:
   - `textlog` shows ten `read <id> <w>×<h> @2x: … lines in <ms> ms (background)` lines, one per capture id in `dbg events`, and after the first they come newest first;
   - each `<ms>` is under 2000 for a full-display capture;
   - no hang over 100 ms: `log show --last 10m --predicate 'process == "Bugeye" && eventMessage CONTAINS[c] "hang"'` is empty (or Instruments' Hangs track over the same run).

2. **The 1× display reads every label.** Move the fixture window to the 1× external display and take one area capture of it (`@1x` in the `read` line).
   Pass: the recorder (step 5) run on that capture finds `Save`, `Open Settings`, `Delete`, `Remember me`, `Send reports`, the `ghp_` token and `4242 4242 4242 4242` among its lines, and the recorder test's boxes drawn onto the capture lie on their pixels within 4 px.

3. **A traceback keeps its indentation.** In a Terminal window, run a script that raises inside a nested call:
   ```sh
   printf 'def parse(data):\n    return int(data[0])\n\ndef main():\n    return parse(["x"])\n\nmain()\n' > /tmp/tb.py && python3 /tmp/tb.py
   ```
   Capture the window and read its text map (the recorder's JSON from step 5 replayed through `TextLayout.lines`, as `RecordedFixtureTests` does).
   Pass: indents match the terminal's (2 and 4 spaces), and code characters (`()`, `[]`, `"`, `:`) are exact.

4. **Late results are dropped, moves restart the read.**
   - Take a capture and, within the first second, press Quick Access's **Delete** on its thumbnail (CGEvent click; the row's `frame` from `dbg quickAccess.stack`). Pass: `textlog` has `cancelled <id>: deleted` and no `read` line for that id.
   - Take a capture and, within the first second, press **Save** on its thumbnail. Pass: `textlog` has `cancelled <id>: moved`, then a `read <id> …` line for the same id.

5. **Record real fixtures.** Put PNGs of the captures from steps 1–3 and of a GitHub page into a folder (name the 1× one with `@1x` in its file name), check by eye that they hold **no personal text**, then:
   ```sh
   BUGEYE_RECORD_OCR=/path/to/folder swift test --filter TextPipelineTests/recordFixtures
   ```
   For each `<name>.png.json` written, copy it to `Tests/TextCoreTests/Fixtures/<name>.json`, then write the goldens and check they are right:
   ```sh
   BUGEYE_UPDATE_GOLDENS=1 swift test --filter TextCoreTests.RecordedFixtureTests
   swift test --filter TextCoreTests.RecordedFixtureTests        # green without the variable
   ```
   Commit them on a `feat/wave1-ocr-fixtures` branch (a follow-up PR; no PNG is committed, only JSON and goldens).

6. **Bilinear enlargement is good enough (OCR T6).** On the 1× captures, compare the read with TextCore's `PixelResample.enlarged2x` against an ImageIO/Core Graphics high-quality 2× enlargement (a scratch test that reads the same strip both ways through `VisionTextReader`; nothing ships for it).
   Pass: the bilinear read finds at least the same words. If not, record it in `docs/ledgers/wave-1-ocr.md` and move the resample into the adapter (a follow-up PR).

Also measure for the backlog (not pass or fail): how long one strip of a very tall PNG takes to decode in `ImageIOFileReader.pixels` (backlog item from #15's review, for Wave 2's scrolling capture).

Record pass or fail for each step on PR #15, with the `textlog` lines. A failure gets a fix PR on a `feat/wave1-ocr-<slice>` branch.
