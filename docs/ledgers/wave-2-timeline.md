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
| 8 | done | 1a88a17 | seen failing on the missing names; `TimelineWindowLayout` added (the macOS minimum-size check needs portable heights) |

## Rulings

Plan rulings P1–P12 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

Copied from the contracts ledger (Wave 1 K39):
- Ruling (contracts): A7 copies the source's identity attribute with the rest, then applies `identity`; `.keep` would give an export the source's `CaptureID`. Every timeline delivery passes `.new(id)` and a test checks it. (cost if wrong: two files sharing one id.)

- Ruling: `TimelineTime` adds a nanosecond before truncating, so 2.3 s reads `0:02.3` (2.3 × 10 is 22.999… in `Double`). (cost if wrong: none.)
- Ruling: `<n> %` in the stage and export lines is the whole percent truncated and clamped to 0…100 (NaN reads 0): `Exporting… 100 %` appears only when done. (cost if wrong: none.)
- Ruling: the view zoom is capped at 64× fit (`TimelineLayout.maximumZoom`); the spec names no limit. (cost if wrong: none.)
- Ruling: a block's edge zone is 6 pt or a third of its width, whichever is smaller, so a narrow block can still be moved by its middle; touching edges at equal distance resolve to the block under the pointer. (cost if wrong: low.)
- Ruling: the summary's `<duration>` uses `MediaTime.text` (`01:15`), as the spec says, though the window's clock uses `TimelineTime`. (cost if wrong: none.)

## Waiting on user

Nothing yet.

## Backlog

Nothing yet.
