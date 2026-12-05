# Wave 2 Motion ledger

Plan: `docs/plans/2026-12-05-wave-2-motion.md` · Spec: `docs/specs/2026-12-05-wave-2-motion.md` · Contract: `docs/specs/2026-12-05-wave-2-contracts.md`

Trust this file and `git log` over memory.

## Tasks

| Task | Status | Commit | CI / notes |
|---|---|---|---|
| 1 | done | 90f94fc | plan and ledger |
| 2–4 | done | 860797d | test support, `ZoomRules`, `PointerPath`, `ZoomInputs`, `FastMotion`; seen failing on the missing names |
| 5 | done | 0985655 | `ZoomPlanner`; step tests seen failing on the missing names; goldens recorded and checked by hand (see rulings) |
| 6–7 | done | see `git log` | `CameraPath`, Add Zoom; see the ruling on test order |
| 8–13 | done | b67ac15 | captions (PR 2, `feat/wave2-motion-captions`, stacked on PR 1); every test file seen failing on the missing names first; then 2 tests failed on the code, see rulings |
| 14–16 | done | eec0429 | composer and `Motion` (PR 3, `feat/wave2-motion-composer`, stacked on PR 2); tests seen failing on the missing names, then `midEase` failed on a wrong expected value in the test (fixed, see rulings) |

## Rulings

Plan rulings P1–P13 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

- Ruling: spec §8.1's check: every name in spec §3 is on `main` at `76f969f` (see the plan's Facts). (cost if wrong: none.)

- Ruling: plan P4 widened while executing. The first version cleared only the ease `(start, start + E)`, which let a zoom ease in before a flick that ended on the click (`fastMotionThroughTheClickDelaysTheStartPastIt` failed: the ease ended before the flick began, then the camera zoomed while the pointer flew in). Step 5's own words cover `[start, firstAnchor]`, so the loop now clears `(start, max(start + E, firstAnchor))`. (cost if wrong: low; a zoom after an approach flick starts at the flick's end, as the `fast-flick` fixture asks.)
- Ruling: `FastMotion.intervals` walks the samples with a running path length instead of calling `speed(at:)` per sample: the one-hour timeline took 17 s before (debug, Linux). `FastMotionAgreementTests` checks on 50 random paths that both read the same fast samples. `ZoomPlanner` searches its sorted breaks and intervals by bisection for the same reason; the hour now plans in about 0.3 s. (cost if wrong: none.)
- Ruling: golden plans were recorded with `BUGEYE_RECORD_GOLDENS=1`, then read by hand against each fixture's arithmetic (e.g. `click-burst` [1.0, 6.6] × 2: first click 2.0 − 0.3 − 0.7, last click 4.4 + 1.5 + 0.7; `app-switch` ends at the focus line 4.0 + 0.7). A mutated golden fails its test. (cost if wrong: low.)
- Ruling: `two-corners`' first segment follows the pointer (the pointer leaves its viewport for about 0.9 s on its way to the second corner, more than `followOutside`). The spec's rules give that; the pan then starts from the followed centre. (cost if wrong: low; the manual pass judges it, tuning is `ZoomRules`.)
- Ruling: `CameraPath`'s and Add Zoom's tests were written right after their code, not before (a slip in the TDD order). Each was then shown able to fail: with pans disabled and following made instant, 330 issues across the camera suite. (cost if wrong: low.)
- Ruling: the continuity check (Z18) reads the ease or pan in progress at both ends of each 60 Hz step and takes the larger bound, since a step can cross from a hold into an ease; while following, it adds the followed centre's own step over that interval, which is the spec's `(1 − e^(−1/(60τ)))` × distance to the target. (cost if wrong: low.)
| review | done | — | fresh final review of PR #40: 0 Critical, 3 Important, 5 Minor |
| I1–I3, M1, M4 | done | (this commit) | each test seen failing first (4 tests, 6 issues) |

