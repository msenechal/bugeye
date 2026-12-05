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

- Ruling (final review of #38, I1 Important): a chunk boundary could cut a secret in two (`card 4111 1111 | 1111 1111`, `password: | hunter22`), and each half was sent unredacted. `CleanupChunk` gains `flagged` (global indices), which `CleanupChunker.chunk` fills by reading the chunk with 16 words of context on each side; the Claude cleaner redacts and restores with those flags plus its own. Test `aSecretSplitAcrossChunksIsRedactedInBoth` failed first. (cost if wrong: none.)
- Ruling (final review of #38, I2 Important): three validator rules had tests that passed with the rule deleted. Each rule now has a case that breaks only it; checked by deleting each rule in turn (run length, share, 84 characters, 40 words: each fails exactly its own test). (cost if wrong: none.)
- Ruling (final review of #38, M1): stale `R4`/`R6`/`R2` references corrected to plan rulings P4, P6, P2. M4's two untested redaction paths (a draft text with no flagged word, two placeholders in one span) now have tests. (cost if wrong: none.)

## Answers settled on the SDK (S13, S24)

To be filled by PR 3 from the `macos` job.

## Waiting on user

Nothing yet.

## Backlog

- (#38 review M2) Spoken forms of secrets aren't flagged: `my password is hunter22`, `morgan at example dot com`, `sk dash ant …`. design/07's rules need `:` or `=`; S7 names only those rules. A transcript-only rule (`password|passcode|pin` followed by a value, a spoken-email shape) would close it.
- (#38 review M3) `forClaude`'s fuzzy match lets short on-screen names through (`Mike` when "like" is said: distance 1 at length 4, as §5.3 allows). Consider an exact normalised match under 6 characters.
- (#38 review M5) A single-word element title that isn't name-like (`inbox`) isn't kept, though §5.3 keeps titles of up to 4 words whole; harmless for spelling.
- (#38 review M6) Ranking ties sort case-sensitively (`Zebra` before `apple`).
