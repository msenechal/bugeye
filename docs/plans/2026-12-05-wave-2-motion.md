# Wave 2 Motion: plan

**Goal:** implement `docs/specs/2026-12-05-wave-2-motion.md` (the motion core: zoom planner, camera path, captions timing and line breaking, action captions, `.srt`, the frame composer, `Motion: MotionEngine`) in `Sources/Core/MotionCore/`, tested on Linux.
**Contract:** `docs/specs/2026-12-05-wave-2-contracts.md` (merged, PR #33). **Ledger:** `docs/ledgers/wave-2-motion.md`.
**Commits** end with the session's `Co-Authored-By` and `Claude-Session` lines; PR descriptions with the Claude Code line.
**Writes only** `Sources/Core/MotionCore/`, `Tests/MotionCoreTests/`, `docs/*wave-2-motion*` (contracts §6).

## Facts checked

- `main` at `76f969f` has every name in spec §3: `BugeyeCore/Motion/{MediaValues,RecordingEdit,MotionEngine}.swift`, `TimelineFile.init(header:lines:)`, `VideoGeometry.{pixelsPerPoint,zoomChoices,defaultZoom}`, `ComposerRequest.captionScaleHeight`, `FakeTextMeasurer` (width 0.6 × size × characters, ascent 0.8 × size, descent 0.2 × size), `DisplayList.isBalanced`, `VectorPath.roundedRect`, `FontDescriptor.systemFontName`.
- `MotionCore` and `MotionCoreTests` exist in `Package.swift` (with `resources: [.copy("Fixtures")]`); only `MotionCoreModule.swift` is in them.
- Swift 6.4.3 on Linux; `swift build --build-tests` takes about 70 s cold.
- The Wave 1 badge's named-key glyphs: `RecordingCore.KeystrokeFormatter.keySymbols` (internal). Z21 copies them.
- The "Wave 1 privacy timeline" is not a file: `Tests/RecordingCoreTests/TimelinePrivacyTests.swift` records it through the recorder. Motion's privacy test builds the timeline that test produces (a `withheld` secure-field click, a text-field click with no title, ⌘S, ⌃C, ⇧⌘3, Return, Left) in memory.

## Pull requests

Three stacked slices, each a draft PR to `main`, made ready when its tasks are done; merged one at a time by the user (contracts §9, N15).

| PR | Branch | Tasks | Content |
|---|---|---|---|
| 1 | `feat/wave2-motion-core` | 1–7 | plan, ledger, `ZoomRules`, `PointerPath`, `FastMotion`, `ZoomPlanner`, `CameraPath` (following), Add Zoom |
| 2 | `feat/wave2-motion-captions` (from PR 1's head) | 8–13 | `CaptionRules`, `CaptionDrafter`, `CaptionTimer`, `CaptionLineBreaker`, `KeyGlyphs`, `ActionCaptioner`, `SubtitleWriter` |
| 3 | `feat/wave2-motion-composer` (from PR 2's head) | 14–17 | `CaptionStyle`, `FrameComposer`, `Motion`; **Motion's last PR** (spec §8.4) |

## Plan rulings

Each can be overturned at review; cost if wrong in brackets.

| # | Ruling |
|---|---|
| P1 | **The plan names files, functions and tests; the code is written in the repository task by task, test first**, not first in a scratch package (as the contracts plan did, its P1). The spec already fixes every rule and constant. [Low] |
| P2 | **Fixture timelines are Swift builders** (`Tests/MotionCoreTests/Support/ZoomFixtures.swift`) made with `TimelineFile.init(header:lines:)` (spec §6 allows "by hand or by a seeded generator in the tests"); their golden plans are JSON in `Fixtures/plans/`, compared with a 1e-6 tolerance, recorded with `BUGEYE_RECORD_GOLDENS=1` and checked by hand against the spec's stated outcome in a test of their own (e.g. `click-burst` gives exactly one 2× segment). [Low] |
| P3 | **Fast-motion speed** at a sample is the length of the interpolated pointer path over `[t − 0.2, t]` (the samples inside plus the interpolated point at `t − 0.2`, never before the first sample) ÷ 0.2. Counting only the samples inside the window would under-read a 30 Hz path by a sixth. A fast interval is a maximal run of consecutive fast samples. [Low] |
| P4 | **Step 5's fast-motion rule is a loop that keeps the whole ease-in clear:** while an interval overlaps `(start, max(start + E, firstAnchor))` (open), `start` = its end, even past the first anchor; a break in `[start, firstAnchor)` moves `start` to it; repeat until stable. The spec's `min(its end, firstAnchor)` lets an interval that runs past the click (the trailing 0.2 s window makes a click at the end of a flick fast) overlap the ease, failing its own property "no zoom-in ease overlaps a fast-motion interval". [Low: such a zoom begins up to about 0.2 s after the click.] |
| P5 | **"Lies between" for clusters:** a break at `b` with `lastAnchor < b ≤ anchor`, or a fast interval with `start > lastAnchor` and `start < anchor`, splits. An interval that began at or before the last anchor is the trailing read of the flick that ended on it. A break at or after the last anchor counts as "after the last anchor" in step 5. [Low] |
| P6 | **Anchor boxes are clipped to the area**; `fitScale` of an empty box is infinite. **Scroll viewport** in step 3 is the cluster's current box centre at its current scale, moved inside the area. **Follow (step 6)** samples at 60 Hz from `start + E` to `end − E`. [Low] |
| P7 | **Planned segment ids are `UUID()`** (spec: "a new id"); "the same input gives the same plan" and the goldens compare plans without ids. [Low] |
| P8 | **An empty `pointSize`** falls back to `pixelSize` as points; an empty area makes no zoom and the composer draws the frame over the whole output. [Low] |
| P9 | **The camera's samples cover `[0, duration]` at 60 Hz** plus one at `duration`; `camera(at:)` clamps `t` into that range. A pan uses each side's held camera at its pan end, so a following segment's centre is its followed centre there. [Low] |
| P10 | **Caption drafting trims each word's text**; empty words join nothing but keep their index. **Timing:** a cue's start is also never before the previous cue's end (for transcripts whose words overlap a little); a final clamp that can't make room leaves the cue short (then `normalized()` drops it). [Low] |
| P11 | **Action captions:** rows 2–6 of the template table (Choose, Open the … tab, Toggle, Open the … menu, Open) are the "role-specific forms" and apply only to a left single click; the withheld, search-field, text-field and generic rows use the verb for every click. A name that is empty after trimming is no name. The app suffix uses the focus line's `name`; the first caption with no earlier `focus` line gets no suffix. Merging compares texts without the suffix, only with the last cue, only when no app change came between, and chains on the latest merged event. [Low] |
| P12 | **`.srt` milliseconds** round half up with a 1e-9 slack (`floor(x × 1000 + 0.5 + 1e-9)`), so 1.0005 s gives `,001` despite binary floating point. Cues are read from `edit.normalized()`. [Low] |
| P13 | **Composer:** each caption line is drawn box then text, top line first; a line too wide shrinks the cue's font by the ratio and re-measures, up to four times, floored at `10 × Oh ÷ S`. The camera path is built from `edit.normalized()`. [Low] |

## Steps only the user can do

Merging each PR (in order, `main` green first, N15). Nothing else: the epic has no hardware tests (spec §7).

## Tasks

Each task: write the named tests, run `swift test --filter MotionCoreTests.<Suite>` and see them fail on the missing names, implement, see them pass, then `make test-core lint guards`, commit.

### PR 1

1. **Plan and ledger.** This file, `docs/ledgers/wave-2-motion.md`. Commit `Motion plan and ledger`.
2. **Test support.** `Tests/MotionCoreTests/Support/TimelineBuilder.swift` (a builder: `move`, `click`, `element`, `withheld`, `scroll`, `key`, `focus`, `pause`, `area`, at seconds; header from a geometry), `SeededGenerator` (SplitMix64), `Goldens.swift` (JSON goldens under `Fixtures/`, `BUGEYE_RECORD_GOLDENS=1` writes them).
3. **`ZoomRules`, `PointerPath`.** `Zoom/ZoomRules.swift`: every §5.1 constant as a `static let` (W-dependent ones as functions), `ZoomRulesTests` checks each by value. `Zoom/PointerPath.swift`: samples from `move/down/up/scroll` in time order, `point(at:)` (centre before the first, last after the last, linear between), `anchors`, `breaks`, `elements` by click id. Tests: interpolation, before/after, anchors outside the area skipped, `o` buttons skipped, area lines ignored.
4. **`FastMotion`.** Speeds (P3), intervals, merging under 0.1 s. Tests: a 3000 pt/s flick is one interval; slow motion none; two flicks 0.05 s apart merge, 0.2 s apart don't; the threshold is `max(1000, 0.75 W)`.
5. **`ZoomPlanner`.** One function per §5.1 step (`anchorBox`, `fitScale`, `clusters`, `scaleAndFocus`, `range`, `follows`, `plan`), each with tests; fixtures (spec §6 list) with golden plans and their stated outcomes; properties on every fixture and 500 seeded timelines; the one-hour speed test (< 1 s debug).
6. **`CameraPath`.** Base, eases, pans, held, following (§5.3), samples and interpolation. Tests: base outside segments; held mid-segment; a 1 s user segment eases over 0.4 s; continuity (Z18) on every fixture, a 1 s 2× user segment and a 2.5× manual segment; a pan never returns to scale 1; following: still pointer, walk-out back inside within 1 s, order independence.
7. **Add Zoom.** `ZoomPlanner.addZoom(at:in:timeline:)`. Tests: inside a segment → nil; near the end → shortened or nil; next to a segment → ends at its start; without a timeline → the area centre; focus moved inside.

Then: draft PR, final review (fresh subagent, whole branch), fix pass, ready, CI.

### PR 2

8. **`CaptionRules`** (values tested) and **`CaptionDrafter.draftSpans`**: one test per split rule, empty transcript.
9. **`CaptionTimer.timedCues`**: one test per timing rule, invalid spans skipped, the Z20 push and the "Okay." case, the 500-transcript property.
10. **`CaptionLineBreaker.captionLines`**: the 30-sentence table (expected values computed by hand from §5.5's score and checked by an independent Python oracle at plan time), fallbacks, graphemes, every output ≤ 2 × 42.
11. **`KeyGlyphs`**: every `TimelineKey.namedKeys` entry, `Space`, F-keys, labels (`⌘S`, `⇧⌘3`, `⌃⌥⇧⌘↩`).
12. **`ActionCaptioner`**: every template row, P11's rules, the app suffix, merging and dropping, ten clicks 1 s and 0.2 s apart (Z16), the privacy test.
13. **`SubtitleWriter`**: goldens byte for byte (`Fixtures/srt/*.srt`), trim clipping, the 0.2 s rule, empty edits, rounding.

### PR 3

14. **`CaptionStyle`**: font size (Z19), shrink (P13), line boxes, opacity.
15. **`FrameComposer`**: the §5.6 goldens (base 2560 × 1440; 2× at a corner; mid-ease; two-line caption at 1080p and 480 px wide; shrinking caption; fading caption; preview-sized caption vs 2880p within 0.5 px), balance, the 200 ms build budget.
16. **`Motion`**: conforms to `MotionEngine`; one test per method through the protocol (`any MotionEngine`).
17. **Close:** ledger, PR description says "Motion's last PR".

## Review Focus

- Step 5's start loop (P4) and the break rules (Z17, P5) on timelines where a click, a break and a flick share a few hundred milliseconds.
- `followsPointer` segments: the camera at a pan boundary, and the continuity bound while following.
- Timelines with lines out of time order, duplicate timestamps, a `down` with no `element` line, element frames outside the area, a zero-size area.
- Caption timing when words overlap or a span's first word starts before the previous span's last ends.
- Grapheme counting in line breaking (emoji, combining marks) and `…` cuts.
- Action-caption privacy: nothing but templates, element titles, app names and glyphs reaches cue text.
- Composer: the image rect when `pixelSize` and `pointSize` have slightly different aspect ratios; the caption shrink loop.
