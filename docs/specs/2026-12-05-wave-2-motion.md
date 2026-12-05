# Wave 2: Motion core

**Status:** approved 5 Dec 2026 (after the Wave 2 spec review and decisions B5–B8; user confirmed the automatic-zoom quick GIF, remembered export choice and disclosure-first "Sent to Claude") · **Date:** 5 December 2026 · **Process:** spec (this) → plan → execution → final review → fix pass (no Mac batch of its own: the timeline's covers it)

The motion core is the pure half of `design/14` §2's "one motion engine": it turns a recording's event timeline into zoom segments and a camera path, a transcript into timed, line-broken captions, clicks and shortcuts into action captions, a document into an `.srt`, and any moment of a recording into the display list the compositor draws. It is portable, deterministic and tested on Linux; it has no window, no settings and no wiring. It implements the contract's `MotionEngine` as `Motion` (`docs/specs/2026-12-05-wave-2-contracts.md` §4.2), which the captions and timeline epics call and the export epic draws. Wave 4's guide video reuses it.

## 1. Decisions

| # | Decision |
|---|---|
| B1 | Auto-zoom is planned after recording from the event timeline, editable as segments, and the default plan must look good with no edits. Never live. |
| B2 | Captions come from on-device word timings; cleanup happens elsewhere (captions epic) and gives back spans this core times. Silent recordings get action captions, on by default with a setting to turn them off (contracts B5, N13). |
| B3 | English only: line-breaking word lists and templates are English. |
| B4 | Captions are ≤ 42 characters a line, ≤ 2 lines; exports are MP4 with captions off, burned in or `.srt`, or GIF. |

Rulings (cost if wrong in brackets):

| # | Ruling | Why |
|---|---|---|
| Z1 | **Plan in points, render in pixels.** All planning uses the timeline's recorded-area points (top-left, y down); the composer converts with `VideoGeometry.pixelsPerPoint` (`design/14` §2: "plan in points, render at the source's pixel scale"). | A 1× and a 2× recording of the same gestures get the same plan. [Low] |
| Z2 | **Clicks are the only zoom anchors.** Scrolls inside a zoom and shortcuts extend its hold; they never start one. Typing can't be seen (the timeline holds no typed text). | Clicks say where attention is; scrolling alone usually means reading a whole page, which a zoom would crop. [Medium: a scroll-only demo gets no automatic zoom; Add Zoom covers it.] |
| Z3 | **All constants in one table, `ZoomRules` / `CaptionRules` (§5.1, §5.5)**, each a named `static let`, each tested by value. | Tuning after the manual pass is one-line changes, and tests derive from the table. [Low] |
| Z4 | **Automatic zooms are 2× on a Retina source, 1.5× on a 1× source; manual choices go to 2.5× and 1.5×** (`VideoGeometry.zoomChoices`, contract). Above 1.5× a 1× source upsamples visibly. | `design/14` §2's "max zoom (e.g. 2×)" and the user's 1× external display. [Low] |
| Z5 | **Ease is `easeInOutCubic` over `E = min(0.7 s, duration ÷ 2.5)`**, so a short user segment still holds for a fifth of its length. | Smooth, quick enough not to feel slow, slow enough not to sicken (`design/14` §2's risk). [Low: constants] |
| Z6 | **Zoom changes stay rare:** two segments 3 s apart or closer are joined by a pan (scale and centre glide from one to the other) instead of a zoom out and in. Clicks more than 2.5 s apart, or too far apart to fit at the smallest zoom choice, start a new segment. | Out-and-in every few seconds was the main "motion sickness" risk. [Low] |
| Z7 | **Following is integrated at 60 Hz from each segment's start**, so the camera is a pure function of the document and the timeline. | Preview, export and GIF must show the same frame for the same time. [Low] |
| Z8 | **Fast motion** is the pointer moving faster than `max(1000, 0.75 × area width)` points per second over 0.2 s. A zoom never starts easing in during it, and fast motion between two clicks splits them. | "No zoom during fast motion" (`design/14` §2), as a number. [Low] |
| Z9 | **Element frames help only when small**: an element frame counts toward the zoom box only when it is at most half the area's width and height. | A click on a window-sized web area would otherwise cancel every zoom. [Low] |
| Z10 | **Caption timing:** a pause of 0.7 s or a sentence end splits cues; at most 6 s of speech per draft cue; a cue lingers 0.3 s after its last word, shows at least 1 s and long enough to read at 17 characters a second, never more than 7 s beyond its speech, and leaves 0.083 s (two frames at 24 fps) before the next. | Common subtitle practice (≤ 42 × 2, 15–20 cps, 1–7 s), as fixed numbers. [Low] |
| Z11 | **Line breaks are scored** (§5.5): balance the two lines, prefer the first line shorter, prefer breaking after punctuation, never end the first line on an article, preposition or conjunction. | Readable breaks are part of B2's "readable cue breaks", and the raw fallback must have them too. [Low] |
| Z12 | **Burned-in captions** are drawn in output pixels (never zoomed): semibold system font at 4.5 % of the caption scale height (14–72 px at that height, then scaled to the output, Z19), white on a 75 % black rounded box per line, 6 % above the bottom, fading 0.15 s in and out. | The night style of M13 (`design/12`), legible on a 480 px GIF and a 5K MP4. [Low] |
| Z13 | **Action caption templates are fixed English strings** (§5.7). Titles over 40 characters are cut with `…`; an element with no title (other than text fields) gets no caption. | Contracts N13. Never invent a name. [Low] |
| Z14 | **`.srt` only** (no `.vtt`): UTF-8 without BOM, LF line ends, times rounded to the millisecond, cues clipped to the trim, shorter than 0.2 s after clipping dropped. | B4 names `.srt`. [Low: a `.vtt` writer is 20 lines later.] |
| Z15 | **The composer precomputes**: camera samples, caption lines and their measurements are built in `composer(_:)`; `displayList(at:)` only interpolates. Golden tests compare decoded `DisplayList` values, not JSON text (the Editor's Wave 1 ruling). | Contract N8 and A4; per-frame work must be trivial. [Low] |

Rulings added after the Wave 2 spec review (each cites its finding):

| # | Ruling | Why |
|---|---|---|
| Z16 | **Action captions start at their event, not after the previous cue** (§5.7): `start = max(event − 0.2, 0)`; a cue is cut by the next one, never pushed by it. | Wave 2 spec review, finding 1 (Critical): with `start ≥ previous end + gap`, ten clicks in 2 s spread over about 21 s and the "cut at the next start" rule could never fire. [Low] |
| Z17 | **A zoom never begins before, or forces its hold across, a break line** (§5.1 step 5): a break in `[start, firstAnchor)` moves `start` to it; a break after the last anchor but before `start + E + minimumHold` drops the cluster. | Wave 2 spec review, finding 9: the forced minimum hold pushed a segment 1.1 s past a `focus` line, breaking the property in §5.1. [Low: a click just before an app switch gets no automatic zoom; Add Zoom covers it.] |
| Z18 | **The continuity bound is derived from the ease** (§5.2): per 60 Hz sample, at most `3 × |Δ| ÷ (60 × S) + 0.001 W`, where `Δ` is the change of that ease or pan and `S` its length. | Wave 2 spec review, finding 10: the fixed 4 % bound failed for the spec's own 1 s user segment at 2× (6.25 %) and a 2.5× manual segment (4.3 %). `easeInOutCubic` peaks at slope 3. [Low] |
| Z19 | **Caption size follows `ComposerRequest.captionScaleHeight`** (contracts N21): `S = captionScaleHeight ?? Oh`, font `clamp(round(S × 0.045), 14, 72) × Oh ÷ S`; every other caption measure follows the font. The preview passes the MP4 height, so it shows the MP4 export's captions at any view size. | Wave 2 spec review, finding 11: the clamp made a 1000 px preview's captions a different size from the 5K export's. [Low] |
| Z20 | **No speech cue is shorter than `CaptionCue.minimumDuration`** (§5.5): a cue the gap rule leaves shorter is lengthened and pushes the next cue's start later, so `normalized()` never drops spoken words. | Wave 2 spec review, finding 12: a one-word "Okay." just before the next caption lasted about 0.25 s and vanished silently. [Low: such a next cue starts up to about 0.4 s after its first word.] |
| Z21 | **MotionCore keeps its own key-glyph table** (§5.7), tested against every `TimelineKey.namedKeys` entry. | Wave 2 spec review, finding 32: the Wave 1 badge's glyphs are `RecordingCore.KeystrokeFormatter.keySymbols` (internal, and MotionCore can't import `RecordingCore`). [Low: two tables to keep in step; the test lists both.] |

## 2. Scope

In scope: `Motion: MotionEngine`; `ZoomRules`, `ZoomPlanner`, `FastMotion`, `PointerPath`, `CameraPath`; `CaptionRules`, `CaptionDrafter`, `CaptionTimer`, `CaptionLineBreaker`, `ActionCaptioner`, `SubtitleWriter`; `CaptionStyle`, `FrameComposer`; fixture timelines and goldens.

Out of scope: transcription and cleanup (captions epic); any window, setting or file (timeline epic); rendering pixels (export epic); a `.vtt` writer (Z14); cursor smoothing or cursor replacement; Wave 4's step cards.

## 3. Uses from the contracts

From `docs/specs/2026-12-05-wave-2-contracts.md` (section numbers are its own); motion edits no contract file.
- §4.1–4.2: `MediaRange`, `SpokenWord`, `SpeechTranscript`, `VideoGeometry` (`pixelsPerPoint`, `zoomChoices`, `defaultZoom`), `ZoomSegment`, `CaptionCue` (limits), `CaptionSpan`, `RecordingEdit` (`normalized()`), `FrameImage.id`, `FrameComposing`, `ComposerRequest` (with `captionScaleHeight`, N21), `MotionEngine`.
- Wave 1 contract, read only: `TimelineFile` (with its public init, A8), `TimelineLine`, `TimelineEvent`, `TimelineElement`, `TimelineKey`, `TimelineModifier`, `TimelineReader` (`BugeyeCore/Timeline/`); `DisplayList`, `DisplayCommand`, `GroupStyle`, `VectorPath.roundedRect`, `FontDescriptor.systemFontName`, `RGBAColor`; `TextMeasuring` (thread-safe from Wave 2, A4) and `FakeTextMeasurer`.

## 4. Inputs and coordinates

- **Area:** `W × H` = `geometry.pointSize`. Timeline points are relative to the recorded area's top-left at that moment (Wave 1 §7.2), so they are already in the video's space, window recordings included.
- **Pointer samples:** every `move`, `down`, `up` and `scroll` line's point, in time order. `pointer(t)` interpolates linearly between samples; before the first sample it is the area's centre; after the last, the last sample.
- **Anchors:** `down` lines with button `l` or `r` whose point lies inside `[0, W] × [0, H]`.
- **Breaks:** `pause` and `focus` lines (a pause is a jump cut in the video; a focus change is another app).
- **Time** is the timeline's `t` in seconds (`t / 1000`), which is video time (Wave 1 V6), i.e. source time.

## 5. Behaviour

### 5.1 The zoom plan (`ZoomPlanner`, `Motion.zoomPlan`)

`ZoomRules` (Z3):

| Name | Value | Name | Value |
|---|---|---|---|
| `ease` (E) | 0.7 s | `clickPad` | 60 pt |
| `lead` | 0.3 s | `fitMargin` | 1.2 |
| `hold` | 1.5 s | `minimumScale` | `geometry.zoomChoices.first` (1.5 Retina, 1.25 at 1×) |
| `minimumHold` | 1.0 s | `elementMaxFraction` | 0.5 |
| `clusterGap` | 2.5 s | `fastWindow` | 0.2 s |
| `panGap` | 3.0 s | `fastSpeed` | `max(1000, 0.75 × W)` pt/s |
| `followOutside` | 0.5 s | `followDeadZone` | 0.3 (of the viewport, each side of centre) |
| `followTimeConstant` | 0.3 s | `sampleRate` | 60 Hz |

Steps, each a tested function:
1. **Fast motion (`FastMotion`).** For each pointer sample at `t`, speed = path length of the samples in `(t − 0.2, t]` ÷ 0.2. Samples with speed > `fastSpeed` form intervals `[first t, last t]`; intervals less than 0.1 s apart merge.
2. **Anchor boxes.** A square of side `2 × clickPad` centred on the click, united with the click's `element` frame when it has one, the frame is at most `elementMaxFraction × W` wide and `× H` tall, and it intersects the area (clipped to it). `fitScale(box) = min(W ÷ (box.w × fitMargin), H ÷ (box.h × fitMargin))`.
3. **Clusters.** Walk anchors in time order. An anchor joins the current cluster when all hold: its time minus the cluster's last activity ≤ `clusterGap`; no break line and no fast-motion interval lies between the cluster's last anchor and it; `fitScale` of the united box ≥ `minimumScale`. Otherwise it starts a new cluster. A `scroll` whose point is inside the cluster's viewport (its box centre at its scale), or any `key` line, within `clusterGap` of the last activity, moves the last activity to its time (Z2).
4. **Scale and focus.** `scale` = the largest of `geometry.zoomChoices` that is ≤ `min(geometry.defaultZoom, fitScale(box))`; a cluster with no such choice makes no segment. `focus` = the box's centre, moved so the viewport `W/scale × H/scale` lies inside the area.
5. **Range.** `start = firstAnchor − lead − E`; if a fast-motion interval overlaps `[start, firstAnchor]`, `start = min(its end, firstAnchor)`; if a break line lies in `[start, firstAnchor)`, `start` = the latest such line's time (Z17). If a break line after the last anchor comes before `start + E + minimumHold`, the cluster makes no segment (Z17). `holdEnd = lastActivity + hold`, cut to the start of a fast-motion interval that begins after the last anchor and leaves the viewport, and to the time of any break line after the last anchor (but never before `lastAnchor + 0.3`). Then `holdEnd ≥ start + E + minimumHold`. `end = holdEnd + E`. Clamp to `[0, duration]`; a segment shorter than `ZoomSegment.minimumDuration` is dropped.
6. **Follow.** With the focus fixed, sum the time in `[start + E, end − E]` (outside fast motion) during which the pointer is outside the viewport. Over `followOutside`: `followsPointer = true`.
7. **Overlap.** In time order, a segment starting before the previous one ends starts at that end, and is dropped if then shorter than the minimum. Every segment is `isAutomatic: true` with a new id; the result is `RecordingEdit`-normalised (contract).

Properties tested on every fixture and on 500 seeded random timelines: segments are sorted, inside `[0, duration]`, non-overlapping, at least 1 s long; scales are in `zoomChoices` and ≤ `defaultZoom`; every viewport lies inside the area; **no zoom-in ease overlaps a fast-motion interval**; **at most one zoom-in from 1× starts in any 3 s window** (pans don't count); no segment spans a `pause` or `focus` line except within its last `E + 0.3` s; the same input gives the same plan. Fixtures for Z17: a single click at `a` with a `focus` line at `a + 0.3` (no segment), and a `focus` line 0.5 s before a click (the segment starts at the line).

### 5.2 The camera (`CameraPath`)

A camera is a viewport: `(scale, centre)` in points; its rect is `W/scale × H/scale` around `centre`, always moved inside the area. Base camera: scale 1, centre `(W/2, H/2)`.

For each segment `k` (normalised, sorted), `E_k = min(E, k.duration ÷ 2.5)`; the **held** camera at `t` is `(k.scale, centre_k(t))`, `centre_k` being `k.focus` or the followed centre (§5.3).
- `t` in `[k.start, k.start + E_k)`: `u = ease((t − k.start) ÷ E_k)`, camera = `mix(base, held_k(t), u)`.
- `t` in `(k.end − E_k, k.end]`: `u = ease((k.end − t) ÷ E_k)`, same mix.
- Otherwise inside `k`: the held camera. Outside every segment: the base camera.
- **Pan (Z6):** when `next.start − k.end ≤ panGap`, over `[k.end − E_k, next.start + E_next]` the camera is `mix(held_k(k.end − E_k), held_next(next.start + E_next), ease(u))`, `u` linear over that span; this replaces `k`'s ease-out and `next`'s ease-in.
- `mix(a, b, u)` interpolates the **viewport width** (`W/scale`) and the centre linearly, then clamps.
- `ease(x) = x < 0.5 ? 4x³ : 1 − (−2x + 2)³ ÷ 2`, `x` clamped to [0, 1].

Precomputed at `sampleRate` over the whole source; `camera(at:)` interpolates between samples. Tested: base outside segments; exactly the held camera mid-segment; continuity (Z18: between consecutive 60 Hz samples the viewport width changes by at most `3 × |Δwidth| ÷ (60 × S) + 0.001 W`, where `Δwidth` is the width change of the ease or pan in progress and `S` its length, `E_k` for an ease and the pan's span for a pan; the centre by at most `3 × |Δcentre| ÷ (60 × S) + 0.001 W`, plus, while following, `(1 − e^(−1 ÷ (60 × followTimeConstant)))` × the distance from the centre to its target; except where a source `pause` line is), checked on every fixture and on a 1 s 2× user segment and a 2.5× manual segment with `E` = 0.7 s, which a fixed 4 % bound would fail; a pan never returns to scale 1; a 1 s user segment eases over 0.4 s each way.

### 5.3 Following the pointer

For a following segment, starting at `k.start` with `c = k.focus`, every 1/60 s: `p = pointer(t)`; for each axis, if `p` is outside `c ± followDeadZone × viewport size`, the target moves just enough to put `p` back on the dead zone's edge; `c += (target − c) × (1 − e^(−dt ÷ followTimeConstant))`; `c` is clamped so the viewport stays inside the area. Tested: a still pointer never moves the camera; a pointer walking out of the viewport brings it back inside within 1 s; the result doesn't depend on the order frames are asked for.

### 5.4 Add Zoom (`Motion.zoomSegment(at:in:timeline:)`)

At `t`: `nil` if `t` is inside an existing segment. Range `[t, t + 3]`, ended at the next segment's start and at the duration; `nil` if shorter than `ZoomSegment.minimumDuration`. Scale `geometry.defaultZoom`; focus = `pointer(t + E)` (the area's centre without a timeline), moved so the viewport lies inside the area; `followsPointer: false`; `isAutomatic: false`.

### 5.5 Captions from speech

`CaptionRules` (Z3, Z10): `pauseSplit` 0.7 s · `maxDraftSpeech` 6.0 s · `sentenceMinimum` 1.0 s · `softBreakLength` 60 characters · `linger` 0.3 s · `minimumShow` 1.0 s · `readingRate` 17 characters/s · `maxBeyondSpeech` 7.0 s · `gap` 0.083 s.

**`draftSpans`.** Words in order; text joins word texts with one space. A new span starts at word `i` when the current one is non-empty and any of: `w[i].start − w[i−1].end ≥ pauseSplit`; the text with `w[i]` would exceed 84 characters; `w[i].end − span start > maxDraftSpeech`; `w[i−1]` ends with `.`, `?` or `!` and the span has lasted at least `sentenceMinimum`; the span is at least `softBreakLength` characters and `w[i−1]` ends with `,`. No words → no spans.

**`timedCues`.** For each span: `start = w[first].start`; `end = w[last].end + linger`; then `end = max(end, start + max(minimumShow, characters ÷ readingRate))`; then `end ≤ start + maxBeyondSpeech` unless the speech itself is longer (then `end = w[last].end + linger`); then `end ≤ nextStart − gap` (`nextStart` = the next cue's start: its first word's start, or later if this rule moved it), but never before `w[last].end`; then, if `end − start < CaptionCue.minimumDuration`, `end = start + CaptionCue.minimumDuration` and the next cue's start becomes `max(its first word's start, end + gap)` (Z20); then clamped into `[0, duration]`, a cue that the clamp would leave shorter than the minimum starting earlier instead (never before the previous cue's end + `gap`). Text is the span's text (whitespace normalised); kind `.speech`. A span with invalid indices (out of range, `first > last`, overlapping the previous) is skipped and the rest kept (the captions epic validates before calling). Tested (Z20): on 500 seeded random transcripts (words at least 0.05 s long, duration at least the last word's end + 0.3 s), every cue lasts at least `CaptionCue.minimumDuration`, cues don't overlap, `normalized()` drops none, and every word index of the spans is in a cue; a one-word "Okay." followed 0.1 s later by the next span keeps its cue.

**`captionLines`.** Whitespace normalised. ≤ 42 characters: one line. Otherwise every space that splits it into two lines of ≤ 42 is a candidate, scored: `|len1 − len2|`; `+2` when `len1 > len2`; `−6` when line 1 ends with `, . ; : ? !`; `+8` when line 1's last word (lowercased, punctuation stripped) is one of `a an the to of and or but in on at for with from by as is my your this that`. Lowest score wins; ties go to the shorter first line. No candidate (a word over 42 characters, or no split fits): line 1 is the longest prefix ending at a space within 42 characters (else the first 42 characters), line 2 the rest, cut to 41 characters plus `…` if longer. Characters are `Character`s (graphemes). Tests: a table of 30 sentences with their expected breaks, every output ≤ 2 lines × 42.

### 5.6 The frame composer (`FrameComposer`, `Motion.composer`)

Built from a `ComposerRequest` (Z15): the camera path (§5.2) from the edit's zoom and the timeline (no timeline: fixed foci, following segments hold their focus); and, when `burnCaptions`, every non-empty cue's lines (§5.5) measured with `request.measurer`.

`displayList(at: t)`, `size = outputSize` (`O = Ow × Oh`):
1. `pushGroup(GroupStyle(bounds: 0, 0, Ow, Oh))`, `clip(rect 0, 0, Ow, Oh)`.
2. Camera viewport `V` (points) → pixels `Vp = V × ppp`; `k = Ow ÷ Vp.width`; `image(FrameImage.id, rect: (−Vp.x × k, −Vp.y × k, pixelSize.width × k, pixelSize.height × k))`. At the base camera this is exactly `(0, 0, Ow, Oh)` scaled from the source.
3. `popGroup`.
4. With burned captions and a cue whose range contains `t` (by `MediaRange.contains`): `S = request.captionScaleHeight ?? Oh`; `f = clamp(round(S × 0.045), 14, 72) × Oh ÷ S` px (Z19); `font = FontDescriptor(name: systemFontName, size: f, weight: 0.3)`; if a line is wider than `0.9 × Ow`, `f` shrinks for this cue to fit (not below `10 × Oh ÷ S`). Lines are stacked bottom-up, line pitch `1.3 f`; the last line's box bottom is at `Oh × 0.94`. Each line's box: text width + `0.6 f` wide (0.3 f padding each side), from `baseline − ascent − 0.12 f` to `baseline + descent + 0.12 f`, centred horizontally, corner radius `0.2 f`, `fillPath(roundedRect, RGBA 0, 0, 0, 0.75)`; then `textRun(line, origin: (box.x + 0.3 f, baseline), font, RGBA 1, 1, 1, 1)`. The whole caption is in a `pushGroup(GroupStyle(opacity: o))` … `popGroup` with `o = min(1, (t − start) ÷ 0.15, (end − t) ÷ 0.15)`.

Golden display lists (decoded and compared, Z15) for: base frame at 2560 × 1440; mid-zoom 2× at a corner focus (viewport clamped); a mid-ease frame; a two-line caption at 1080 p and at a 480 px-wide GIF size; a caption that must shrink; a caption fading in; a preview-sized caption (`Oh` = 720, `captionScaleHeight` = 2880) whose boxes are the 2880 p export's scaled by ¼ within 0.5 px (Z19). Every list `isBalanced`. Building a composer for a 10-minute edit with 300 cues takes under 200 ms in a debug build on Linux.

### 5.7 Action captions (`ActionCaptioner`, `Motion.actionCaptions`)

Events, in time order, within `[0, duration]`:
- **Click** (`down`, button `l` or `r`). Its `element` line (by click id) gives role, subrole and title; a `withheld` status means a secure field. Verb: left with `n = 1` "Click", left with `n ≥ 2` "Double-click", right "Right-click". Name: the title trimmed, cut to 39 characters plus `…` when over 40. Text, first match wins, role-specific forms only for a left single click:

| Element | Text |
|---|---|
| `withheld` | `<Verb> the password field` |
| `AXMenuItem`, `AXMenuBarItem` with a name | `Choose <name>` |
| `AXRadioButton` with subrole `AXTabButton`, or `AXTab`, with a name | `Open the <name> tab` |
| `AXCheckBox`, `AXSwitch` with a name | `Toggle <name>` |
| `AXPopUpButton`, `AXMenuButton` with a name | `Open the <name> menu` |
| `AXLink` with a name | `Open <name>` |
| `AXSearchField`, or subrole `AXSearchField` | `<Verb> the search field` |
| `AXTextField`, `AXTextArea`, `AXComboBox` | `<Verb> the text field` |
| any other role with a name | `<Verb> <name>` |
| no element, `none`, `timeout`, `skipped`, or no name | no caption |

- **Shortcut** (`key` line with ⌘ or ⌃): `Press <label>`, label = modifier glyphs in the order ⌃ ⌥ ⇧ ⌘ with no spaces, then the key: a character as is; named keys `↩ ⌤ ⇥ ⌫ ⌦ ⎋ ← → ↑ ↓ ↖ ↘ ⇞ ⇟`, `Space`, `F1`–`F12` (the Wave 1 badge's glyphs, copied into MotionCore's own `KeyGlyphs` table, Z21; a test lists every `TimelineKey.namedKeys` entry with its glyph, so a new named key fails until it has one). E.g. `Press ⌘S`, `Press ⇧⌘3`.
- **App:** the first caption, and the first one after a `focus` line naming another app than the previous `focus`, ends with ` in <app name>` (`Click Save in Keynote`) unless that makes it longer than 84 characters.

Timing (Z16): `start = max(event − 0.2, 0)`, provisional `end = start + 2.0`. The same text again within 2 s of the earlier cue's event extends the earlier cue to `event + 1.8` instead of making a new one. Then, in time order, a cue's end is cut to the next cue's start − `gap`, and a cue left shorter than 0.6 s is dropped. Kind `.action`.

Tests: every row; a privacy test feeding a timeline with a secure-field click, a text-field click and the Wave 1 privacy fixture's keys, asserting no text but the templates, titles and shortcut glyphs appears; app suffix rules; merging and dropping; ten clicks on different buttons 1 s apart give ten cues, each starting within 0.2 s of its click and none overlapping; ten 0.2 s apart give only the last click's cue (the others are cut below 0.6 s), starting within 0.2 s of its click, never seconds later (Z16); the key-glyph table (Z21).

### 5.8 Subtitles (`SubtitleWriter`, `Motion.subtitles`)

For each cue in order with non-empty text: `visible = cue.range ∩ trim`; skipped if `visible.duration < 0.2`. Index from 1; times `visible − trim.start` as `HH:MM:SS,mmm` (milliseconds rounded half up); the text's `captionLines` joined by `\n`; a blank line between cues; the file ends with one `\n`; no BOM (Z14). An edit with no cues gives the empty string. Golden `.srt` files in `Fixtures/`, compared byte for byte.

## 6. Architecture

| Target | Content |
|---|---|
| `MotionCore` (portable, motion-owned) | `Motion.swift` (`public struct Motion: MotionEngine`, `init()`); `Zoom/`: `ZoomRules`, `PointerPath`, `FastMotion`, `ZoomPlanner`, `CameraPath`; `Captions/`: `CaptionRules`, `CaptionDrafter`, `CaptionTimer`, `CaptionLineBreaker`, `ActionCaptioner`, `SubtitleWriter`; `Compose/`: `CaptionStyle`, `FrameComposer` |
| `Tests/MotionCoreTests/` | one suite per type; `Fixtures/`: timelines (`.timeline.jsonl`, Wave 1 format v1), golden plans (JSON of `[ZoomSegment]` without ids), golden display lists, golden `.srt` |

Nothing here imports anything but `Foundation`, `BugeyeCore` and `BugeyeFeatures`. No logging (pure code); callers log. Tests build timelines in memory with `TimelineFile.init(header:lines:)` (contracts A8).

**Fixture timelines**, written by hand or by a seeded generator in the tests, each with the plan it must give: `click-burst` (four toolbar clicks within 3 s → one 2× segment); `two-corners` (clicks at opposite corners 1 s apart → two segments joined by a pan); `far-apart` (clicks 10 s apart → two segments with a return to 1×); `fast-flick` (a 3000 pt/s flick then a click → zoom starts after the flick); `wide-element` (a click on a 1200 × 800 element → its frame ignored); `scroll-read` (clicks then scrolls inside → hold extended); `app-switch` (focus change mid-zoom → zoom ends); `retina-vs-1x` (the same gestures at 2× and 1× → same ranges, scales 2 and 1.5); `window-recording` (area lines); `pause-cut`; `break-after-click` and `break-before-click` (Z17); `ten-minute-demo` (seeded random, for the properties and timing); the Wave 1 privacy timeline.

## 7. Testing

All on Linux (`make test-core`); the `macos` job runs the same tests. There is nothing hardware-dependent here, so no probes.
- §5.1: each step function; every fixture's golden plan; the properties on 500 seeded random timelines.
- §5.2–5.4: the camera rules and continuity; following; Add Zoom (inside a segment, near the end, next to a segment, without a timeline).
- §5.5: drafting rules one test each; timing rules one test each (the minimum-duration push included); the seeded no-word-lost property; the 30-sentence line-break table.
- §5.6: goldens (the preview-sized caption included); balance; the build-time budget.
- §5.7: every template row, the privacy test, the app suffix, merging, the burst-of-clicks timing, the key-glyph table.
- §5.8: goldens byte for byte; trim clipping.
- `Motion` conforms to `MotionEngine` and each method is the function above (one test per method through the protocol).
- Speed: `zoomPlan` for a one-hour timeline (30 Hz moves, 2000 clicks) under 1 s in a debug build.

## 8. Done when

1. The contracts PR has merged and the session has checked §3's names against `main`. Branches `feat/wave2-motion-<slice>`; ledger `docs/ledgers/wave-2-motion.md`; sequencing and merging: contracts §9 (one PR at a time, `main` green first).
2. Every PR, marked ready, has green `linux` and `macos` and a `claude-review`; pushes batched.
3. The final review's Critical and Important findings are fixed, each with a test that failed first.
4. **Motion's last PR** is the one that completes `Motion` (every `MotionEngine` method implemented, every §7 test in); its description says so. The timeline's wiring PR waits for it (contracts §9).
5. No Mac batch or checklist of its own: the timeline's Mac batch and manual pass judge the plan and the captions on real recordings (timeline §9), and any tuning comes back here as a `feat/wave2-motion-tuning` PR with the changed `ZoomRules` or `CaptionRules` values.
