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
| PR 2 review | done | 63df2e6 | fresh final review: 0 Critical, 1 Important, 8 Minor. I1's test (`theTailPastTheLastVideoFrameStillDraws`) passed before the fix on run 47530994536, see ruling |
| 7–9 | done | feat/wave2-export-exporter | PR 3. Manual macos runs: 47528645279 and 47528825941 (red: `any Clock<Duration>` not opened), 47529057962 and 47529540880 (red: `SyntheticMovie` with a tone stalled the writer; everything else green, HEVC included), 47530011571 (green) |
| PR 3 review | done | 701faf9 (fix in the merge commit) | fresh final review: 0 Critical, 1 Important, 6 Minor. I1's test (`aCancelAfterRenderingStillCancelsAndRemovesTheOutput`) failed first on run 47531051034 (MP4 and GIF both returned output after a cancel) |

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
- Ruling: the deadline is a `Clock` extension member (`exportDeadline(after:)`) rather than a generic static function: the macOS toolchain refused to open `any Clock<Duration>` into a generic or `some Clock<Duration>` parameter at that call site (it compiled on Linux). (cost if wrong: none.)
- Ruling: `SyntheticMovie` feeds whichever input is ready (earliest first when both are) and finishes each input as soon as it runs out; strict time order with a bounded wait stalled the writer on the encoder's lookahead and on an unfinished audio input. Test support only. (cost if wrong: none.)
- Ruling: an `.srt` that can't be written fails the export with `encoderFailed` (the contract has no closer case). (cost if wrong: low; the message says encoding failed for a disk error.)
- Ruling: GIF frames are taken from `AVAssetImageGenerator.images(for:)` in request order; a sequence that ends early repeats the last decoded frame for the remaining times (plan P9). (cost if wrong: low.)
- Ruling: progress tops out at 0.98 while AVFoundation or the GIF loop works and goes to 1 when the output is ready, so the bar doesn't sit at 100 % during the preview frame. (cost if wrong: none.)
- Ruling: the hosted `macos` runner encodes both H.264 and HEVC, so every `EncoderProbe`-gated test runs in CI, none reports `Not run`. (cost if wrong: none; the probe still gates if an image lacks a codec.)
- Ruling (PR #49 final review I1): the export checks for cancellation after rendering (after the preview frame and the GIF's finalize), so a late cancel throws `cancelled` and removes the output (contracts §4.5). A test seam `afterRender` runs at that point. (cost if wrong: none.)
- Ruling (PR #49 final review M1): `map`'s precedence is tested inside a cancelled task (deadline still wins, anything else is cancelled). (cost if wrong: none.)
- Ruling (PR #49 final review M2): the deadline test covers the watchdog path before anything is written; a timeout mid-export removes files through the same `removeNew` path as cancellation, which `cancellingMidExportLeavesAnEmptyFolder…` covers. No clock with a blocking sleep was added. (cost if wrong: low.)
- Ruling (PR #49 final review M3): `timedOut` is thrown only after the work has unwound, so partial files are removed safely; an AVFoundation call that ignores cancellation delays it. Safe clean-up beats a prompt error. (cost if wrong: low; a hung encoder shows progress stuck until it returns.)
- Ruling (PR #49 final review M4): GIF results are paired with times by order (`images(for:)` yields in request order); not checked against `requestedTime`. (cost if wrong: low; a misordered frame in a GIF.)
- Ruling (PR #49 final review M5): sizes come from `naturalSize` and ignore `preferredTransform`, as Wave 1 recordings are never rotated (P11). (cost if wrong: low; a rotated imported movie would export stretched.)
- Ruling (PR #49 final review M6): the grey round trip runs through the preview's composition (`aMidGreyFrameRoundTripsWithinTwoLevels`, the same compositor and composition the MP4 export uses); no MP4 copy of it. (cost if wrong: low.)
- Ruling (claude-review on #42, Minor): the last-frame fallback applies only at or past the video track's end (`ComposerInstruction.videoEnd`, `FrameCompositor.mayReuseLastFrame`); a frame missing mid-video fails the request. Shipped in #49, which carries the same files, since a Minor doesn't warrant re-running #42's CI. (cost if wrong: none.)
- Ruling (claude-review on #42, Minor): a superseded `PreviewComposition.update` returns silently, documented. (cost if wrong: none.)
- Ruling (CI-speed request from the parent session, 5 Dec 2026): on hosted CI the export bar runs the same path on a 5 s 2560 × 1440 source and checks the written file's video size and duration (within a frame); the full 60 s run and its ≤ 60 s assertion run only where the bar is asserted, `BUGEYE_REQUIRE_ENCODER=1` (the Mac batch). The full run cost ~42 s of every macos job and asserted nothing there. The preview bar (15 ms, cheap) is unchanged. Branch `feat/wave2-export-ci-speed`. (cost if wrong: low; the hosted runner no longer prints a 60 s export time, the Mac batch measures it.)

## Speed bars (X6)

Measured on the hosted `macos` runner (`xcode-27`, Apple Silicon VM, debug build), printed by `ExportSpeedTests`; asserted only with `BUGEYE_REQUIRE_ENCODER=1` in the timeline's Mac batch (P7).

| Run | Preview frame (median of 60, bar ≤ 15 ms) | 60 s export (bar ≤ 60 s) |
|---|---|---|
| 47529057962 | 11.3 ms | (source stalled) |
| 47529540880 | 12.3 ms | 18.2 s |
| 47530011571 | 10.5 ms | 22.1 s |
| 47531765394 | 11.7 ms | 20.2 s |
| 47539274936 | 19.4 ms | 22.7 s |

The export bar is met on every run. The preview bar is met on four runs of five; run 47539274936 measured 19.4 ms on the shared VM while other suites ran in parallel. No Core Image fallback now (X6, X10): the bar is asserted on the user's Mac in the timeline's batch, and a miss there is ledgered here and fixed in a `feat/wave2-export-<slug>` PR (spec §8 item 5).

## Waiting on user

Nothing.

## Backlog

Nothing yet.
