# Wave 2 contracts: plan

**Goal:** land every shared Wave 2 type, port, amendment (A1–A8), fake, wiring stub and the Wave 2 ownership table, so the four epic sessions (motion, captions, export, timeline) can start in parallel. No epic behaviour.

**Spec:** `docs/specs/2026-12-05-wave-2-contracts.md` (approved 5 Dec 2026). Where this plan and the spec disagree, the spec wins; deviations are ledgered.
**Branch:** `feat/wave2-contracts`, cut from `origin/main` (`f655dcd`, after the Wave 1 wave-closing PR #32).
**Ledger:** `docs/ledgers/wave-2-contracts.md`. **Commit trailers:** the session's `Co-Authored-By` and `Claude-Session` lines.
**Draft PR:** opened after Task 2's push. `make test-core lint guards` is the check while it is a draft. Mark it ready for the `macos` job once the macOS-only tasks (14, 15) are in.

Written by the executing session under R11, and executed without waiting for approval.

## Facts

- Swift 6.4.3 on Linux here (`swift --version`); `make test-core` is green on `origin/main` in about 60 s.
- Structured outputs on the Messages API (the `claude-api` skill, cached 3 Nov 2026, `shared/tool-use-concepts.md` §Structured Outputs and `python/claude-api/tool-use.md`): `output_config: {"format": {"type": "json_schema", "schema": {...}}}`, beside `output_config.effort`. Schemas need `additionalProperties: false` on every object; `output_format` is deprecated. Prefill and forced `tool_choice` return a 400 on `claude-opus-5-5`, so structured outputs are the only way to get JSON back (spec N6).
- `FakeFileMetadataStore` keys attributes by device and inode, so A7's tests (moves, cross-volume, failures) run on Linux; the macOS job runs them again.
- Existing probe pattern: `VisionCapability` (`Tests/MacAdaptersTests/Text/`), `HardwareProbe` (`Tests/BugeyeAppTests/Recording/`): an env var `BUGEYE_REQUIRE_<X>=1` forces the run.
- `TimelineFile` has no public init and is not `Codable` (A8 adds only the init).

## Plan rulings

- **P1 — The plan names shapes, the spec holds them.** The spec's §3–§4 give every public shape exactly; this plan doesn't copy them again. Each task lists its tests (written first and seen failing) and the rules the implementation follows. (cost if wrong: low; a fresh session reads the spec beside the plan.)
- **P2 — Non-finite input in `normalized()`.** Zoom segments with a non-finite range, scale or focus are dropped (spec rule 2); caption cues with a non-finite range are dropped too (the spec names no rule; clamping NaN has no answer). A non-finite trim bound is clamped to the matching bound of the source (start → 0, end → duration). `MediaRange.clamped(to:)` maps NaN start to `bounds.start`, NaN end to `bounds.end`. (cost if wrong: low.)
- **P3 — Ties.** Zoom segments with the same start sort by id (`uuidString`) as captions do, so `normalized()` never depends on input order. (cost if wrong: none.)
- **P4 — Caption length counts `Character`s** (grapheme clusters), as a reader sees them. "At or before 84" means the kept prefix is at most 84 characters: the cut is at the last space with index ≤ 84. (cost if wrong: low; a cue with combining marks might be a little longer in bytes.)
- **P5 — `VideoGeometry.pixelsPerPoint`** is 1 when `pointSize.width` ≤ 0 or the quotient isn't finite and positive. (cost if wrong: none.)
- **P6 — `CaptionResult.cancelled`** (`public static let`) is N26's fixed value, so the captions pipeline, `UnavailableCaptions` and the fake return the same thing. Additive. (cost if wrong: none.)
- **P7 — Probe overrides are contract, probes are the epics'.** N17 puts each probe in its epic's test folder; N24's three variables are shared by three epics and the Mac batches, so `BugeyeTestSupport/ProbeOverride.swift` names them once (`ProbeOverride.speech`, `.appleIntelligence`, `.encoder`, with `isForced(in:)` and `shouldRun(probe:in:)`), tested on Linux. (cost if wrong: low; an epic can still read the variable itself.)
- **P8 — Fake details the spec leaves open.** `FakeMotionEngine.zoomSegment(at:)`: range `t…min(t + 3, duration)`, nil when `duration − t < 1`; focus the centre of `geometry.pointSize`. `captionLines` wraps greedily at 42 characters on spaces (a longer word stays whole on its line); it doesn't cap the line count. `timedCues` ignores `duration`. `FakeCaptionPreparer` returns its scripted results in order and then repeats the last (`.noSpeech` with no cues when none was scripted); a cancelled wait returns `CaptionResult.cancelled`. `FakeMediaExporter` reports `pixelSize` = the source pixel size for MP4 and `GifPlan.outputSize` for GIF, `duration` = `edit.outputDuration`, `preview` nil. (cost if wrong: low; epics only compare what they script.)
- **P9 — `JSONValue` encodes object keys sorted itself** (a keyed container filled in sorted order), so a body is stable even without `.sortedKeys`; decoding tries null, bool, integer, number, string, array, object in that order. (cost if wrong: low.)
- **P10 — A3's stubs are tested in `AppServicesTests`** (contract), not in the epics' `Tests/BugeyeAppTests/{Captions,Timeline}/`, so the epics own those folders empty. (cost if wrong: none.)

## Steps only the user can do

None. Nothing waits on the Mac (spec §7: no user Mac step).

## Tasks

Each code task: write the listed tests, run the filter and see them fail (compile error on the missing names counts), implement, run the filter green, then `make test-core lint guards`, commit.

1. **Plan and ledger.** This file and `docs/ledgers/wave-2-contracts.md`. Commit: `Wave 2 contracts: plan and ledger`.
2. **Media values** (`Sources/BugeyeCore/Motion/MediaValues.swift`; tests `Tests/BugeyeCoreTests/Motion/MediaValuesTests.swift`). Tests: `MediaRange` duration (negative → 0), `contains` at both ends, `clamped` (inside, outside, reversed, NaN); `VideoGeometry` `pixelsPerPoint`, `zoomChoices`, `defaultZoom` at 1×, 1.49, 1.5, 2× and empty points; `SpeechTranscript` defaults (`version` 1, `en-US`) and `hasSpeech`; Codable round trips. Commit: `Wave 2 contracts: media values (§4.1)`.
3. **The document** (`Motion/RecordingEdit.swift`; tests `Motion/RecordingEditTests.swift`). Tests, one per rule: duration non-finite/≤0 → 0.1; trim clamped; short trim → whole source; zoom non-finite dropped, clamped, scale snapped (1× and 2× sources), focus clamped, sorted, overlap pushed, short dropped; captions whitespace collapsed, long text cut at a space and without one, clamped, sorted with ties by id, overlap pushed, short dropped, empty kept; `init` defaults; `outputDuration`; idempotence on 200 seeded random documents; Codable round trip of every type; decoding a document with an unknown key. Commit: `Wave 2 contracts: RecordingEdit and normalized() (§4.2, N4)`.
4. **Motion seam** (`Motion/MotionEngine.swift`): `FrameImage`, `FrameComposing`, `ComposerRequest`, `MotionEngine`. Test: `captionScaleHeight` defaults to nil and keeps a value; `FrameImage.id == "frame"`. Commit: `Wave 2 contracts: motion seam (§4.2, N8, N9, N21)`.
5. **Captions seam** (`Motion/CaptionPreparing.swift`): request, stage, both reason enums with `phrase`, `CaptionNotice.message`, `CaptionResult` (`sentToClaude`, `message`, `cancelled`), `UnavailableCaptions`. Tests (`Motion/CaptionPreparingTests.swift`): every message and phrase character for character; raw/partlyRaw with and without a Claude reason; `CaptionResult.message` false / true on `.cleanedByClaude` / true on the three fallbacks (suffix once); `UnavailableCaptions` answer and its cancelled answer; `CaptionRequest` defaults. Commit: `Wave 2 contracts: captions seam and settled strings (§4.3, N10, N19, N20, N25, N26)`.
6. **Export seam** (`Motion/MediaExporting.swift`): `CaptionExport`, `GifWidth`, `ExportFormat`, `ExportJob`, `ExportOutput`, `GifPlan`, `ExportError`, `MediaExporting`. Tests (`Motion/MediaExportingTests.swift`): `GifPlan.outputSize` for each preset at 2560 × 1440, 1280 × 800, 400 × 300; never upscaled; the budget at 60 s Original (and at 16 px minimum); frame times at the edges (exact multiple, zero duration); delays at 10, 15, 24 fps with the spec's sequences and 100 per second; `ExportError` descriptions; enum raw values. Commit: `Wave 2 contracts: export seam and GifPlan (§4.5, N11, N19)`.
7. **A1** — delete `TranscriptSegment`, `SpeechTranscriber`, `FakeSpeechTranscriber`; add `Ports/Captions/SpeechTranscribing.swift` and `BugeyeTestSupport/Captions/FakeSpeechTranscriber.swift` (scripted availability, stages and result; records calls). Test `Tests/BugeyeTestSupportTests/Captions/FakeSpeechTranscriberTests.swift`. Commit: `Wave 2 contracts: A1 SpeechTranscribing replaces SpeechTranscriber (N5)`.
8. **A2** — `JSONValue`, `LLMRequest.outputSchema`, `AnthropicWire.OutputConfig {effort?, format?}`. Tests: `JSONValue` round trip and sorted keys without `.sortedKeys` (`Tests/BugeyeCoreTests/JSONValueTests.swift`); wire body for effort only, schema only, both, neither (`Tests/AICoreTests/`). Commit: `Wave 2 contracts: A2 structured outputs on LLMRequest (N6)`.
9. **A7** — `CaptureFileWriter.move(…, attributesFrom:)`. Tests (`Tests/BugeyeCoreTests/CaptureFileWriterContractTests.swift`): a fresh file moved with `attributesFrom` a file holding a bugeye attribute, `kMDItemWhereFroms`, quarantine and an identity, with `.new(id)` → first two, no quarantine, identity `id`; the same with `simulateCrossVolume`; a replaced attribute; a failing move restores the source's attributes. Commit: `Wave 2 contracts: A7 move keeps the source's preserved attributes (N22)`.
10. **A8** — `TimelineFile.init(header:lines:)`. Test: built in memory == written with `TimelineLineEncoder` and read back. Commit: `Wave 2 contracts: A8 TimelineFile memberwise init (N23)`.
11. **Fakes** (`Sources/BugeyeTestSupport/Motion/`): `FakeMotionEngine`, `FakeFrameComposer`, `FakeCaptionPreparer`, `FakeMediaExporter`, each with a self-test in `Tests/BugeyeTestSupportTests/Motion/` (gate held/cancelled for the preparer and exporter; scripted throw; files written). Commit: `Wave 2 contracts: fakes (§4.6, N28)`.
12. **Probe overrides** (`Sources/BugeyeTestSupport/ProbeOverride.swift`, P7) with a test. Commit: `Wave 2 contracts: probe overrides (N24)`.
13. **A5** — `scripts/ownership.sh` per wave and `scripts/test-ownership.sh` with §6's cases (run the self-test red first with the new cases). Commit: `Wave 2 contracts: A5 ownership per wave (N16)`.
14. **A4** — `TextMeasuring` doc; `Tests/MacAdaptersTests/Shared/` test: 8 concurrent tasks measure the same lines and match the main-actor answer. *Not compiled here: verified by the macos CI job.* Commit: `Wave 2 contracts: A4 TextMeasuring is thread-safe`.
15. **A3** — `AppContext.llm`, `CaptionsWiring`, `TimelineWiring`, `AppServices` (modules, install order, `captions`), `AppContext.testing(llm:)`; `AppServicesTests`: the seven lists, `captions` is `UnavailableCaptions`, the context's `llm` is the one passed. *Not compiled here: verified by the macos CI job.* Commit: `Wave 2 contracts: A3 AppContext.llm and the Wave 2 wiring stubs (N7, N32)`.
16. **Ready.** PR description mapping each epic's "Uses from the contracts" to its file and name; mark ready; fix CI at its root; claude-review findings each with a test that fails first.

## Review Focus

- `normalized()`: interactions between rules (a segment pushed past its end and dropped, then the next compared with the last kept one); float edges at exactly `minimumDuration`, `minimumTrim` and 84 characters; idempotence beyond the random generator's shapes (very long texts with no spaces, unicode).
- `CaptionNotice.message` and `CaptionResult.message`: every string against the spec, especially the curly-free ASCII apostrophes and the ⋯ character.
- `GifPlan.delays` rounding at exact halves (fps 8: 12.5) and `budgetedSize` with the 16 px floor on very tall sources.
- A7 on a real APFS volume (the macOS job): attributes `FileManager.copyItem` brings with it on the cross-volume path, and the restore after a failure.
- `JSONValue` key order on Darwin's `JSONEncoder` (the Linux run can't show it).
- `ownership.sh`: Wave 2 precedence over Wave 1's `recording` row; Wave 1 branches touching Wave 2 docs.
- A3: the install order and that `AppContext.llm` is the same client `AIKeySettings` uses.
