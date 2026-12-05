# Wave 2 captions: plan

**Goal:** implement the captions epic: the portable caption pipeline (`CaptionPipeline: CaptionPreparing`) with its redaction, vocabulary, chunking, validation and Claude cleanup; the macOS adapters (speech, the on-device model, on-screen text); the Captions settings pane; and the wiring that hands the timeline a real pipeline.

**Spec:** `docs/specs/2026-12-05-wave-2-captions.md` (approved 5 Dec 2026) on top of `docs/specs/2026-12-05-wave-2-contracts.md` (merged, PR #33). Where this plan and the specs disagree, the specs win; deviations are ledgered.
**Ledger:** `docs/ledgers/wave-2-captions.md`. **Commit trailers:** the session's `Co-Authored-By` and `Claude-Session` lines.
**Branches and PRs** (contracts §9, one at a time to `main`, each only while `main` is green):

| PR | Branch | Tasks | Merges |
|---|---|---|---|
| 1 | `feat/wave2-captions-core` | 1–8: plan, ports and fakes, redactor, settings and strings, vocabulary, chunker, validator, prompt, Claude cleaner | whenever green |
| 2 | `feat/wave2-captions-pipeline` (on 1) | 9–10: `CaptionPipeline`, `CaptionsPaneModel` | after 1 |
| 3 | `feat/wave2-captions-adapters` (on 2) | 11–13: `AppleSpeechTranscriber`, `OnDeviceCaptionCleaner`, `MovieScreenText`, probes; settles the unverified Apple APIs on the `macos` job (S13, S24) | after 2 |
| 4 | `feat/wave2-captions-wiring` (on 3) | 14–16: the pane, debug commands, `CaptionsWiring`, the manual checklist | first of the two wiring PRs, after motion's last PR (contracts §9), with `needs-mac-check` |

Each PR is opened against `main` and lists the PR it stacks on; until that one merges its diff includes it. Written by the executing session under R11 and executed without waiting for approval.

## Facts

- Swift 6.4.3 on Linux (`swift --version`). The `macos` job runs on `xcode-27` (`.github/workflows/macos.yml`); drafts get no CI, a manual `workflow_dispatch` run of `macos` on a branch is allowed.
- `LLMClient`, `LLMRequest.outputSchema`, `JSONValue`, `FakeLLM`, `AIKeyStatus.afterTest` exist on `main` (contracts A2). `AnthropicClient` throws `LLMError.missingKey` before any HTTP when no key is stored.
- The `claude-api` skill (loaded 5 Dec 2026): `claude-opus-5-5` rejects `temperature`, prefill, `budget_tokens` and disabled thinking; effort default is `medium`, so the request sets `effort: low` explicitly (S5); structured outputs go in `output_config.format`; check `stop_reason` before reading text (`completeText()`); non-streaming `max_tokens` around 16000.
- `NSRegularExpression` (ICU, lookbehind included) is in swift-corelibs-foundation; `NSDataDetector` isn't (design/07 §4), hence S16's portable regexes.
- Swift 6.4.3 on Linux crashes in IRGen on a `Task { () async throws(E) -> T in … }` closure; tests that cancel a typed-throws call return the failure from an untyped closure instead.
- `FakeMotionEngine` (contracts §4.6) splits 5 words a span; the pipeline's tests use it. `Motion()` arrives with motion's last PR; the wiring PR waits for it.

## Plan rulings

- **P1 — The plan names shapes, the specs hold them,** and code is written in the repository task by task (tests first, seen failing on the missing names), not first in a scratch package, as the contracts session did. (cost if wrong: low.)
- **P2 — `SpeechTranscribing` is reshaped for S20:** `downloadModel() async throws(SpeechFailure)` (start or join the one shared download) and `downloadState() async -> SpeechDownloadState` (`idle`, `downloading(fraction:)`, `failed`). The pane reads both; `FakeSpeechTranscriber` gains a gate and scripted download outcomes. (cost if wrong: low; contracts §4.4 hands the port to this epic.)
- **P3 — `sentToClaude` is read from the Claude cleaner's outcome:** every outcome but `missingKey` (and a cancelled run, whose result is discarded) means a request body reached `LLMClient.send`. `AnthropicClient` throws `missingKey` before building any HTTP request, so "a `noKey` fallback sends nothing" (N20) and "set when the first body is handed to `send`" (S14) agree. (cost if wrong: low; a client that failed before sending for another reason would be over-disclosed, erring toward disclosure as N20 does.)
- **P4 — Portable `email` and `phoneOrIP`:** email is a conventional local@domain.tld regex; phones are North American shapes (`(415) 555-0132`, `415-555-0132`, `+1 …`) and `+`-prefixed international numbers with at least 8 digits; IPv4 as design/07. The must-flag and must-not-flag tables are tests. (cost if wrong: low; S16 accepts small differences from `NSDataDetector`.)
- **P5 — `ClaudeCaptionCleaner(client:model:)` takes `model: @Sendable () async -> String`,** so the wiring reads `general.settings.aiModel` on the main actor at each request. (cost if wrong: none.)
- **P6 — Keyframes:** `min(0.5, duration ÷ 2)`, then `t + 0.5 s` after each focus line while inside the source (first 12 kept), then `k` more at `duration × i ÷ (k + 1)` for `i = 1…k`; sorted. No timeline: `duration × (i + 0.5) ÷ 12`. Duplicates aren't removed. (cost if wrong: low.)
- **P7 — `VocabularyStopWords`** is a fixed list of 200 common English words (a well-known frequency list, trimmed to 200). (cost if wrong: low.)
- **P8 — App names are treated like element titles:** weight 3, and kept whole as a phrase of 2–4 words. Window names from focus lines are never used (they can be user content). (cost if wrong: low.)
- **P9 — `[redacted]` restore:** the k-th placeholder in a returned caption becomes the k-th run of flagged words in its span; when the counts differ the caption becomes its span's raw words. Then the validator runs. (cost if wrong: low.)
- **P10 — Testable time in the pipeline:** the 15 s screen-reading budget and the 2 s busy retry are init parameters (`screenBudget`, `sleep`), defaulting to the spec's values. (cost if wrong: none.)
- **P11 — Validation runs once per answer in the pipeline** for every engine (§5.2); the Claude cleaner also validates (after its restore), so a rejected Claude answer is `.unusable` either way. (cost if wrong: none.)
- **P12 — Pane polling:** the pane model re-reads both statuses every 2 s while visible, and every 0.5 s while a download it can see is running, so `Downloading… <n> %` moves. (cost if wrong: low.)

## Steps only the user can do

- **The Mac batch and manual pass** (spec §8 items 4–5) on the wiring PR (task 16). Until then the probe-gated tests report `Not run: …` on CI.
- **Merging** each PR, one at a time, while `main` is green (contracts §9).

## Tasks

Each code task: write the listed tests, run the filter and see them fail (a compile error on the missing names counts), implement, see them pass, then `make test-core lint guards`, commit with the message given.

1. **Plan and ledger.** This file and `docs/ledgers/wave-2-captions.md`. Commit `Captions: plan and ledger`.
2. **Ports and fakes** (§6): `Ports/Captions/CaptionCleaning.swift` (`CleanerAvailability`, `CleanupChunk`, `CleanupFailure` with `logName`, `CaptionCleaning`), `ScreenTextSource.swift`, `SpeechTranscribing` per P2; `FakeCaptionCleaner`, `FakeScreenText`, `FakeSpeechTranscriber` (gate, downloads). Tests: `Tests/BugeyeCoreTests/Captions/CleanupFailureTests` (log names are case names only, with secret-bearing associated text), `Tests/BugeyeTestSupportTests/Captions/*` (scripted answers, defaults, holds, cancellation). Commit `Captions: cleanup and screen-text ports, fakes, shared speech download in the port`.
3. **`TranscriptRedactor`** (S7, S16): the rules of design/07 §2.5 over the joined words; `flaggedWords`, `redactWords`, `redact`, `flags`, `ranges`. Tests: the must-flag and must-not-flag tables, a card and `password: hunter2` across words, a private-key block, a key in one word. Commit `Captions: TranscriptRedactor with design/07's tables`.
4. **Settings, strings, module** (§4): `CaptionSettings` (keys, defaults, invalid values, `engine` needs consent), `CaptionStrings`, `AppleIntelligenceStatus.message(for:)` (S19), `CaptionsModule` (order 35). Tests: every string character for character. Commit `Captions: settings, strings, module`.
5. **Vocabulary** (§5.3): `VocabularyBuilder` (`keyframeTimes`, `terms(in:asTitle:)`, `build`), `ScreenVocabulary` (`local`, `local(forChunk:)`, `forClaude`), `VocabularyStopWords`, `EditDistance`. Tests: term shapes, stop words, ranking and merging, top 100 and 30, `forClaude` keeps a spoken element title, app name and OCR term and drops unspoken ones and redacted ones, fuzzy limits, keyframes. Commit `Captions: on-screen vocabulary`.
6. **Chunker and validator** (S4, §5.6). Tests: both limits, a lone oversized span, one test per validator rule plus an accepted answer. Commit `Captions: cleanup chunker and validator`.
7. **Prompt** (§5.5): `CleanupPrompt.system`, `.schema`, `.message(for:)`, `.decode`. Tests: exact system text, schema equal to the spec's JSON, key order and escaping. Commit with task 8.
8. **`ClaudeCaptionCleaner`** (§5.5, S5, S7): request, redaction, `completeText`, decode, restore (P9), validate. Tests: the request's model, system, message, 16000, effort low, 120 s, schema; each `LLMError` and stop reason; redacted body and local restore. Commit `Captions: cleanup prompt and Claude cleaner`. **Push, open PR 1 as a draft, then mark it ready** (all of PR 1 is portable: `linux` and `macos` both run it).
9. **`CaptionPipeline`** (§5.1, §5.2, §5.8): tests with fakes for every row of §5.2's table and `sentToClaude` (false for `onDevice` and `noKey`; true after any `FakeLLM` call, a Claude failure after one chunk and a refusal of the first chunk), every step 1 and 2 branch, cancellation at each stage, `.busy` retried once then raw, `.tooLong` split, a 400 schema error → `unusable`, the mapping of every Claude failure, log lines with case names only, the privacy test (spec §7). Commit `Captions: the caption pipeline`.
10. **`CaptionsPaneModel`** (§4): `@MainActor @Observable` in AICore; consent flow (Claude without consent asks; Use Claude sets both keys; Cancel leaves This Mac), statuses for both options, speech statuses, Download Now, the shared download seen from the pane while a fake transcription downloads, download failure, late reads dropped by a generation check. Commit `Captions: pane model`. **Push, open PR 2, mark ready.**
11. **`AppleSpeechTranscriber`** (§5.4, S11, S20, S24), not compiled here: availability, shared download, `AVAssetReader` → `AVAudioPCMBuffer` (`PCMBufferReader`, testable without the model), run-to-word splitting (`SpeechWords`), deadline, cancellation. macOS tests: the 2 s tone movie gives 2 s ± one buffer of 16 kHz mono Float32; run splitting on hand-built runs; `SpeechProbe`-gated transcription and the vocabulary experiment (S22, S24).
12. **`OnDeviceCaptionCleaner`** (§5.7, S6), not compiled here: availability mapping (a pure function over the SDK's cases), per-chunk session, guided generation, greedy, 30 s, error mapping. `OnDeviceModelProbe`-gated fixture chunk.
13. **`MovieScreenText`** (§5.3): keyframes through `AVAssetImageGenerator`, `PixelBufferImages`, `VisionTextReader`, confidence ≥ 0.5; `VisionProbe`-gated test on a generated movie. Commit 11–13 as `Captions: macOS adapters (speech, on-device model, screen text)`, push, open PR 3, mark ready, ledger each S24 answer from the `macos` job.
14. **The pane** (`Sources/BugeyeApp/Captions/CaptionsPane.swift`): renders the model; the consent alert as a sheet; macOS tests render each status and press the alert's buttons.
15. **Debug commands and wiring:** `DebugCaptionsCommands.swift` (`captions.state`, `captions.prepare`, `captions.result`), `CaptionsWiring.modules = [CaptionsModule()]`, `install` registers the pane and the commands and returns the pipeline with one shared `AppleSpeechTranscriber`; the log closure maps to Logger category `captions`. macOS test: `CaptionsWiring` installs the pane and returns a pipeline (`AppContext.testing`).
16. **Checklist** `docs/checklists/wave-2-captions.md` (spec §8 item 5). Commit 14–16 as `Captions wiring: the Captions pane, the pipeline, debug commands`; open PR 4 with `needs-mac-check` and a `CLAUDE.md changes` block; it merges first of the wiring PRs, after motion's last PR.

## Review Focus

- **Privacy:** nothing but redacted transcript words, redacted draft texts and `forClaude` terms reaches `LLMClient`; no log line carries words, terms, cue text, OCR text or answer text (S18); typed text can't enter (the timeline can't hold it, OCR terms reach Claude only when spoken).
- **Redaction gaps:** a secret split by the recogniser into pieces no rule matches when joined by spaces ("s k dash ant …"); a spoken email ("morgan at example dot com") isn't flagged.
- **Fallback bookkeeping:** origin and notice for mixed chunk outcomes; the reason shown is the first raw chunk's; `sentToClaude` across fallbacks.
- **Cancellation:** every await in the pipeline is followed by a cancellation check; a cancelled run returns `CaptionResult.cancelled`.
- **Apple APIs** settled on CI (S13, S24): availability cases, contextual strings, `GenerationError` names, buffer formats.
