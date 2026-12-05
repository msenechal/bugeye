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

## Contract amendments

### CI speed (`feat/wave2-contracts-ci-speed`, PR #54)

Plan: `docs/plans/2026-12-05-wave-2-contracts-ci-speed.md`. Touches only contract paths (workflows, `Makefile`,
`scripts/`, this ledger, the plan); no epic folder and no test. Measured by `workflow_dispatch` runs on the branch
(job time, from the Actions API).

| Run | Configuration | `macos` job | `linux` job | Notes |
|---|---|---|---|---|
| 47556154120 / 47556154110 | baseline (`main`) | 379 s | 178 s | build 65, tests 145, bundle 89, release symbols 63 |
| 47558228432 / 47558230797 | this branch, `clean: true` (no cache) | 307 s | 143 s | build+tests 197, bundle 62, release symbols **17**, save 16 |
| 47558784388 / 47558786469 | warm cache, no source change | 203 s | 77 s | restore 14 / 5, build 42, tests 76, bundle 11, symbols 16, save 17 / 14 |
| 47559216378 / 47559218581 | warm cache, BugeyeCore interface change (probe) | 209 s (red, as meant) | red, as meant | build 70; `bugeyeCoreModuleLinks` failed on both: the change was compiled in |
| 47560735617, 47561342384, 47561741486 / 47560737704, 47561344572, 47561743322 | **final configuration, warm** (3 runs) | 220, 218, 206 s (195, 188, 205 without the save PRs skip) | 89, 69, 78 s | median 218 s / 78 s, worst 220 s / 89 s |
| 47561547420 / 47561547398 | final configuration, PR run, no cache yet (`main` has none) | 504 s | 130 s | build 234 s on a slow runner; `main`'s own runs this afternoon took 256–492 s (median ~430) |
| 47560737247 | PR run, no cache | red | — | `AXPointReaderTests.aRealQueryReturnsWithinItsDeadline` took 2.15 s against its 2 s wall-clock bound (Recording's test, see the PR); the next run on the same code was green |
| 47559608091 → 47560249772 | + SwiftPM user cache (experiment, reverted) | 390 cold → 181 warm | — | the user cache is 92 KB; the first `swift` call still spends ~21 s before building |

- Ruling: release builds use their own scratch path, `.build/release-scratch` (`scripts/bundle.sh`,
  `scripts/check-release-symbols.sh`). With one `.build`, every debug build makes the next release build
  recompile most modules: reproduced on Linux (release 24 s → debug 0.7 s → release 18 s, every time) and seen on
  `main` (the release-symbol check's release build took 43 s right after the bundle's). Measured: the check went
  from 63 s to 17 s cold and 16 s warm. Local `make bundle` benefits too. (cost if wrong: none; ~300 MB more disk
  on a Mac that builds both.)
- Ruling: `make build` is `swift build --build-tests`, so the code and the test targets build in one invocation
  and `make test` then builds nothing (2.5 s). Measured: build + tests 197 s against 210 s. `make test` is
  unchanged. (cost if wrong: low; a local `make build` also builds the tests.)
- Ruling: CI caches `.build` with `actions/cache/restore@v5` and `actions/cache/save@v5`, key
  `<os>-build-v1-<toolchain>-<sha>`, restore key `<os>-build-v1-<toolchain>-` (macOS: Xcode version and build plus
  arch; Linux: the image). Only pushes to `main` and manual runs save: pull requests restore `main`'s newest and
  never write (no cache churn, no PR-made cache that `main` could read). Sizes: 288 MB macOS, 106 MB Linux; restore
  10–15 s macOS, 5 s Linux; save 10–19 s, paid only by `main` and manual runs. A manual run with `clean: true`
  builds from scratch; bumping `v1` drops every cache. (cost if wrong: see the next ruling.)
- Ruling: a restored cache is incremental and exact because `scripts/ci-mtimes.sh` first sets every tracked
  file's mtime from its git blob hash (≈50 bits; dates 2001–2009). An unchanged file keeps its stamp, a changed
  file or a revert gets another, so the build sees exactly the files that differ from the cached commit. Checked
  on Linux (touch-all rebuilds; stamping twice builds nothing; one edited file's `.o` holds the new symbol and
  reverting it recompiles it) and on CI with a probe commit (7acf04e, reverted) that changed `BugeyeCoreModule`:
  both jobs compiled it in and `bugeyeCoreModuleLinks` failed. The revert is the other direction (an *older*
  stamp than the cached output): runs 47560735617 and 47560737704 restored the probe's cache
  (`…-7acf04e…`), recompiled the reverted file and `bugeyeCoreModuleLinks` passed. So a changed stamp counts as a
  change, not only a newer one (claude-review of #54). This is the same trust as a local incremental
  build. If a stale build is ever suspected: a manual run with `clean: true`, or bump the key's `v1`.
  (cost if wrong: medium; an incremental-build bug could hide a failure until the next clean build. Every
  toolchain or image change starts clean, and the probe shows dependents are rebuilt.)
- Ruling: documentation-only changes (every changed path under `docs/`, `design/`, or a Markdown file at the root)
  skip the build and tests; `macos` and `linux` still run and report success, ownership and guards always run, and
  manual runs always build (`scripts/ci-scope.sh`; anything it can't work out means "run everything"). No test or
  script reads those paths (checked with grep). Frequency: 2 of the last 53 merges to `main`; for pull requests
  only spec, plan and checklist PRs. A skipped `macos` takes ~20 s instead of ~3–6 min. (cost if wrong: low;
  a file under `docs/` that a test starts reading would need this list updated.)
- Ruling: the Linux job calls `scripts/test-core.sh`, `scripts/format.sh lint` and `scripts/check-guards.sh`
  (the Makefile targets now wrap the same scripts) and no longer installs `make` from the Ubuntu mirrors
  (backlog 2026-11-30, #24). The portable target list moved from the Makefile to `scripts/test-core.sh`.
  (cost if wrong: none.)
- Ruling: `macos` stays one job. With the cache, bundle and release symbols take ~27 s together; a second macOS
  job would save at most that, add its own ~25 s setup and cache restore, and use two of the ~5 macOS jobs GitHub
  runs at once (design/14 R10). Cold (a BugeyeCore change) it would save ~80 s, not worth doubling macOS jobs.
  (cost if wrong: low; ~1 min on cold runs.)
- Ruling: no `swift test --parallel`. On macOS `swift test` runs each test target's Swift Testing tests in
  their own process, in parallel inside it; `--parallel` only adds XCTest workers, and there are no XCTest tests
  (every target reports "Executed 0 tests"). The test step is ~77 s: ~9 s SwiftPM start, ~6 s XCTest discovery,
  ~15 s the other targets, ~44 s `BugeyeAppTests`, whose run is bounded by its slowest test
  (`ExportSpeedTests.aSixtySecond2560x1440ExportWithZoomAndCaptions`, ~35 s). More processes would add load,
  which broke tests this wave, for at most ~15 s. (cost if wrong: low.)
- Ruling: the SwiftPM user cache (`~/Library/Caches/org.swift.swiftpm`) is not cached: 92 KB, and the first
  `swift` call still took 21 s before building (it was 25 s without). That start is Xcode's, not the manifest's.
  (cost if wrong: none.)
- Ruling: `linux`'s 27–40 s "Initialize containers" (pulling `swift:6.4.3-noble`) is left alone: `linux` finishes
  well before `macos`, so it isn't on the critical path. (cost if wrong: none.)
- Ruling: slow-by-design tests are listed for their owners, not edited here (the amendment's brief): see the
  PR's description and the message to the parent session.

## Waiting on user

Nothing.

## Backlog

Nothing yet.
