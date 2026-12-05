# Backlog

Minor findings from final reviews, and work noticed but out of scope. Newest first. Each entry: date, source (PR or review), the finding, where.

Wave 2 contracts (#33), final review Minor findings (5 Dec 2026):
- M1: `CaptureFileWriter.move(…, identity: .keep, attributesFrom:)` gives the moved file `other`'s capture ID (spec-literal, documented, ledgered). Consider skipping `identityAttribute` from `other` under `.keep`, as an amendment, if a second caller appears; the timeline passes `.new`.
- M4: `GifPlan.budgetedSize` keeps the spec's 16 px floor even when that leaves the total over `pixelBudget` (20 × 100 000 px at 60 s / 24 fps → 16 × 22 821). Only absurd aspect ratios reach it; decide whether the height should shrink further.
- M6: `JSONValue` decodes an integral number as `.integer`, so `.number(1.0)` round-trips to `.integer(1)`. Harmless for schemas; document or compare numerically if a caller ever relies on it.
- M7: `FakeMediaExporter` reports `GifPlan.outputSize` for GIFs without `budgetedSize`, so long GIFs report a larger size than the real exporter will.

Wave 1 epics, moved from their ledgers by the wave-closing PR (5 Dec 2026, contracts K39). Each item keeps its source; the ledger named after each epic has the context.

Capture (#28), from `docs/ledgers/wave-1-capture.md`:
- `CaptureWiring` could take its adapters from `AppServices` (or the registrar install its Carbon handler lazily), so shell tests don't install a Carbon event handler (slice 5 review M1).
- Hotkey letters use US key positions (`kVK_ANSI_*`); resolve them through the current keyboard layout (`UCKeyTranslate`) so a letter binding works on AZERTY (slice 3 review M5).

Quick Access (#19), from `docs/ledgers/wave-1-quick-access.md`:
- Final review of #19, M8 (30 Nov 2026): `runBuiltIn` should keep the caller's trigger and log `no thumbnail for <id>` (or act on the file directly) when the capture has no thumbnail; needed when collections or Find Capture run Delete.
- claude-review on #10 (28 Nov 2026): a Save finishing after its capture was deleted leaves the moved file in the save folder. Unreachable in Wave 1 (only Quick Access publishes `deleted`, and its Delete is refused during a Save, P6). Decide when a second `deleted` publisher arrives (Duplicates).
- Final review of #11, M7 (28 Nov 2026): the macOS tests don't assert the panel became key on hover, nor call `dragProvider()` on a real file; the Mac batch (spec §8.4) covers both.
- Final review of #10, M4 (28 Nov 2026): a `created` for an id whose panel is still fading out would show a new panel that the old `fadeOutFinished` then closes. Unreachable in Wave 1 (no publisher re-creates an id). Fix: ignore `created` while the id is fading, or close it first.
- Final review of #10, M6 (28 Nov 2026): `loggedDecorations` keeps one short string per capture that had a duplicate decoration; prune it on dismissal.
- Final review of #8, M2 (28 Nov 2026): `QuickAccessFileActions.run` is synchronous; only the controller's `Task.detached` keeps it off the main actor. Making it `@concurrent async` would enforce that in the type.
- Final review of #8, M4 (28 Nov 2026): small test gaps: a `.selection` handler answering `.hidden` or `.disabled`; a second `.suggestedAction` reported; Save As… of a recording; Save As… over an existing different file.
- Q12: a new capture still pushes the hovered thumbnail up one slot, and on a one-slot screen a hovered thumbnail plus the new one exceed the limit (`design/02` §4). Kept as documented.

Editor (#26), from `docs/ledgers/wave-1-editor.md`:
- Executor tests: a non-isolated group's single-fill alpha, line joins, a vertical gradient (final review A, Minor 6).

Recording (#25), from `docs/ledgers/wave-1-recording.md`:
- 2026-11-30, PR #25 review M3 (shell-owned file): `CaptureDevices.cameras()` and the bubble ask for `.continuityCamera`, and `Resources/Info.plist` has no `NSCameraUseContinuityCameraDeviceType`. The Mac batch checks whether an iPhone camera is listed; if not, the shell's owner adds the key.
- 2026-11-30, PR #25 review M2: device discovery (`AVCaptureDevice.DiscoverySession`) runs on the main actor after each selection and bar update; cache the lists when the bar opens or refresh them off the main thread.
- 2026-11-30, PR #25 review M6: recovery's live-take set comes from `requests`, which Stop clears, so a converting take is protected only by the 10 s quiet period (harmless at launch; the comment overstates it).
- 2026-11-30, PR #25 review test gaps: the launch step's recovery Task isn't awaitable from tests; quit through `context.termination.shouldTerminate()` isn't driven; `RecordingWindows.handlers` never runs in tests.
- 2026-11-30, CI (proposal, needs a contract amendment K2; not changed here): `linux.yml` installs `make` with `apt-get` at the start of the job, so an Ubuntu mirror outage fails the required `linux` check before any code runs (#24, runs 46422697114 twice). Proposal: use an image that already has `make` (or call `swift build` / `swift test` directly, as the Makefile does), so the job doesn't depend on the apt mirrors.
- 2026-11-28, PR #16 review minor 3: a take kept after "Couldn't save the recording" would be "recovered" at the next launch with "Bugeye quit while recording". The controller (slice 6) marks such takes (e.g. `Take-<uuid>.undelivered`) and recovery skips or words them differently.
- 2026-11-28, PR #23 review minors: the countdown's Esc by `keyDown` 53 in the test; drive the Recording pane's binding in its test; the notice's folder from `GeneralSettings.displayedFolder`; a `NoFreeName` delivery test (V24); `pixelsPerPoint` from the stream's pixel scale; the timeline's `end` at Stop's host time; §8 log details (`converted in` ms, `discarded <take>`, unknown disk); a confirm for a session already over is not shown; events raised during `execute` queued, not nested; the bubble corner reset on `.create`.
- 2026-11-28, PR #25 review minors: the wiring tests drive quit through `context.termination` and recovery's delete list, quiet period and timeline move.
- 2026-11-28, PR #4 review M6: `TimelineRecorder.init` creates the folder and file synchronously in the caller's context; the controller (slice 6) must create it off the main actor, or the recorder gains an async factory.
- 2026-11-28, PR #4 review I1: slice 4's `AXPointReader` must set `AXUIElementSetMessagingTimeout` (≤ 250 ms) and run off the cooperative pool.

OCR (#15), from `docs/ledgers/wave-1-ocr.md`:
- (PR #15 review I2, 30 Nov 2026) `ImageIOFileReader.pixels(of:rows:)` decodes a PNG from the top for every strip: a 60,000 px scrolling capture (Wave 2) would decode it about 30 times. Measure in the Mac batch; for Wave 2, decode once into a strip cache, or use an incremental source.
- (PR #5 review M2, 28 Nov 2026) `FindTests`: `emojiAndCombiningMarksCountAsOneCharacter` has no uncomposable combining mark (add `q\u{301}` found by `q`); `aMatchOfOnlySpacesInsideTheLineIsSkipped` only exercises the whitespace-query guard (the nil-box skip looks unreachable); a hand-built line with decomposed text matched by a precomposed query is untested.
- (PR #5 review M4) A line starting with a stray combining mark (`"\u{301}ab"`) makes `matches(of: "ab")` return `0..<3`: characters that fold to nothing are absorbed at a run's start. Follows the spec's wording; at most a comment.
- (PR #5 review M5) `eventually` (test helper) polls with real 1 ms sleeps; it is used from slice 2 on.
- (PR #5 review M7) `FakeTextReaderTests` waits with unbounded `while … { await Task.yield() }` loops; a broken fake would hang the test instead of failing it.

Final review of the Wave 1 contracts (PR #3, 28 Nov 2026), Minor findings not fixed in its fix pass:
- M1: `CaptureFileWriter` failure paths without a test: a cross-volume `move` whose final source removal fails (the placed copy must be removed and the source kept), a failed `copy` leaving its source untouched, and `write(requireExisting: true)` failing part-way (temp removed, target untouched). Add a seam for the source removal and the three assertions. Where: `Tests/BugeyeCoreTests/CaptureFileWriterContractTests.swift`.
- M5 (noted, not fixed): `TerminationGate` has no timeout; a participant that never returns keeps the app in `.terminateLater`. The spec asks for none; the doc comment now says participants must not rely on default-mode run-loop sources. Consider logging a participant that takes longer than a few seconds. Where: `Sources/BugeyeFeatures/TerminationGate.swift`.
- M6 (partly): `AppServicesTests` still uses `"/Users/m"` as its home (Wave 0's precedent; nothing writes there today). Once epic installs run inside `AppServices`, pass a `TempDirectory` home. Where: `Tests/BugeyeAppTests/AppServicesTests.swift`.

- 27 Nov 2026, PR #2 claude-review: `scripts/guards.sh` checks workflow conditions by substring (comment lines now excluded). Parse the YAML per job (e.g. `yq`) and require the same-repository and draft conditions on each job's `if:`, so a weakening `||` branch can't pass. Where: `scripts/guards.sh` rule 5.

- 27 Nov 2026, PR #2 claude-review (round 3, Minor): `CaptureFileWriter` doesn't fsync the temp file before `rename(2)` (the POSIX mode is now kept; creation date and ACLs are not). Where: `Sources/BugeyeCore/Files/CaptureFileWriter.swift`.
- 27 Nov 2026, PR #2 claude-review (round 6, Minor): the debug channel `chmod`s its socket to 0600 after `bind` (wrap `bind` in `umask(0o177)`), and `stop()` closes the listener fd while the accept thread may still poll it (let the accept loop close it on exit). Round 8 adds: or put the socket in a 0700 directory, and check the `chmod` result (`start()` also unlinks whatever is at the path). Where: `Sources/BugeyeApp/DebugChannel.swift`.
- 27 Nov 2026, PR #2 claude-review (round 8, Minor): a Keychain read error (locked keychain, access denied) is treated as "no key": `AIKeySettings.hasKey` and `AnthropicClient.send` use `try?`, so the pane shows "No key saved." and the user may overwrite a good key. Needs a spec status line such as "Couldn't read the Keychain." Where: `Sources/Core/AICore/AIKeySettings.swift`, `Sources/Core/AICore/AnthropicClient.swift`.

Final review of Wave 0 (PR #2, 28 Nov 2026), Minor findings:
- M1: done in the fix pass (PR #2): Keychain writes are serialized and reads wait for a pending write.
- M2: `CaptureFileWriter` turns a symlinked capture path into a regular file with the link's mode and leaves the target stale. Resolve symlinks at the top of `write`; test with a symlink. Where: `Sources/BugeyeCore/Files/CaptureFileWriter.swift`.
- M3 (resolved in PR #3, 28 Nov 2026): the writer's temp name is now `.bugeye-<uuid>.tmp`, so long names no longer fail with ENAMETOOLONG.
- M4: the AI key field keeps the typed key after Save, and a second Save resets "Key works." Clear `typedKey` after a successful save. Where: `Sources/BugeyeApp/SettingsWindowController.swift`.
- M5: `claude-review.yml` uses moving tags for `actions/checkout` and `anthropics/claude-code-action` in the secret-bearing job; pin full SHAs, and add `persist-credentials: false` to the checkout. Also (later review): on a manual run, read `.head.sha` in the fork-check step and check out that SHA, so the head can't change between the check and the checkout.
- M6: `FeatureRegistry` doesn't reserve the shell's own claims (the `ai` pane id, ⌘, and ⌘Q); seed `conflicts(in:)` with them. Where: `Sources/BugeyeFeatures/FeatureRegistry.swift`.
- M7: the guards' Apple-only import list misses Combine, OSLog, CryptoKit, UniformTypeIdentifiers, Network, FoundationModels, AppIntents, QuartzCore, CoreServices, UserNotifications; an import inside `#if canImport` passes. Extend the list and self-test. Where: `scripts/guards.sh`.
- M8: `AnthropicClient.send` reads the Keychain synchronously and stays off the main actor only because `NonisolatedNonsendingByDefault` is off; mark it `@concurrent` or read the key in a detached task, and extend the main-actor probe test to it.
- M9: `.gitignore` doesn't list `docs/rd/` and `t.md` (CLAUDE.md says to keep them untracked).
- M10: `#if DEBUG` blocks sit inline in `AppDelegate.swift`, against the `Debug*.swift` rule; move them to an `AppDelegate` extension in `DebugAppWiring.swift` or note the exception in CLAUDE.md.
- M11: a skipped required check (`linux`/`macos` on a fork PR) counts as passing in GitHub rulesets, so a fork PR could merge without CI. Harmless for a one-user repo; note it in the ruleset or require the review too.
- 28 Nov 2026, PR #2 claude-review (Minor): the debug channel serves clients one at a time on its accept thread, and `SO_RCVTIMEO` is per read, so a client trickling a byte every few seconds blocks all others. Add an overall per-connection deadline (~30 s) or a thread per client. Where: `Sources/BugeyeApp/DebugChannel.swift`.
