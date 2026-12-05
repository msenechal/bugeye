# Wave 2 contract amendment: CI speed

Branch `feat/wave2-contracts-ci-speed` · Ledger: `docs/ledgers/wave-2-contracts.md`, "Contract amendments" ·
Spec: Wave 2 contracts §6 (ownership), §9 and N15 (merge discipline); design/14 R8–R10.

## Goal

Cut the wall-clock time of the `linux` and above all the `macos` job without weakening any check. N15 makes the
user wait for every PR's run and then for `main`'s run on the merge, so each minute saved is paid back twice
per PR.

## Baseline (main, run 47556154120, `xcode-27`)

| Step | s |
|---|---|
| Select Xcode | 9 |
| Build (`swift build`) | 65 (47 compile) |
| All tests (`swift test`) | 145 (82 compiling the test targets, ~55 running) |
| Bundle | 89 (79 release build) |
| Release build has no debug channel | 63 (6 debug, 43 release **rebuild**) |
| Job | ~6.3 min |

`linux` (run 47556154110): 30 s container, 5 s `apt-get install make`, 133 s portable tests (121 s build), ~3 min.

## Hard rules

Never skip, disable or quarantine a test. Every check that runs today (tests, bundle, release-symbol check,
guards, ownership, review) keeps running on every PR. Job names `linux`, `macos`, `review` stay (required
checks). R10 (no CI on drafts) and W6 (same-repository condition) stay. No epic folder is touched.

## Tasks

1. **Measure where the time goes** from the baseline logs (table above). Found: the release-symbol check's
   release build recompiles what the bundle just built, because every debug build invalidates the release build
   in the shared `.build` (reproduced on Linux: release 24 s → debug 0.7 s → release 18 s again).
2. **Release builds get their own scratch path** (`.build/release-scratch`) in `scripts/bundle.sh` and
   `scripts/check-release-symbols.sh`; checked on Linux that release → debug → release is then a no-op.
3. **One build for code and tests**: `make build` is `swift build --build-tests`; `make test` then builds nothing.
4. **Build cache** with `actions/cache/restore` + `actions/cache/save` (v5) for `.build`, key
   `<os>-build-v1-<toolchain>-<sha>`, restore key `<os>-build-v1-<toolchain>-`. Saved only by pushes to `main`
   and manual runs; pull requests restore `main`'s newest. A fresh checkout stamps every file with the checkout
   time, so `scripts/ci-mtimes.sh` first stamps each tracked file with a time derived from its blob hash: an
   unchanged file keeps its time, a changed file (or a revert) gets another. Checked on Linux: touch-all forces
   a rebuild; stamped twice builds nothing; one edited file is recompiled (its `.o` holds the new symbol) and
   reverting it recompiles it again. A manual run with `clean: true` ignores the cache.
5. **Linux without make**: `scripts/test-core.sh`, `scripts/format.sh` and `scripts/check-guards.sh` hold what
   the Makefile held; the Makefile targets call them and `linux.yml` calls them directly (backlog 2026-11-30).
6. **Measure on CI** by `workflow_dispatch` (cold, warm, warm with a source change) and record each in the
   ledger. Then evaluate splitting `macos` into parallel jobs (tests | bundle + release symbols) behind a
   `macos` summary job, and `swift test --parallel`, each against measurements.
7. **Skip unaffected work** (docs-only changes): evaluate; any skip must still report passing `linux` and
   `macos` checks.
8. Draft PR, mark ready, green; merge `main`; run the final configuration at least 3 times; report median and
   worst against the baseline.

## Outcome

Measurements and rulings are in the ledger (`docs/ledgers/wave-2-contracts.md`, "Contract amendments"). Kept:
tasks 2–5 and 7. Measured and rejected: splitting `macos` into two jobs, `swift test --parallel`, and caching
SwiftPM's user cache. Until this merges and `main` saves the first cache, pull request runs build from scratch
(about 5 min instead of 6.3).

Slow by design, for their owners (not edited here):
- export: `ExportSpeedTests.aSixtySecond2560x1440ExportWithZoomAndCaptions` takes ~42 s on every `macos` run
  (21 s writing a 60 s 2560 × 1440 source, 21 s exporting it) and asserts nothing on hosted CI. It is the slowest
  test of the `BugeyeAppTests` run (the next is ~15 s), so it alone sets ~27 s of the job.
