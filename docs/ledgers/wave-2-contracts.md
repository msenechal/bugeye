# Wave 2 contracts ledger

Plan: `docs/plans/2026-12-05-wave-2-contracts.md` · Spec: `docs/specs/2026-12-05-wave-2-contracts.md` · Branch: `feat/wave2-contracts` · PR: (draft, link added at first push)

Trust this file and `git log` over memory. Contract amendments after the merge (N2) add their ruling here only, and each affected epic copies it into its own ledger (Wave 1 K39).

## Tasks

| Task | Status | Commit | CI / notes |
|---|---|---|---|
| specs | done | cd8b38f | the five Wave 2 specs copied unchanged from `claude/bold-davinci-spj824` |

## Rulings

Plan rulings P1–P10 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

- Ruling: the branch was cut fresh from `origin/main` (`f655dcd`, after the Wave 1 wave-closing PR #32) and the five Wave 2 specs copied from `claude/bold-davinci-spj824` (`b682ed0`). The remote `feat/wave2-contracts` already existed, pointing at `b682ed0` (the spec branch's tip, cut before #32); it is replaced by this branch with `--force-with-lease`. Nothing is lost: `b682ed0` stays on `claude/bold-davinci-spj824`. (cost if wrong: none.)
- Ruling: the plan names the spec's shapes instead of copying their code (plan P1), and its code was written in the repository task by task rather than first in a scratch package (write-plan step 1). Every test was still run red before its implementation. (cost if wrong: low; the spec holds the exact shapes.)

## Waiting on user

Nothing.

## Backlog

Nothing yet.
