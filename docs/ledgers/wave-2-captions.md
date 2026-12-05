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
| PR 1 | ready | 2abf80c | #38; `linux`, `macos`, `review` green on 2abf80c; claude-review: 1 Minor (partial-match test), fixed in a95c678 |
| 9 | done | 013914c | seen failing on the missing names; a first draft hung the cancellation test (the harness's instant sleep ended the screen budget before the gate held), fixed in the harness |
| 10 | done | 508274e | seen failing on the missing names |
| review PR 2 | done | 7ca6ec3, f8a9546 | fresh final review of #41: 0 Critical, 2 Important (tests), 6 Minor |
| 11–13 | done | (adapters branch) | not compiled here; `macos` run 47529559939 green on the first try |
| review PR 3 | done | 7a53d15, 8e5bca9 | fresh final review of #48: 0 Critical, 7 Important, 7 Minor; fixes green on 8e5bca9 |
| PR 1, amendment | merged | #38, #46 | |
| 14–16 | done | (wiring branch) | pane, debug commands, `CaptionsWiring`, checklist; not compiled here, the `macos` job is the check |

## Rulings

Plan rulings P1–P12 are in the plan. Every later deviation is recorded here as `Ruling: <what and why> (cost if wrong: …)`.

- Ruling: stacked PRs (plan table) are each opened against `main`; the later PR's diff includes the earlier one until it merges. GitHub's CI only runs on PRs to `main`, so stacking onto a branch would leave a PR without `linux`/`macos`. (cost if wrong: low; review reads a larger diff.)
- Ruling: with Claude chosen, a Claude failure re-chunks this chunk and every later one with the on-device limits (8 spans, 120 words) before the on-device path runs; Claude's chunks (up to 120 spans) would overflow the on-device model. `.cleaning(fraction)` uses the new total. (cost if wrong: none.)
- Ruling: a cached transcript (Redo Captions) skips screen reading (spec §7), but the vocabulary still comes from the timeline's element titles and app names, so cleanup keeps those product names. (cost if wrong: low; OCR-only terms aren't used on a redo.)
- Ruling: a half of a `.tooLong` split that fails is raw with `.busy` when the model was busy, else `.failed`; it isn't retried (spec: "tries each half once"). A `.busy` retry that then answers `.tooLong` is split like a first answer. (cost if wrong: low.)
- Ruling: chunks left raw because the on-device model is unavailable get no `chunk …` log line (§5.8 names no failure for them); the result line carries the outcome. A failed transcription logs `transcription failed <case>` (case name only). (cost if wrong: none.)
- Ruling: `CaptionPipeline.claudeReason(for:)` is public so the mapping table is tested directly. (cost if wrong: none.)
- Ruling: `VocabularyStopWords` keeps the first 200 words of the frequency list; "open", "close" and "start" fell past 200, so a capitalised `Open` on screen is a term. UI verbs as terms are harmless: `forClaude` sends them only when spoken, and spelling them as on screen is what cleanup wants. (cost if wrong: none.)

