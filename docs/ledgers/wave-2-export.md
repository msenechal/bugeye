# Wave 2 export ledger

Plan: `docs/plans/2026-12-05-wave-2-export.md` · Spec: `docs/specs/2026-12-05-wave-2-export.md` · Branches: `feat/wave2-export-core`, `feat/wave2-export-compositor`, `feat/wave2-export-exporter`

Trust this file and `git log` over memory.

## Tasks

| Task | Status | Commit | CI / notes |
|---|---|---|---|
| 1 | done | (this commit) | plan and ledger |
| 2 | done | (next commit) | `ExportBudgetTests` seen failing on `cannot find 'ExportBudget' in scope`, then 12 passing |

## Rulings

Plan rulings P1–P11 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

- Ruling: the plan names the macOS shapes and tests instead of copying their code (plan P2), as the contracts plan did; macOS code is compiled by the `macos` job, through manual `workflow_dispatch` runs on the branch while a PR is a draft. (cost if wrong: low; more CI round trips.)

## Speed bars (X6)

Not measured yet.

## Waiting on user

Nothing.

## Backlog

Nothing yet.
