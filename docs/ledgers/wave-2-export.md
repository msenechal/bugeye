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
| 7–9 | done | feat/wave2-export-exporter | PR 3. Manual macos runs: 47528645279 and 47528825941 (red: `any Clock<Duration>` not opened), 47529057962 and 47529540880 (red: `SyntheticMovie` with a tone stalled the writer; everything else green, HEVC included), 47530011571 (green) |

## Rulings

Plan rulings P1–P11 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

- Ruling: the plan names the macOS shapes and tests instead of copying their code (plan P2), as the contracts plan did; macOS code is compiled by the `macos` job, through manual `workflow_dispatch` runs on the branch while a PR is a draft. (cost if wrong: low; more CI round trips.)

- Ruling (claude-review on #36, Minor): `ExportBudget`'s byte estimates saturate at `Int64.max` instead of trapping on huge sizes; `hugeInputsSaturateInsteadOfTrapping` crashed first. (cost if wrong: none.)

- Ruling (final review M2): `ExportBudget.deadline` is capped at a year (`maximumDeadline`), so a broken huge duration can't overflow PR 3's clock instant (`Duration.seconds(4e20)` traps). (cost if wrong: none.)
- Ruling (final review M3, claude-review): `previewSize` never exceeds a source side under 2 px (the 2 px floor yields to the source). (cost if wrong: none.)
- Ruling (final review M6): `mp4Bytes` with a negative finite trim counts nothing and with a non-finite trim counts the whole source; kept, since the exporter normalises the edit first (P4). (cost if wrong: none.)

- Ruling: the deadline is a `Clock` extension member (`exportDeadline(after:)`) rather than a generic static function: the macOS toolchain refused to open `any Clock<Duration>` into a generic or `some Clock<Duration>` parameter at that call site (it compiled on Linux). (cost if wrong: none.)
- Ruling: `SyntheticMovie` feeds whichever input is ready (earliest first when both are) and finishes each input as soon as it runs out; strict time order with a bounded wait stalled the writer on the encoder's lookahead and on an unfinished audio input. Test support only. (cost if wrong: none.)
- Ruling: an `.srt` that can't be written fails the export with `encoderFailed` (the contract has no closer case). (cost if wrong: low; the message says encoding failed for a disk error.)
- Ruling: GIF frames are taken from `AVAssetImageGenerator.images(for:)` in request order; a sequence that ends early repeats the last decoded frame for the remaining times (plan P9). (cost if wrong: low.)
- Ruling: progress tops out at 0.98 while AVFoundation or the GIF loop works and goes to 1 when the output is ready, so the bar doesn't sit at 100 % during the preview frame. (cost if wrong: none.)
- Ruling: the hosted `macos` runner encodes both H.264 and HEVC, so every `EncoderProbe`-gated test runs in CI, none reports `Not run`. (cost if wrong: none; the probe still gates if an image lacks a codec.)

## Speed bars (X6)

Measured on the hosted `macos` runner (`xcode-27`, Apple Silicon VM, debug build), printed by `ExportSpeedTests`; asserted only with `BUGEYE_REQUIRE_ENCODER=1` in the timeline's Mac batch (P7).

| Bar | Target | Run 47530011571 | Run 47529540880 | Run 47529057962 |
|---|---|---|---|---|
| 2560 × 1440 frame → 1280 × 720 preview, median of 60 | ≤ 15 ms | 10.5 ms | 12.3 ms | 11.3 ms |
| 60 s 2560 × 1440 H.264, zoom + burned captions (test composer, P7) | ≤ 60 s | 22.1 s | 18.2 s | (source stalled) |

Both bars are met on the runner; no Core Image fallback (X6, X10). The user's Mac numbers come from the timeline's batch.

## Waiting on user

Nothing.

## Backlog

Nothing yet.
