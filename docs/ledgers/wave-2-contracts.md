# Wave 2 contracts ledger

Plan: `docs/plans/2026-12-05-wave-2-contracts.md` · Spec: `docs/specs/2026-12-05-wave-2-contracts.md` · Branch: `feat/wave2-contracts` · PR: https://github.com/msenechal/bugeye/pull/33

Trust this file and `git log` over memory. Contract amendments after the merge (N2) add their ruling here only, and each affected epic copies it into its own ledger (Wave 1 K39).

## Tasks

| Task | Status | Commit | CI / notes |
|---|---|---|---|
| specs | done | cd8b38f | the five Wave 2 specs copied unchanged from `claude/bold-davinci-spj824` |
| 1 | done | af59549 | plan and ledger |
| 2 | done | 43d3118 | seen failing on the missing names; draft PR #33 |
| 3 | done | 949368f | seen failing; then `aTrimShorterThanTheMinimum…` failed on 4.1 − 4, see ruling |
| 4–6 | done | 9fa782d | one commit for the three seams; each test file seen failing on its missing names |
| 7, 8, 10 | done | 02795d6 | A1, A2, A8 in one commit; seen failing; `encodesObjectKeysSorted…` failed on Linux, see ruling |
| 9 | done | 111be09 | A7; seen failing on the missing parameter; Linux tests use `FakeFileMetadataStore` |
| 11–12 | done | 1edf01a | fakes and `ProbeOverride`; seen failing on the missing names |
| 13 | done | 9af68c0 | 28 new self-test cases, 11 seen failing before the script changed |
| 14–15 | done | e15f502 | A3, A4: not compiled here, the macOS job is the check |
| A7 xattr | done | dfa2122 | real-xattr A7 test in `MacAdaptersTests` (spec §7 puts A7 on macOS CI); not compiled here |

| CI | re-run | dfa2122 | the ready-for-review runs were cancelled by the same push's skipped draft runs (one concurrency group); re-ran 47522642360, 47522642481, 47522642402. claude-review: no findings |
| review | done | (see rulings) | fresh final review: 0 Critical, 2 Important, 7 Minor |
| I1 | done | 8c086d7 | combining mark after whitespace broke idempotence; test failed first (3 of 5 cases) |
| I2 | done | e27918c | restore-on-failure on real xattrs; not compiled here, the macos job runs it |
| M2, M5 | done | 6e47dd7 | ownership self-test failed first (3 cases); M5's test passed at once (it pins correct code) |

## Rulings

Plan rulings P1–P10 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

