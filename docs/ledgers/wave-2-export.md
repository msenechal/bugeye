# Wave 2 export ledger

Plan: `docs/plans/2026-12-05-wave-2-export.md` · Spec: `docs/specs/2026-12-05-wave-2-export.md` · Branches: `feat/wave2-export-core`, `feat/wave2-export-compositor`, `feat/wave2-export-exporter`

Trust this file and `git log` over memory.

## Tasks

| Task | Status | Commit | CI / notes |
|---|---|---|---|
| 1 | done | 3acc73f | plan and ledger |
| 2 | done | 0893837 | `ExportBudgetTests` seen failing on `cannot find 'ExportBudget' in scope`, then 12 passing |
| PR 1 | ready | #36 | linux, macos, review green on 4adeb3a; claude-review: 1 Minor (Int64 trap) |
| review fix | done | 0a42f26 | estimates saturate; `hugeInputsSaturateInsteadOfTrapping` crashed first |
| final review | done | 9123a23 | fresh review: 0 Critical, 0 Important, 6 Minor; claude-review's second pass: 3 Minor (overlapping). Fixed M2 (deadline capped at a year), M3 (sub-2 px source kept), M4 (negative GIF side), M5 (test name), docs (test count 16); the three new tests failed first (compile on `maximumDeadline`, then values) |

| 3–6 | done | 9d96f4f | PR 2 (#42). Not compiled here; manual macos runs 47527670303 (red: a test missed `import RecordingCore`), 47528010853 (green: every Export test ran, the H.264-gated ones included) |
| PR 2 review | done | (this commit) | fresh final review: 0 Critical, 1 Important, 8 Minor. I1's test (`theTailPastTheLastVideoFrameStillDraws`) passed before the fix on run 47530994536, see ruling |

## Rulings

Plan rulings P1–P11 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

- Ruling: the plan names the macOS shapes and tests instead of copying their code (plan P2), as the contracts plan did; macOS code is compiled by the `macos` job, through manual `workflow_dispatch` runs on the branch while a PR is a draft. (cost if wrong: low; more CI round trips.)

- Ruling (claude-review on #36, Minor): `ExportBudget`'s byte estimates saturate at `Int64.max` instead of trapping on huge sizes; `hugeInputsSaturateInsteadOfTrapping` crashed first. (cost if wrong: none.)

- Ruling (final review M2): `ExportBudget.deadline` is capped at a year (`maximumDeadline`), so a broken huge duration can't overflow PR 3's clock instant (`Duration.seconds(4e20)` traps). (cost if wrong: none.)
- Ruling (final review M3, claude-review): `previewSize` never exceeds a source side under 2 px (the 2 px floor yields to the source). (cost if wrong: none.)
- Ruling (final review M6): `mp4Bytes` with a negative finite trim counts nothing and with a non-finite trim counts the whole source; kept, since the exporter normalises the edit first (P4). (cost if wrong: none.)

- Ruling (PR #42 final review I1): a composition request without a source frame (the asset's tail when audio outlasts video) draws the last source frame again instead of failing; with none yet, it fails as before. Its test passed before the fix on the hosted runner (AVFoundation didn't send such a request there), so it stays as a regression guard and the fallback as a cheap defence. (cost if wrong: low; one repeated frame at the end of a preview or export.)
- Ruling (PR #42 final review M2): `preview frame <ms> ms` is logged for the preview's composition only (`ComposerInstruction.isPreview`), not for exports. (cost if wrong: none.)
- Ruling (PR #42 final review M3): the frame duration is 1 ÷ the nominal rate rounded to whole frames per second (59.94 → 1/60), so the composition's frame grid has a whole timescale. (cost if wrong: low; a 29.97 fps source gets one composed frame in ~1000 at a slightly different time.)
- Ruling (PR #42 final review M4): `FrameCompositor.compose` scales a list whose size differs from the buffer, instead of drawing it clipped; never the case when `renderSize == composer.outputSize`. (cost if wrong: none.)
- Ruling (PR #42 final review M5): `FrameSourceImages.cgImage` returns nil when the BT.709 re-tag fails (the request fails) rather than drawing an untagged image. `colorSpace` stays computed (`CGColorSpace(name:)` returns a cached instance). (cost if wrong: low.)
- Ruling (PR #42 final review M6): `SyntheticMovie` cancels its writer when an append fails. (cost if wrong: none.)
- Ruling (PR #42 final review M1): `PreviewComposition.update`'s newest-wins rule has no test: the start order of two concurrent calls can't be fixed from a test without a builder seam. (cost if wrong: low; an older composition could stick until the next edit.)

## Speed bars (X6)

Not measured yet.

## Waiting on user

Nothing.

## Backlog

Nothing yet.