- Ruling (final review I1, Important): a break at or after the first click drops or cuts the segment even when a flick moved `start` past it; before, a focus line 50 ms after a click that ended a flick was ignored and the zoom ran into the other app. (cost if wrong: none.)
- Ruling (final review I2, Important): a break at the click's own millisecond is "after" it (P5), so the cluster is dropped instead of starting at the break. (cost if wrong: low; such a click gets no automatic zoom.)
- Ruling (final review I3, Important): P8 revised: an empty `pointSize` plans nothing and Add Zoom returns nil, since `normalized()` clamps focus to the empty point size anyway; the contract fills `pointSize`. The composer (PR 3) still draws the frame whole. (cost if wrong: low.)
- Ruling (final review M1, M4): the continuity check excepts only `pause` lines; Add Zoom refuses a non-finite duration. M2 (the order test can't fail), M3 (linear scans in `range()`, fine at 0.3 s an hour) and M5 (following before the first sample pulls toward the centre) are minor and go to `Backlog`.
- Ruling (PR 2): the 30-sentence line-break table's expected values come from an independent Python script of §5.5's score (not from the Swift code); three hand-guessed score-term cases were wrong and were replaced by cases built so each term alone decides (`eachScoreTermDecides`). (cost if wrong: none.)
- Ruling (PR 2): any `focus` line naming a different app than the last one, the first included, makes the next caption carry ` in <name>` (`withoutAnEarlierFocusLineTheFirstCaptionHasNoApp` failed on a first version that skipped the first focus line after a caption). A caption with no earlier `focus` line has no suffix (P11). (cost if wrong: low.)
- Ruling (PR 2): the privacy test builds the Wave 1 privacy timeline's events with the shortcuts a second apart, so every action cue survives Z16's cut; with TimelinePrivacyTests' 50 ms spacing only the last shortcut's cue would remain. (cost if wrong: none.)
- Ruling (PR 3): composer goldens were recorded with `BUGEYE_RECORD_GOLDENS=1` and checked against explicit assertions in their tests (frame rects for base, corner and far-corner zooms and the mid-ease; the 1080p caption's font 49, baselines 999.52 and 934.82, box bottom at 0.94 × Oh; the preview's boxes = the 2880p export's ÷ 4). `midEase`'s first expected x offset was doubled by mistake in the test; the code was right (160 pt × 2 px/pt × 4/3). (cost if wrong: none.)
- Ruling (PR 3): the 200 ms budget measures building a composer (camera samples and caption layouts) for a 10-minute edit with 60 zooms and 300 two-line cues. (cost if wrong: low.)
- Ruling (PR #43 final review I1, Important): Z20 pushes no longer chain. When a pushed start would pass the span's last word end + linger, or leave no room before the end, the span joins the previous cue if the joined text fits 84 characters. Twenty one-word spans 0.15 s apart used to drift 1.6 s late and lose 12 cues; a 500-seed random-span test (1–3 words a span) now checks no cue under 0.3 s, no overlap, `normalized()` drops none, every word is in a cue, and the cue holding a span's last word starts by that word's end + linger. The final clamp now only moves a start earlier and compares with a 1e-9 slack (a float-short 0.3 s cue was pushed later). (cost if wrong: low; a burst of tiny spans reads as one cue.)
- Ruling (PR #43 final review I2, Important): the app suffix goes on the first action cue that survives the cut in each app epoch, so a dropped first cue no longer takes the app name with it; repeats merge only within one epoch. (cost if wrong: none.)
- Ruling (PR #43 final review M1): caption whitespace collapses per Unicode scalar, keeping a combining mark after a space, as the contract's `captionText` does. M2 (sentence end hidden by an empty word or a closing quote), M3 (the fallback may drop text after a short first word; spec-literal) and M4 (test notes) go to `Backlog`.
- Ruling (PR #45 final review I1, Important): the caption line pitch is `max(1.3 f, upper descent + lower ascent + 0.24 f)`, so line boxes touch at most. With Core Text's SF metrics (about 0.95 f + 0.24 f) the spec's fixed 1.3 f made the two 75 % boxes overlap by about 6.5 px at 1080p, a darker band. `FakeTextMeasurer`'s boxes (1.24 f) are unchanged, so every golden still holds; `twoLineBoxesNeverOverlapWithTallMetrics` uses SF-like metrics. (cost if wrong: low; two-line captions sit about 0.13 f taller.)
- Ruling (PR #45 final review M1): the frame rect's y uses the height's own pixels-per-point (`pixelSize.height ÷ pointSize.height`); equal to the spec's single `ppp` when the aspects match, and correct by a few pixels when they don't. (cost if wrong: none.)
- Ruling (PR #45 final review M4): a `captionScaleHeight` below 1 px counts as nil (a caller bug would otherwise give a 10 000 px font). M2 (an output aspect unlike the source's draws the frame pinned top; spec-literal, exports keep the aspect), M3 (shrink may stay a hair wide with a non-linear measurer) and M5 (the preview test compares boxes, not text origins) go to `Backlog`.

## Waiting on user

Nothing.

## Backlog

- PR #45 final review M2: an output whose aspect differs from the source's draws the frame width-fitted, pinned to the top (spec §5.6's `k = Ow ÷ Vp.width`); exports should keep the source aspect.
- PR #45 final review M3: the caption shrink stops after 4 passes; a non-linear measurer may leave a line a few pixels over 0.9 × Ow.
- PR #45 final review M5: the preview-sized caption test compares box corners only, not text origins and font sizes.

- PR #43 final review M2: `CaptionDrafter`'s sentence-end and comma checks read only `w[i−1]`; an empty word or `done.)` hides them.
- PR #43 final review M3: the line-break fallback after a short first word ("hi" + a 50-character word) shows 2 + 41 characters; the first 42 would show more. Spec-literal today.
- PR #43 final review M4: no test for a focus line between merged repeats beyond the epoch test, nor an event exactly at `duration`.

- PR #40 final review M2: add a test comparing `CameraPath`'s samples with its exact evaluation, so a follow regression shows.
- PR #40 final review M3: `ZoomPlanner.range` filters breaks and walks fast intervals linearly; use `Sorted`.
- PR #40 final review M5: following before the first pointer sample targets the area's centre; `trackedPoint` would avoid it.
