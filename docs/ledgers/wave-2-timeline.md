# Wave 2 timeline ledger

Plan: `docs/plans/2026-12-05-wave-2-timeline.md` · Spec: `docs/specs/2026-12-05-wave-2-timeline.md` · Contracts: `docs/specs/2026-12-05-wave-2-contracts.md`

Trust this file and `git log` over memory.

## Tasks

| Task | Status | Commit | CI / notes |
|---|---|---|---|
| 1 | done | (this commit) | plan and ledger |

## Rulings

Plan rulings P1–P12 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

Copied from the contracts ledger (Wave 1 K39):
- Ruling (contracts): A7 copies the source's identity attribute with the rest, then applies `identity`; `.keep` would give an export the source's `CaptureID`. Every timeline delivery passes `.new(id)` and a test checks it. (cost if wrong: two files sharing one id.)

## Waiting on user

Nothing yet.

## Backlog

Nothing yet.
