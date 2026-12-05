# Wave 2 captions ledger

Plan: `docs/plans/2026-12-05-wave-2-captions.md` · Spec: `docs/specs/2026-12-05-wave-2-captions.md` · Contracts: `docs/specs/2026-12-05-wave-2-contracts.md` (merged, PR #33) · Branches: `feat/wave2-captions-<slice>`

Trust this file and `git log` over memory.

## Tasks

| Task | Status | Commit | CI / notes |
|---|---|---|---|
| 1 | done | 9e392e7 | plan and ledger |
| 2 | done | 0238a68 | seen failing on the missing names; typed-throws `Task` closures crash the Linux compiler (plan Facts), tests return the failure |
| 3 | done | b695416 | tables green at once after the build; the private-key test failed first on a wrong word index in the test itself (fixed in the test) |
| 4 | done | 2d36c92 | seen failing on the missing names |
| 5 | done | f629ff2 | seen failing on the missing names; the keyframe count test failed on a wrong expected count (12, not 11) in the test |
| 6 | done | 7f0e902 | seen failing; rule 5's accepted case failed on a text over 84 characters in the test |
| 7–8 | done | 7fc8473 | seen failing on the missing names |

## Rulings

Plan rulings P1–P12 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

- Ruling: stacked PRs (plan table) are each opened against `main`; the later PR's diff includes the earlier one until it merges. GitHub's CI only runs on PRs to `main`, so stacking onto a branch would leave a PR without `linux`/`macos`. (cost if wrong: low; review reads a larger diff.)
- Ruling: `VocabularyStopWords` keeps the first 200 words of the frequency list; "open", "close" and "start" fell past 200, so a capitalised `Open` on screen is a term. UI verbs as terms are harmless: `forClaude` sends them only when spoken, and spelling them as on screen is what cleanup wants. (cost if wrong: none.)

## Answers settled on the SDK (S13, S24)

To be filled by PR 3 from the `macos` job.

## Waiting on user

Nothing yet.

## Backlog

Nothing yet.
