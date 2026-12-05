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
| final review | done | (next commit) | fresh review: 0 Critical, 0 Important, 6 Minor; claude-review's second pass: 3 Minor (overlapping). Fixed M2 (deadline capped at a year), M3 (sub-2 px source kept), M4 (negative GIF side), M5 (test name), docs (test count 16); the three new tests failed first (compile on `maximumDeadline`, then values) |

## Rulings

Plan rulings P1–P11 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

- Ruling: the plan names the macOS shapes and tests instead of copying their code (plan P2), as the contracts plan did; macOS code is compiled by the `macos` job, through manual `workflow_dispatch` runs on the branch while a PR is a draft. (cost if wrong: low; more CI round trips.)

- Ruling (claude-review on #36, Minor): `ExportBudget`'s byte estimates saturate at `Int64.max` instead of trapping on huge sizes; `hugeInputsSaturateInsteadOfTrapping` crashed first. (cost if wrong: none.)

- Ruling (final review M2): `ExportBudget.deadline` is capped at a year (`maximumDeadline`), so a broken huge duration can't overflow PR 3's clock instant (`Duration.seconds(4e20)` traps). (cost if wrong: none.)
- Ruling (final review M3, claude-review): `previewSize` never exceeds a source side under 2 px (the 2 px floor yields to the source). (cost if wrong: none.)
- Ruling (final review M6): `mp4Bytes` with a negative finite trim counts nothing and with a non-finite trim counts the whole source; kept, since the exporter normalises the edit first (P4). (cost if wrong: none.)

## Speed bars (X6)

Not measured yet.

## Waiting on user

Nothing.

## Backlog

Nothing yet.