- Ruling (final review of #38, I1 Important): a chunk boundary could cut a secret in two (`card 4111 1111 | 1111 1111`, `password: | hunter22`), and each half was sent unredacted. `CleanupChunk` gains `flagged` (global indices), which `CleanupChunker.chunk` fills by reading the chunk with 16 words of context on each side; the Claude cleaner redacts and restores with those flags plus its own. Test `aSecretSplitAcrossChunksIsRedactedInBoth` failed first. (cost if wrong: none.)
- Ruling (final review of #38, I2 Important): three validator rules had tests that passed with the rule deleted. Each rule now has a case that breaks only it; checked by deleting each rule in turn (run length, share, 84 characters, 40 words: each fails exactly its own test). (cost if wrong: none.)
- Ruling (final review of #38, M1): stale `R4`/`R6`/`R2` references corrected to plan rulings P4, P6, P2. M4's two untested redaction paths (a draft text with no flagged word, two placeholders in one span) now have tests. (cost if wrong: none.)

- Ruling (final review of #41, I1 Important): "the reason shown is the first raw chunk's" had no test; `theFirstRawChunksReasonIsShown` fails when the first reason is overwritten (mutation checked). (cost if wrong: none.)
- Ruling (final review of #41, I2 Important): the re-chunking after a Claude failure had no test; `aClaudeFailureReChunksForTheOnDeviceModel` fails without it (mutation checked). (cost if wrong: none.)
- Ruling (final review of #41, M5, M6): `sentToClaude` now uses the reason mapping (a cleaner's own `.llm(.missingKey)` sends nothing; test failed first); the second half of a `.tooLong` split checks cancellation first. (cost if wrong: none.)
- Ruling (final review of #41, M4): Download Now waits (at most 1 s) for the download to report itself running before the first read, so `Downloading…` is the first status. The new test passed before the change (the fake's scheduling happens to order it); kept as a guard. (cost if wrong: none.)

- Ruling (task 11): the run-to-word splitting is `SpeechWords` in `BugeyeCore/Ports/Captions/` (portable, tested on Linux) instead of inside the adapter; the adapter only turns `AttributedString` runs into `SpeechRun`s (tested on macOS with hand-built attributes). (cost if wrong: none.)
- Ruling (task 11): no `AVAudioConverter` fallback. `AVAssetReader` decodes into any linear-PCM format the analyzer asks for (rate, channels, sample type, interleaving are its output settings), so the reader is asked for the analyzer's format directly; a reader failure is `failed("recognition")`. (cost if wrong: low; a format the reader refuses would fail transcription, seen in the Mac batch.)
- Ruling (task 11): the speech adapter's own log lines (`speech <n> words in <s> s`, `speech model download ok|failed`) carry counts only. (cost if wrong: none.)
- Ruling (task 12): `GenerationError.concurrentRequests` maps to `.busy` like `.rateLimited` (both mean "try again shortly"). (cost if wrong: low.)
- Ruling (task 13): the macOS tests reuse the OCR epic's `VisionCapability` and `DrawnText` (same test target) rather than copying them. The tone fixture is written with `AVAssetWriter` as AAC in an `.m4a`. (cost if wrong: none.)
- Ruling (S13, S24): first compiled on the `macos` job (run 47529559939, `xcode-27`) with no change: `SpeechTranscriber.isAvailable`, `supportedLocale(equivalentTo:)`, `installedLocales`, `AssetInventory.assetInstallationRequest(supporting:)`, `SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith:)`, `analyzeSequence`, `finalizeAndFinish(through:)`, `cancelAndFinishNow()`, `AnalysisContext.contextualStrings[.general]` with `analyzer.setContext(_:)`, the `audioTimeRange`/`transcriptionConfidence` attributes (settable on a hand-built `AttributedString`), `SystemLanguageModel.Availability` with `appleIntelligenceNotEnabled`/`deviceNotEligible`/`modelNotReady`, `supportsLocale(_:)`, and `GenerationError.exceededContextWindowSize`/`rateLimited`/`concurrentRequests`/`guardrailViolation` all exist as the spec assumed. So contextual strings do reach the recogniser (S24); whether they change spelling is the Mac batch's `recordsWhetherVocabularyChangesSpelling`. (cost if wrong: none.)

- Ruling (final review of #48 and claude-review, I1 Important): an audio-reader failure was swallowed and gave a short transcript; it now fails the transcription as `failed("recognition")`. A file AVFoundation can't open is `unreadable` (`failed("unreadable")`), not "no audio" (M4). Test `anUnreadableFileIsNotSilent` (macOS, not compiled here).
- Ruling (final review of #48, I2 Important): the no-audio check runs before the asset check and any download, so a silent recording never downloads the model (S11 "at once"); its test now runs wherever speech exists, installed or not.
- Ruling (final review of #48, I3/I4 Important, and claude-review Minor): every exit from recognition finishes the analyzer and cancels the feeder, collector and timer; a deadline reads as `failed("timeout")` even when `cancelAndFinishNow()` makes `analyzeSequence` throw.
- Ruling (final review of #48, I5 Important, and claude-review Minor): the on-device 30 s bound is a race of the model task against a timer through a once-only continuation; the model task is cancelled and abandoned, so a call that ignores cancellation can't hold the pipeline. Test `theTimeoutHoldsAgainstAStuckCall`.
- Ruling (final review of #48, I6/I7 Important): the synthesizer test helper keeps the synthesizer alive, locks its sink, gives up after 30 s, requires word markers, and picks the `byteSampleOffset` unit (samples or bytes) that keeps every marker inside the file. Unverified which unit macOS 26 uses; the Mac batch's S22 check settles it.
- Ruling (final review of #48, M5): no change; `MediaRange.duration` already clamps at 0, so a reversed run can't give negative word lengths.

- Ruling (copied from the contracts ledger, K39): amendment #46 rewords `AppServicesTests` so it holds before and after the captions wiring; the wiring's own tests pin the real pipeline (`CaptionsWiringTests`). (cost if wrong: low.)
- Ruling (task 15): debug handlers are synchronous, so `captions.state` answers the last read and starts a new one (also read once at launch); `captions.prepare` uses a fresh `CaptureID` and the movie's own duration. (cost if wrong: none; debug builds only.)
- Ruling (task 14): the pane shows each option's note under it (radio group), and the consent alert's dismissal by any means other than `Use Claude` is `Cancel`. (cost if wrong: low.)

- Ruling (final review of #51, I1 Important, and claude-review): `captions.prepare` split on spaces, so every recording path (names hold spaces) and the timeline under "Application Support" broke. The timeline now starts at the first " /"; a missing movie answers `error: movie path`, an unreadable timeline `error: timeline`. Tests `preparePathsMayHoldSpaces`, `prepareRefusesAMissingMovieOrTimeline` (macOS).
- Ruling (final review of #51, I2/I3 Important): the checklist installs a debug build, defines the `dbg` helper and gives exact commands for D–F; B.3 quotes the full S19 "off" line and says to turn Apple Intelligence off for that step. A.1 and B.1 quote the Claude note and the alert body verbatim (M7).
- Ruling (final review of #51, minors): `captions.state` reads have a generation check and the JSON is tested whole; the pane render test is named a smoke test and asserts the model's text; `SpeechWords` documents that leading rangeless text with no following word is dropped. Not changed: `AppServicesTests` (contract, M5) and the alert's SwiftUI buttons themselves (not reachable from a unit test; the binding and model actions are).
- Ruling (main f331800 red on macOS): `theTimeoutHoldsAgainstAStuckCall` asserted a 2 s wall-clock bound and took 2.4 s on a loaded hosted runner. The race's timer is now injectable (`race(_:timer:)`; production passes a 30 s sleep), and the test fires it itself while the call is held by a latch that ignores cancellation. It then checks the race answered `.failed`, cancelled the call and left it running. A race that waited for the call never returns and the test's one-minute time limit fails it. Two more cases are covered: a quick call wins, and cancelling the caller answers `.cancelled`. No other captions test asserts wall-clock time (checked by search). (cost if wrong: none.)
- Ruling (Mac batch and manual pass on #51): reported good by the user, values not reported. The vocabulary line (S24), the S22 timing result and the background `busy` count (S17) weren't sent, so they stay unrecorded, and the S22 marker unit (samples or bytes, ruling above) is still unverified until a run prints it (claude-review of #52). (cost if wrong: low; a later run can print the values.)

## Answers settled on the SDK (S13, S24)

From the `macos` job, run 47529559939 (`xcode-27`, hosted runner), test output `captions-sdk:`:
- Every Speech and FoundationModels name the spec assumed compiled unchanged (see the S13/S24 ruling above). Contextual strings: `AnalysisContext.contextualStrings[.general]` + `SpeechAnalyzer.setContext(_:)` exist, so the vocabulary reaches the recogniser.
- On the hosted runner: `SpeechTranscriber.isAvailable == false`, so `availability()` is `unsupported` and `bestAvailableAudioFormat` is nil; `SystemLanguageModel` is `unavailable(deviceNotEligible)`, mapped to `notSupported`. `SpeechProbe` and `OnDeviceModelProbe` tests report `Not run: …` there, and the Vision-gated screen test reports its OCR reason. They run in the Mac batch.
- Still unrecorded (the Mac batch was reported good without values): whether the vocabulary changes spelling (`recordsWhetherVocabularyChangesSpelling` prints it), the S22 timing values and marker unit, and background rate limiting (S17).

## Waiting on user

Nothing: the Mac batch and the manual pass on #51 were reported good (values not reported).

## Backlog

- (#38 review M2) Spoken forms of secrets aren't flagged: `my password is hunter22`, `morgan at example dot com`, `sk dash ant …`. design/07's rules need `:` or `=`; S7 names only those rules. A transcript-only rule (`password|passcode|pin` followed by a value, a spoken-email shape) would close it.
- (#38 review M3) `forClaude`'s fuzzy match lets short on-screen names through (`Mike` when "like" is said: distance 1 at length 4, as §5.3 allows). Consider an exact normalised match under 6 characters.
- (#38 review M5) A single-word element title that isn't name-like (`inbox`) isn't kept, though §5.3 keeps titles of up to 4 words whole; harmless for spelling.
- (#41 review M1) Cancelling while reading the screen isn't timed: a regression that waited for the 15 s budget would still pass.
- (#41 review M2) Cancelling during the 2 s busy-retry wait, and the loop-top cancellation check, have no tests.
- (#41 review M3) The pane model's generation check has no test (needs a fake whose availability can be held).
- (#48 review M1) `AnalyzerInput(buffer:)` carries no start time; an audio track that starts after the video would shift word times. Pass `bufferStartTime:` if the Mac batch's timing check shows an offset.
- (#48 review M2, claude-review) The analyzer's input stream is unbounded: the reader can run ahead of recognition (about 230 MB per hour at 16 kHz Float32). Add backpressure if long recordings show memory pressure.
- (#48 review M3) A stalled model download has no deadline of its own; cancelling the preparation stops the wait.
- (#48 review M6) The S22 test transcribes a `.caf`, not a movie; the movie path is the tone test's.
- (#38 review M6) Ranking ties sort case-sensitively (`Zebra` before `apple`).