- Ruling: the branch was cut fresh from `origin/main` (`f655dcd`, after the Wave 1 wave-closing PR #32) and the five Wave 2 specs copied from `claude/bold-davinci-spj824` (`b682ed0`). The checkout showed a stale `origin/feat/wave2-contracts` ref at `b682ed0`; a fetch found no such remote branch, so the first push created it and nothing was overwritten (a force push was never made). (cost if wrong: none.)
- Ruling: the plan names the spec's shapes instead of copying their code (plan P1), and its code was written in the repository task by task rather than first in a scratch package (write-plan step 1). Every test was still run red before its implementation. (cost if wrong: low; the spec holds the exact shapes.)

- Ruling: `normalized()` compares every minimum (`minimumTrim`, `ZoomSegment.minimumDuration`, `CaptionCue.minimumDuration`) with a 1e-9 slack (`RecordingEdit.tolerance`). A 0.1 s trim typed as 4.0…4.1 is 0.0999… in `Double` and was refused; `RecordingEditToleranceTests` failed first on a 0.7…1.7 zoom. Idempotence is unaffected (values aren't changed). (cost if wrong: low; a range shorter than its minimum by under a nanosecond is kept.)
- Ruling: plan P9 corrected. `JSONValue` fills its keyed container in sorted key order, but `JSONEncoder` on Linux keeps no keyed-container order, so a stable body comes from `.sortedKeys`, which `AnthropicWire` already sets. The spec's "encodes object keys sorted" holds for every body the wire sends; the doc comment says so and the test encodes with `.sortedKeys`. (cost if wrong: low; a caller encoding a `JSONValue` with a bare `JSONEncoder` gets keys in hash order.)
- Ruling: the AI tests' private structural-JSON helper (`Tests/AICoreTests/Support.swift`) is renamed `ParsedJSON`, so `JSONValue` names only the contract type in AICoreTests. Test-only. (cost if wrong: none.)
- Ruling: A7 copies `other`'s identity attribute with the rest (it is preserved), then applies `identity`; so `.keep` gives the moved file `other`'s ID. The doc comment says to pass `.new(id)` unless sharing is meant; the timeline's delivery passes `.new` (spec §3 A7's test does too). (cost if wrong: low; a caller passing `.keep` would make two files share one capture ID.)
- Ruling: A7's tests run on Linux against `FakeFileMetadataStore` (inode-keyed, so moves and cross-volume copies behave), and `Tests/MacAdaptersTests/CaptureFileWriterXattrTests.swift` repeats the core case on real xattrs with `XattrMetadataStore`, same volume and simulated cross-volume, as spec §7 asks. (cost if wrong: none.)
- Ruling: `FakeMotionEngine.Call`, `FakeSpeechTranscriber.Call` and the fakes' recorded fields (`calls`, `times`, `requests`, `jobs`) are the fakes' own API, not named by the spec. (cost if wrong: none; epics may extend their fakes' records with an amendment.)
- Ruling: CI state at the time of marking ready: `main` (`f655dcd`) is red on `macos` (BugeyeAppTests signal 11 after its tests pass; PR #34 fixes it). Per N15 nothing merges until `main` is green; if this PR's `macos` job hits the same signal-11 crash, it is that bug, noted here and on the PR, not chased. (cost if wrong: none.)

- Ruling (final review I1, Important): `captionText` collapses whitespace per Unicode scalar and cuts long text at the last whitespace `Character`. Splitting per `Character` dropped a combining mark that fused with the joining space on the second pass, breaking N4's idempotence. (cost if wrong: none.)
- Ruling (final review I2, Important): A7's restore-on-failure also runs on real xattrs (`CaptureFileWriterXattrTests.onFailureTheSourceIsRestored`). (cost if wrong: none.)
- Ruling (final review M2): spec §6 says a Wave 2 epic's path "fails on any branch but that epic's". `ownership.sh` now also checks non-epic branches (amendments, the wave-closing PR, `fix/…`, `claude/…`) for Wave 2 epic paths; only `feat/wave2-contracts` itself, which creates them, is exempt. The `feat/wave2-contracts` prefix now matches only exactly or with `-`. Wave 1's rule for non-epic branches is otherwise unchanged. (cost if wrong: low; a cross-cutting fix branch touching an epic folder must now be that epic's branch or an amendment that stays out of it.)
- Ruling (final review M3): in `normalized()`, "the previous one" is the last segment or cue kept, not the previous one in sorted order: a segment pushed too short and dropped doesn't push the next one (tested by `aSegmentPushedTooShortIsDroppedAndTheNextComparesWithTheLastKept`). (cost if wrong: low; the alternative differs only when a pushed item is dropped.)
- Ruling (final review M1, M4, M6, M7): kept as is and moved to `docs/backlog.md` (this PR is contract, so it may write the backlog). (cost if wrong: low.)

- Ruling (amendment `feat/wave2-contracts-captions-services`, for the captions wiring PR): `AppServicesTests.theContextHoldsTheOneClaudeClientAndCaptionsAreUnavailable` asserted `app.captions is UnavailableCaptions`, which the captions wiring PR makes false by design (§4.7), and the test is contract. It becomes `theContextHoldsTheOneClaudeClientAndKeepsTheCaptionsPipeline`: the client identity checks stay, and the pipeline check is one that holds before and after the wiring (a cancelled `prepare` returns `CaptionResult.cancelled`, N26). Test only. (cost if wrong: low; the "unavailable until wired" fact is no longer pinned, and the captions wiring's own tests pin the real pipeline.)

## Waiting on user

Nothing.

## Backlog

Nothing yet.
