# Wave 2 Motion ledger

Plan: `docs/plans/2026-12-05-wave-2-motion.md` · Spec: `docs/specs/2026-12-05-wave-2-motion.md` · Contract: `docs/specs/2026-12-05-wave-2-contracts.md`

Trust this file and `git log` over memory.

## Tasks

| Task | Status | Commit | CI / notes |
|---|---|---|---|
| 1 | done | 90f94fc | plan and ledger |
| 2–4 | done | 860797d | test support, `ZoomRules`, `PointerPath`, `ZoomInputs`, `FastMotion`; seen failing on the missing names |
| 5 | done | 0985655 | `ZoomPlanner`; step tests seen failing on the missing names; goldens recorded and checked by hand (see rulings) |
| 6–7 | done | (this commit) | `CameraPath`, Add Zoom; see the ruling on test order |

## Rulings

Plan rulings P1–P13 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

- Ruling: spec §8.1's check: every name in spec §3 is on `main` at `76f969f` (see the plan's Facts). (cost if wrong: none.)

- Ruling: plan P4 widened while executing. The first version cleared only the ease `(start, start + E)`, which let a zoom ease in before a flick that ended on the click (`fastMotionThroughTheClickDelaysTheStartPastIt` failed: the ease ended before the flick began, then the camera zoomed while the pointer flew in). Step 5's own words cover `[start, firstAnchor]`, so the loop now clears `(start, max(start + E, firstAnchor))`. (cost if wrong: low; a zoom after an approach flick starts at the flick's end, as the `fast-flick` fixture asks.)
- Ruling: `FastMotion.intervals` walks the samples with a running path length instead of calling `speed(at:)` per sample: the one-hour timeline took 17 s before (debug, Linux). `FastMotionAgreementTests` checks on 50 random paths that both read the same fast samples. `ZoomPlanner` searches its sorted breaks and intervals by bisection for the same reason; the hour now plans in about 0.3 s. (cost if wrong: none.)
- Ruling: golden plans were recorded with `BUGEYE_RECORD_GOLDENS=1`, then read by hand against each fixture's arithmetic (e.g. `click-burst` [1.0, 6.6] × 2: first click 2.0 − 0.3 − 0.7, last click 4.4 + 1.5 + 0.7; `app-switch` ends at the focus line 4.0 + 0.7). A mutated golden fails its test. (cost if wrong: low.)
- Ruling: `two-corners`' first segment follows the pointer (the pointer leaves its viewport for about 0.9 s on its way to the second corner, more than `followOutside`). The spec's rules give that; the pan then starts from the followed centre. (cost if wrong: low; the manual pass judges it, tuning is `ZoomRules`.)
- Ruling: `CameraPath`'s and Add Zoom's tests were written right after their code, not before (a slip in the TDD order). Each was then shown able to fail: with pans disabled and following made instant, 330 issues across the camera suite. (cost if wrong: low.)
- Ruling: the continuity check (Z18) reads the ease or pan in progress at both ends of each 60 Hz step and takes the larger bound, since a step can cross from a hold into an ease; while following, it adds the followed centre's own step over that interval, which is the spec's `(1 − e^(−1/(60τ)))` × distance to the target. (cost if wrong: low.)

## Waiting on user

Nothing.

## Backlog

Nothing yet.
