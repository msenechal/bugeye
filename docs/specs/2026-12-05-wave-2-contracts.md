# Wave 2: Contracts

**Status:** approved 5 Dec 2026 (after the Wave 2 spec review and decisions B5–B8; user confirmed the automatic-zoom quick GIF, remembered export choice and disclosure-first "Sent to Claude") · **Date:** 5 December 2026 · **Process:** spec (this) → plan → execution → final review → fix pass

Wave 2 builds the **recording timeline window**: after a recording, Bugeye plans zooms from the event timeline Wave 1 records, transcribes the speech on device, cleans the captions up (on device, or with Claude if you choose), and lets you trim, edit zooms and captions, preview, and export an MP4 (captions off, burned in, or a `.srt` beside it) or a GIF. It runs as four epics in four parallel cloud sessions (`design/14` R1), after one small pull request, **the Wave 2 contracts PR**, lands every shared type, port, amendment and shell change they need. This spec and the four epic specs (`docs/specs/2026-12-05-wave-2-{motion,captions,export,timeline}.md`) were written together; where they disagree, this spec wins.

## 1. Decisions

B1–B4 from your brief (5 Dec 2026); B5–B8 from your answers to the spec drafts (29 Nov–5 Dec 2026). Each epic spec copies the rows it depends on.

| # | Question | Decision |
|---|---|---|
| B1 | Auto-zoom | **Planned after recording, from the event timeline** (clicks, cursor path, scrolls, focus, element frames). Shown as zoom segments on the window's timeline that you can drag, delete or add, previewed, and baked in on export. The default plan must look good with no edits. Never live during recording. |
| B2 | Captions | **Speech is always transcribed on device** (Apple's `SpeechTranscriber`, word timings). Cleanup (punctuation, filler, product names from the recording's on-screen text, readable cue breaks) runs on **Apple's on-device Foundation Models** by default. A setting switches cleanup to **Claude** (your API key; sends only transcript text and on-screen vocabulary, after redaction; never audio or video). No key, offline or a refusal falls back to on-device, then to the raw transcript. Silent recordings get **action captions** from the timeline (B5, ruling N13). |
| B3 | Language | **English only.** |
| B4 | Scope | **One timeline window**, grown from `design/04`'s trim window: trim the ends, edit zoom segments, edit caption text and timing, preview, then export MP4 (captions off / burned in / `.srt` sidecar) or GIF. Transcript-based cutting and silence cuts stay in M13. |
| B5 | Silent recordings | **Template action captions, on by default**, with a setting to turn them off (`captions.describeActions`, default true). Confirms N13. |
| B6 | When captions are made | **The first time a recording is opened in the timeline window.** Confirms captions S1: nothing is transcribed or sent after a recording that is never opened. |
| B7 | MP4 caption default | **The MP4 export's Captions option defaults to `Burned in` when the recording has captions, `Off` when it has none** (changed from `Off` always). The sheet remembers your last choice as before; `burnedIn` is the remembered key's default (timeline L11, L23). |
| B8 | Quick Access GIF | **Quick Access ⋯ → `Export GIF…` is back on recordings, as in the first build**: it exports the whole recording (no trim) with the window's GIF settings, as a new capture, with progress and the window's GIF failure strings. The timeline epic owns it (N33). Changes N14. |

Standing rules applied, not reopened: R10 (CI only on ready PRs), R11 (sessions write their own plans), the 29 Nov hardware-probe ruling (a hardware-dependent test gates on a probe and reports `Not run: …` with the reason, never passes), the privacy rules (typed text and secure fields never stored or sent; Claude opt-in per feature, key in the Keychain, redact before sending, local fallback).

Rulings I made (each can be overturned at approval; cost if wrong in brackets):

| # | Ruling | Why |
|---|---|---|
| N1 | **Four epics, branch prefixes `feat/wave2-<epic>-`:** `motion` (portable zoom planner, camera path, caption timing and line breaking, action captions, SRT, the frame composer), `captions` (speech and on-device model adapters, Claude cleanup, redaction, vocabulary, the caption pipeline, the Captions settings pane), `export` (the compositor, preview composition, MP4 and GIF encoders), `timeline` (the window, its editing model, its store, delivery, the Quick Access actions `Edit` and `Export GIF…` and the wiring). | The four meet only at four seams (`MotionEngine`, `CaptionPreparing`, `MediaExporting`, `FrameComposing`), each a contract with a fake, so no epic waits on another until the timeline's wiring PR (§9). A fifth "settings" or "AI" epic would have nothing alone. [Medium: if motion slips, the timeline's wiring waits.] |
| N2 | **The contracts PR lands first, alone, from one session** (`feat/wave2-contracts`, ledger `docs/ledgers/wave-2-contracts.md`), only after the Wave 1 wave-closing PR (`feat/wave1-contracts-claude-md`) has merged. No epic session starts before it merges. After the merge the contract is frozen (Wave 1 K2): changes go through `feat/wave2-contracts-<slug>` amendment PRs, contract files only, ruling in this ledger only, copied by each affected epic into its own ledger (Wave 1 K39). | Wave 1's process worked; the closing PR edits `CLAUDE.md` and `docs/backlog.md`, which this PR must not race. [Low] |
| N3 | **What is contract: anything two Wave 2 epics use, or the shell needs** (Wave 1 K3). Single-epic ports live in their epic's folders: the speech port and the cleanup port are the captions epic's (`Ports/Captions/`, §4.4). | Keeps this PR small. [Low] |
| N4 | **The shared document is `RecordingEdit`, in `BugeyeCore/Motion/`.** It holds the trim range, the zoom segments and the caption cues of one recording, in **source time** (seconds from the source's first frame); trim applies only at export and in the preview's play range. Its `normalized()` is the one rule set every epic relies on, implemented and tested here. | Three epics read it and two write it; one normaliser prevents the "window allows, exporter rejects" class. Source time means a trim change never moves a zoom or a caption. [Low] |
| N5 | **Wave 0's `SpeechTranscriber` port and `TranscriptSegment` are replaced** (amendment A1): Apple's macOS 26 Speech framework has a class named `SpeechTranscriber`, and the adapter imports both (`design/11` §6, name clashes). The new port is `SpeechTranscribing` with word timings (`SpeechTranscript`, `SpokenWord`), moved to the captions epic's folder. `SpeechTranscript` (not `Transcript`) because FoundationModels has a `Transcript` type. | Nothing uses the Wave 0 shapes. [Low] |
| N6 | **`LLMRequest` gains `outputSchema`** (amendment A2): `AnthropicWire` sends it as `output_config.format = {type: "json_schema", schema: …}` beside `effort`. Machine-read results use structured outputs, never prose parsing (`design/13` §5, the `claude-api` skill, Dec 2026). | The Claude cleanup reads JSON; prefill and forced `tool_choice` are rejected on `claude-opus-5-5`. [Low] |
| N7 | **`AppContext` gains `llm: any LLMClient`** (amendment A3), the one `AnthropicClient` `AppServices` already builds; `AppContext.testing` gains `llm: FakeLLM = .init()`. The model stays `general.settings.aiModel` (`ai.model`, default `claude-opus-5-5`). | The captions wiring needs the client and no epic may build a second. [Low] |
| N8 | **The frame composer is a pure display list per output frame.** `FrameComposing.displayList(at:)` returns a `DisplayList` that draws the source frame (registered by the caller as image `"frame"`) scaled and offset by the camera, clipped to the output, then the burned-in caption. The Editor's executor (`MacAdapters/DisplayList/`, contract from Wave 2 on) draws it, in the preview, the MP4 export and the GIF export alike. No new `DisplayCommand`: a zoom is an `image` command with a larger rect inside a clip. | `design/14` §2 "one motion engine": one renderer for preview and export, Linux-testable as golden JSON, and reusable by Wave 4's guide video. [Medium: if Core Graphics scaling of a 5K frame per frame is too slow for live preview, the preview renders at the view's size (export §5.2) and a Core Image path inside `FrameCompositor` is an export PR (N29).] |
| N9 | **One motion seam, `MotionEngine`** (§4.2), implemented by the motion epic, faked here. The timeline epic and the captions epic call it; neither imports `MotionCore`'s internals. `BugeyeApp` links `MotionCore`, so the timeline's wiring passes `Motion()` in. | `RecordingCore` and `AICore` can't depend on `MotionCore` (area cores depend only on `BugeyeCore` and `BugeyeFeatures`, Wave 0 P14). [Low] |
| N10 | **One caption seam, `CaptionPreparing`**, that never throws: every fallback (Claude → on-device → raw → action captions) happens inside it, and its `CaptionResult.notice` carries the one line the window shows. The notice strings are contract (`CaptionNotice.message`, §4.3), so the two epics can't word them differently. | Wave 1's `AIKeyStatus.message` pattern. [Low] |
| N11 | **One export seam, `MediaExporting`** (§4.5): the export epic renders into a work folder; the timeline epic delivers (name, `CaptureFileWriter.move`, clipboard, badge, `created`). | Delivery needs the bus, the writer and the settings, which the window already has; the exporter stays a macOS adapter with no shell knowledge. [Low] |
| N12 | **Edit documents and cached transcripts are stored by capture identity** under Application Support (`Edits/<id>.edit.json`, `Transcripts/<id>.transcript.json`), written and deleted by the timeline epic only, deleted on `deleted` (as Wave 1 V5 did for timelines). | Same reasons as V5: nothing for Quick Access to move, nothing cluttering the save folder. [Low] |
| N13 | **Silent recordings get action captions, in scope, template only** ("Click Save", "Choose Export… in Keynote", "Press ⌘S"), from the timeline's click, element and key lines; never from typed text (the timeline can't hold it, Wave 1 V4). A setting turns them off; on by default. Claude never rewrites them in Wave 2. Confirmed by you (B5). | B2 asked for a decision. The generator is pure, small, and the same one Wave 4's guide needs (`design/14` §2); Claude prose for actions waits for the guide. [Low] |
| N14 | **No GIF recording format** in Wave 2; GIF is an export (B4), from the window's sheet or from Quick Access ⋯ → `Export GIF…` (B8, N33). `recording.format` stays reserved; `recording.gifWidth` and `recording.gifFps` (with `timeline.gifCaptions`) are the GIF export's remembered choices, shared by the sheet and the Quick Access item (as `design/04` §1.8 shared them). Changed by B8: the first draft dropped the Quick Access item. | One GIF pipeline, two entry points. [Low] |
| N15 | **Merge discipline (your Wave 1 lesson).** PRs merge **one at a time**. Before any Wave 2 PR merges, `main`'s head has green `linux` and `macos` runs. A wiring PR is additionally rebased onto that head and its own CI re-run green on the rebased commit, and the next wiring PR merges only after `main`'s run on the previous merge commit is green on both jobs. A red `main` freezes all merges until the fix merges (§9). | Four wiring PRs merged within a minute turned `main` red in Wave 1. [Low: a few hours of waiting.] |
| N16 | **Ownership is per wave in `scripts/ownership.sh`** (amendment A5): the script gains the Wave 2 table and keeps Wave 1's for late Wave 1 fix PRs, but any path a Wave 2 epic owns fails on every other branch. | Wave 1 fix PRs from Mac batches may still come; they must not reach Wave 2's folders. [Low] |
| N17 | **Hardware and model probes** (the 29 Nov ruling) gain three: `SpeechProbe` (`SpeechTranscriber.isAvailable` and an installed English locale; never downloads in CI), `OnDeviceModelProbe` (`SystemLanguageModel.default.availability == .available`), `EncoderProbe` (a 2-frame HEVC and H.264 encode succeeds). Hosted macOS runners can't grant Screen Recording, the microphone or the camera (as `RecordingHardwareTests` says, N31); Apple Intelligence and the speech assets are assumed absent there, so those tests report `Not run: …` on CI and run in the Mac batches. Each probe has an override that forces its tests to run (N24). Each epic writes its probes in its own test folder. | You asked for probes; the speech and model assets can't be assumed on a VM. [Low] |
| N18 | **No new `Package.swift` target.** The timeline and export epics' portable code goes in new subfolders of `RecordingCore` (`Timeline/`, `Export/`), which they own; the rest of `RecordingCore` is contract from Wave 2 on. The captions epic's portable code goes in `AICore/Captions/`; the rest of `AICore` stays contract. The export epic's AVFoundation code lives in `BugeyeApp/Export/`, as Wave 1's recorder did (Wave 1 V7), because it uses `RecordingCore/Export/` and `MacAdapters` can depend only on `BugeyeCore`; the captions adapters need only `BugeyeCore` and go in `MacAdapters/Speech/`. | `RecordingCore` already has `MediaTime`, `RecordingSettings` and `DiskGuard`, which both need; a new target costs a manifest change and buys nothing. [Low] |
| N19 | **Strings are settled in the epic specs**, except `CaptionNotice.message`, `CaptionResult.message`'s "Sent to Claude" suffix, the fallback phrases and `ExportError`'s descriptions, settled here (§4.3, §4.5). | `design/11` §7. [Low] |

Rulings added after the Wave 2 spec review (each cites its finding; cost if wrong in brackets):

| # | Ruling | Why |
|---|---|---|
| N20 | **Every notice after a send to Claude says so.** `CaptionResult.sentToClaude` is true when at least one request body was handed to `LLMClient.send` during that preparation (a `noKey` fallback sends nothing; a request that then failed in transport still counts). `CaptionResult.message` is `notice.message`, plus ` Sent to Claude: transcript text and matching on-screen words.` when `sentToClaude` is true and the notice isn't `.cleanedByClaude` (which already says it). `partlyRaw` carries the Claude reason too: `partlyRaw(claude:onDevice:)`. The window shows `result.message`, never `notice.message` alone (§4.3). | Wave 2 spec review, finding 2 (Critical): a Claude failure after some chunks were sent showed no "Sent" line, against `design/13` §5 rule 2 and captions S9; the strings are contract, so only this PR can fix them. [Low: a notice may say "Sent" for a request that never reached Anthropic; erring toward disclosure.] |
| N21 | **Burned-in captions scale with the export, not the drawing size.** `ComposerRequest.captionScaleHeight` (default nil = `outputSize.height`) is the height of the export the captions are sized for; motion sizes the font from it and scales to `outputSize` (motion Z19). The preview passes the MP4 export's height (the source's pixel height), so it shows the burned-in MP4 look at any view size; MP4 and GIF exports pass their own output height. | Wave 2 spec review, finding 11: with the font a clamped percentage of the drawing height, a 1000 px preview and a 5K export drew different captions, against export X1 ("what you preview is what you export"). [Low] |
| N22 | **Exports keep the source's preserved attributes** (amendment A7): `CaptureFileWriter.move(_:into:named:identity:attributesFrom:)` puts the preserved attributes (`isPreserved`) of `attributesFrom` on the moved file, then the identity. The timeline's delivery passes the source recording. | Wave 2 spec review, finding 8: an exported file is fresh from AVFoundation or ImageIO, so `move` alone carried no provenance and no `kMDItemWhereFroms` (`design/04` §2.13, `design/11` §6). The writer is contract; no epic could add it after the freeze. [Low] |
| N23 | **`TimelineFile` gets a public memberwise init** (amendment A8), so every epic's tests can build timelines in memory. | Wave 2 spec review, finding 14: `BugeyeCore/Timeline/` is contract and the struct has no public init; tests could only write and parse JSONL. [Low] |
| N24 | **Probe overrides:** `BUGEYE_REQUIRE_SPEECH=1`, `BUGEYE_REQUIRE_APPLE_INTELLIGENCE=1` and `BUGEYE_REQUIRE_ENCODER=1` make the tests gated on `SpeechProbe`, `OnDeviceModelProbe` and `EncoderProbe` run, and fail, whatever the probe says (as `BUGEYE_REQUIRE_VISION=1` does for the OCR epic's). Every Mac batch sets the ones for the tests it runs. | Wave 2 spec review, finding 15: without them a missing model in the Mac batch reads `Not run` instead of failing. [Low] |
| N25 | **A busy on-device model is its own reason.** `OnDeviceFallbackReason.busy` ("Apple Intelligence was busy"). The captions epic retries a rate-limited chunk once after 2 s, then leaves it raw with `.busy` (captions S17). Whether `LanguageModelSession` is rate limited while Bugeye is in the background is unverified; the captions Mac batch measures it and ledgers the answer, and the spec works either way. | Wave 2 spec review, finding 13: Bugeye is a menu-bar app and preparation can run while you work elsewhere; without a reason the raw chunks would blame a "failed" model. [Low: an unused case if the limit doesn't exist.] |
| N26 | **A cancelled `prepare` returns `CaptionResult(transcript: nil, cues: [], origin: .none, notice: .transcriptionFailed, sentToClaude: false)` at once**; the caller discards it (§4.3's doc comment, captions §5.1). | Wave 2 spec review, finding 19: the contract said "whatever it has", the captions spec a fixed value. [Low] |
| N27 | **Portable code logs through an injected closure** (`log: @Sendable (String) -> Void`, as `RecordingDelivery.Ports.log`); the wiring maps it to `Logger(subsystem:category:)`. `CaptionPipeline` and `TimelineSession` take one. | Wave 2 spec review, finding 20: `make guards` forbids `import os` in `Sources/Core`. [Low] |
| N28 | **`FakeMotionEngine.subtitles`** returns one line per non-empty cue, its 1-based index (`1\n2\n`). | Wave 2 spec review, finding 33: the marker string was undefined. [Low] |
| N29 | **A Core Image path inside `FrameCompositor` is an export PR**, not an amendment; an amendment is needed only if the display list or the executor must change. | Wave 2 spec review, finding 34: `FrameCompositor` is export-owned (`BugeyeApp/Export/`); N8 and export X6 mislabelled it. [Low] |
| N30 | **No per-recording Off / Auto / Manual zoom mode and no zoom settings in Wave 2.** Every recording with a timeline opens with the automatic plan; Remove All Zooms is "Off"; Add Zoom and editing are "Manual"; max zoom, ease and minimum hold are `ZoomRules` constants (motion Z3, Z4, Z5), tuned through `feat/wave2-motion-tuning`. | Wave 2 spec review, finding 35: `design/14` §2 R3 lists them and no ruling deferred them. B1 asks for a default that needs no edits. [Low: a mode setting is a small later pane.] |
| N31 | **N17 corrected:** hosted macOS runners can't grant Screen Recording, the microphone or the camera (`RecordingHardwareTests.swift`). | Wave 2 spec review, finding 26: N17 claimed the runners grant Screen Recording and the microphone. [Low] |
| N32 | **A3's paths corrected:** `Sources/BugeyeApp/Wiring/AppContext.swift` and `Sources/BugeyeApp/AppServices.swift`. | Wave 2 spec review, finding 37. [Low] |
| N33 | **Quick Access `Export GIF…` (B8) is the timeline epic's.** It registers `QuickAccessActionSpec(id: "timeline.exportGif", title: "Export GIF…", order: 850, placement: .menu, kinds: [.recording])` (the order Wave 1 Quick Access Q13 reserved) from `TimelineModule`, and its handler in `TimelineWiring`. It uses only contract pieces that already exist or land here (`QuickAccessActionSpec`, `ActionRouter.onQuickAccessAction`, `MotionEngine`, `MediaExporting`, `GifPlan`, `ExportError`, A7); its flow, panel, strings and delivery live in the timeline's folders (timeline L20). What it exports: the **whole source** (trim ignored) with the zooms and captions of the recording's document (the open window's, else the stored `Edits/<id>.edit.json`), or, when it has none, the **automatic zoom plan and no captions** (captions are made only in the window, B6); width, frame rate and burn-in are the sheet's remembered GIF choices. | The window already owns the GIF settings, the export flow, delivery and the edit store; a second owner would duplicate them. Nothing new is shared, so the contract freeze is untouched. [Medium: if you expected an unzoomed GIF when the recording was never opened, it is one line in `QuickGifExport` (timeline L20).] |

## 2. Scope

In scope:
1. `BugeyeCore/Motion/`: `MediaRange`, `SpeechTranscript`, `SpokenWord`, `CaptionCue`, `CaptionSpan`, `CaptionOrigin`, `ZoomSegment`, `VideoGeometry`, `RecordingEdit` with `normalized()`, the `MotionEngine` and `FrameComposing` protocols (with `ComposerRequest.captionScaleHeight`, N21), `CaptionPreparing` with its request, stage, result (`sentToClaude`, `message`, N20) and notice, `MediaExporting` with its job, output and errors.
2. Amendments A1–A8 (§3), including `CaptureFileWriter.move(…, attributesFrom:)` (A7, N22) and `TimelineFile.init(header:lines:)` (A8, N23).
3. `BugeyeTestSupport/Motion/`: the fakes (§4.6).
4. `BugeyeApp`: `CaptionsWiring` and `TimelineWiring` stubs, `AppServices` install order, `AppContext.llm`.
5. `scripts/ownership.sh` and its self-test for Wave 2.

Out of scope: every behaviour in the epic specs; the captions epic's own ports (§4.4 shows only where they start).

## 3. Amendments to Wave 0 and Wave 1 code

Each is a contract change made by this PR, with its tests.

| # | Where | Change |
|---|---|---|
| A1 | `Sources/BugeyeCore/Ports/Ports.swift`, `Sources/BugeyeTestSupport/FakeServices.swift` | Remove `TranscriptSegment`, `SpeechTranscriber` and `FakeSpeechTranscriber` (no user). Add `Ports/Captions/SpeechTranscribing.swift` and `BugeyeTestSupport/Captions/FakeSpeechTranscriber.swift` with §4.4's starting shape, owned by the captions epic after the merge (N5). |
| A2 | `Sources/BugeyeCore/AI/LLM.swift`, `Sources/Core/AICore/AnthropicWire.swift`, `FakeLLM` | `JSONValue` (below) and `LLMRequest.outputSchema: JSONValue?` (default nil, last init parameter). The wire's `OutputConfig` becomes `{effort?, format?}`, `format = {"type": "json_schema", "schema": <schema>}`; `output_config` is omitted when both are nil. Tests: the encoded body for effort only, schema only, both, neither (sorted keys, as today). `FakeLLM.requests` already records the request. |
| A3 | `Sources/BugeyeApp/Wiring/AppContext.swift`, `Sources/BugeyeApp/AppServices.swift` (N32), `Tests/BugeyeAppTests/Support/AppContextTesting.swift` | `AppContext.llm: any LLMClient` (N7). `AppServices.modules` appends `CaptionsWiring.modules + TimelineWiring.modules`; installs run Capture, Quick Access, Editor, Recording, Text, **Captions**, **Timeline**; `AppServices` keeps `captions: any CaptionPreparing`. `modulesAreGeneralThenEveryWiringsModules` computes from the seven lists (Wave 1 K20). |
| A4 | `Sources/BugeyeCore/Ports/TextMeasuring.swift` | Doc only: "Safe from any thread; under 1 ms for 64 characters on the user's Mac" (was "Called on the main actor"). The frame composer measures captions once, off the main actor (motion §5.6). `CoreTextMeasurer` is a stateless `CTLine` call and already thread-safe; a macOS test measures from 8 concurrent tasks and compares with the main-actor answer. |
| A5 | `scripts/ownership.sh`, `scripts/test-ownership.sh` | Per-wave tables (N16, §6). |
| A6 | `CLAUDE.md` | None here: the Wave 2 wave-closing PR updates it (Wave 1 K26). |
| A7 | `Sources/BugeyeCore/Files/CaptureFileWriter.swift` | `move(_ source: URL, into folder: URL, named name: String? = nil, identity: CaptureIdentity = .keep, attributesFrom other: URL? = nil) throws -> URL` (N22): with `other`, every attribute of `other` that `isPreserved` is written onto `source` first (an attribute `source` already has is replaced), then the identity as today; on failure `source` gets back the attributes it had. Tests: a fresh file moved with `attributesFrom` a file holding a `dev.msenechal.bugeye.*` attribute, `kMDItemWhereFroms`, a quarantine attribute and an identity, with `.new(id)`: the result has the first two, not the quarantine, and identity `id`; the same across volumes (`simulateCrossVolume`); a failing move leaves `source` as it was. |
| A8 | `Sources/BugeyeCore/Timeline/EventTimeline.swift` | `TimelineFile` gains `public init(header: TimelineHeader, lines: [TimelineLine])` (N23). Test: a file built in memory equals the same file written with `TimelineLineEncoder` and read back. |

```swift
// Sources/BugeyeCore/AI/LLM.swift (A2)
/// A JSON value, for structured-output schemas. Encodes object keys sorted, so a request body is stable.
public indirect enum JSONValue: Hashable, Codable, Sendable {
    case string(String), number(Double), integer(Int), bool(Bool), null
    case array([JSONValue])
    case object([String: JSONValue])
}
// LLMRequest gains, last: `public var outputSchema: JSONValue?` and the init parameter `outputSchema: JSONValue? = nil`.
```

## 4. The contract

Shapes are exact; doc comments state the rules this PR implements and tests. "Used by" names the Wave 2 epics.

### 4.1 Media values (`Motion/MediaValues.swift`; all four)

```swift
/// A span of source time, in seconds from the source's first frame.
public struct MediaRange: Hashable, Codable, Sendable {
    public var start: Double
    public var end: Double
    public init(start: Double, end: Double)
    public var duration: Double { get }              // max(0, end − start)
    public func contains(_ t: Double) -> Bool        // start ≤ t < end
    /// Clamped into `bounds`; end ≥ start.
    public func clamped(to bounds: MediaRange) -> MediaRange
}

/// One recognised word (N5). `text` may carry punctuation the recogniser attached ("Save,").
public struct SpokenWord: Hashable, Codable, Sendable {
    public var text: String
    public var range: MediaRange
    public var confidence: Double?
    public init(text: String, range: MediaRange, confidence: Double? = nil)
}

public struct SpeechTranscript: Hashable, Codable, Sendable {
    public static let version = 1
    public var version: Int
    /// "en-US" (B3).
    public var locale: String
    /// In time order, non-overlapping.
    public var words: [SpokenWord]
    public init(locale: String = "en-US", words: [SpokenWord])
    public var hasSpeech: Bool { get }              // !words.isEmpty
}

/// Source pixels and recorded points of one recording.
public struct VideoGeometry: Hashable, Codable, Sendable {
    /// The video track's natural size, pixels.
    public var pixelSize: Size2D
    /// The recorded area in points: the timeline header's area size, else pixelSize ÷ the capture's pixelsPerPoint.
    public var pointSize: Size2D
    public var frameRate: Double
    public init(pixelSize: Size2D, pointSize: Size2D, frameRate: Double)
    /// pixelSize.width ÷ pointSize.width (1 when pointSize is empty). Below 1.5 the source is a 1× display.
    public var pixelsPerPoint: Double { get }
    /// The scales a zoom may have: [1.5, 2, 2.5] when pixelsPerPoint ≥ 1.5, else [1.25, 1.5].
    public var zoomChoices: [Double] { get }
    /// 2 when pixelsPerPoint ≥ 1.5, else 1.5 (motion Z4).
    public var defaultZoom: Double { get }
}
```

### 4.2 Zoom, captions and the document (`Motion/RecordingEdit.swift`, `Motion/MotionEngine.swift`; all four)

```swift
public struct ZoomSegment: Hashable, Codable, Sendable, Identifiable {
    /// Shorter segments are dropped by `normalized()`.
    public static let minimumDuration = 1.0
    public var id: UUID
    /// Source time, including the ease in and out (motion §5.2).
    public var range: MediaRange
    /// One of `VideoGeometry.zoomChoices` after normalising (nearest choice).
    public var scale: Double
    /// The point the zoom centres on, in recorded points (top-left of the area, y down).
    public var focus: Point2D
    /// The camera follows the pointer while zoomed (motion §5.3).
    public var followsPointer: Bool
    /// Planned and never edited. Re-plan Zoom replaces only automatic segments (timeline §5.4).
    public var isAutomatic: Bool
    public init(id: UUID = UUID(), range: MediaRange, scale: Double, focus: Point2D, followsPointer: Bool = false,
                isAutomatic: Bool)
}

public struct CaptionCue: Hashable, Codable, Sendable, Identifiable {
    public static let maxCharacters = 84          // 2 lines × 42 (B4)
    public static let maxLineCharacters = 42
    public static let maxLines = 2
    /// Shorter cues are dropped by `normalized()`.
    public static let minimumDuration = 0.3
    public enum Kind: String, Hashable, Codable, Sendable { case speech, action, manual }
    public var id: UUID
    public var range: MediaRange
    /// One paragraph: no newline (lines are broken when drawn and in the .srt, motion §5.5). May be empty while edited.
    public var text: String
    public var kind: Kind
    public init(id: UUID = UUID(), range: MediaRange, text: String, kind: Kind)
}

/// Consecutive transcript words shown as one caption: words[firstWord…lastWord] (inclusive, global indices).
public struct CaptionSpan: Hashable, Codable, Sendable {
    public var firstWord: Int
    public var lastWord: Int
    public var text: String
    public init(firstWord: Int, lastWord: Int, text: String)
}

/// Who made the current caption track.
public enum CaptionOrigin: String, Hashable, Codable, Sendable {
    case none, raw, onDevice, claude, mixed, actions
}

/// The timeline window's document (N4). Every time is source time.
public struct RecordingEdit: Hashable, Codable, Sendable {
    public static let version = 1
    /// Shorter trims are refused (design/04 §1.7).
    public static let minimumTrim = 0.1
    public var version: Int
    public var capture: CaptureID
    /// The source's duration, seconds.
    public var duration: Double
    public var geometry: VideoGeometry
    public var trim: MediaRange
    public var zoom: [ZoomSegment]
    public var captions: [CaptionCue]
    public var captionOrigin: CaptionOrigin
    /// Set by any caption edit in the window; an arriving `CaptionResult` then doesn't replace the track (timeline L8).
    public var captionsEdited: Bool
    /// Trim the whole source, no zoom, no captions, origin `.none`.
    public init(capture: CaptureID, duration: Double, geometry: VideoGeometry)
    public var outputDuration: Double { get }      // trim.duration

    /// The one rule set (N4), in this order:
    /// 1. A non-finite or ≤ 0 duration becomes 0.1. The trim is clamped into [0, duration]; shorter than
    ///    `minimumTrim` becomes the whole source.
    /// 2. Zoom: drop non-finite values; clamp ranges into [0, duration]; scale → the nearest of `geometry.zoomChoices`;
    ///    focus clamped into [0, pointSize]; sort by start; a segment starting before the previous one ends starts at
    ///    that end; drop segments shorter than `ZoomSegment.minimumDuration`.
    /// 3. Captions: text trimmed, runs of whitespace (newlines included) become one space; over `maxCharacters`, cut at
    ///    the last space at or before 84 (else at 84); clamp ranges; sort by start (ties by id); a cue starting before
    ///    the previous one ends starts at that end; drop cues shorter than `CaptionCue.minimumDuration`. Empty text is
    ///    kept (the window deletes it on deselect; exports skip it).
    /// Idempotent: normalized().normalized() == normalized().
    public func normalized() -> RecordingEdit
}

/// The image id under which a caller registers the source frame for `FrameComposing` (N8).
public enum FrameImage { public static let id = "frame" }

/// One output frame as a display list (N8). Built by `MotionEngine.composer`; all work that isn't per-frame (camera
/// path, caption layout and measuring) is done when it is built, so `displayList(at:)` is cheap and pure.
public protocol FrameComposing: Sendable {
    /// Output pixels: the source size for MP4, the GIF size for GIF.
    var outputSize: Size2D { get }
    /// The frame at source time `t`: the image `FrameImage.id` (registered at the source's pixel size) under the
    /// camera, clipped to `outputSize`, then the burned-in caption if asked for. `size` == `outputSize`.
    func displayList(at t: Double) -> DisplayList
}

public struct ComposerRequest: Sendable {
    public var edit: RecordingEdit
    public var timeline: TimelineFile?
    public var outputSize: Size2D
    public var burnCaptions: Bool
    public var measurer: any TextMeasuring
    /// The height, in pixels, of the export the burned-in captions are sized for (N21); nil = `outputSize.height`.
    /// The preview passes the MP4 export's height (the source's pixel height); exports pass nil.
    public var captionScaleHeight: Double?
    public init(edit: RecordingEdit, timeline: TimelineFile?, outputSize: Size2D, burnCaptions: Bool,
                measurer: any TextMeasuring, captionScaleHeight: Double? = nil)
}

/// The motion engine (N9): pure, deterministic, implemented by MotionCore's `Motion`. Every rule is in the motion spec.
public protocol MotionEngine: Sendable {
    /// The automatic plan for the whole source (motion §5.1). Empty without clicks.
    func zoomPlan(timeline: TimelineFile, geometry: VideoGeometry, duration: Double) -> [ZoomSegment]
    /// The segment Add Zoom inserts at `t` (motion §5.4); nil when fewer than `ZoomSegment.minimumDuration` seconds are
    /// free there.
    func zoomSegment(at t: Double, in edit: RecordingEdit, timeline: TimelineFile?) -> ZoomSegment?
    /// The raw split of a transcript into captions (motion §5.5).
    func draftSpans(_ transcript: SpeechTranscript) -> [CaptionSpan]
    /// Cues timed from their words (motion §5.5), kind `.speech`. Spans must be valid for the transcript.
    func timedCues(_ spans: [CaptionSpan], transcript: SpeechTranscript, duration: Double) -> [CaptionCue]
    /// Action captions from clicks and shortcuts (motion §5.7), kind `.action`.
    func actionCaptions(timeline: TimelineFile, duration: Double) -> [CaptionCue]
    /// A cue's text in at most two lines of at most 42 characters (motion §5.5).
    func captionLines(_ text: String) -> [String]
    /// The .srt for the trimmed output (motion §5.8): times relative to the trim start, empty cues skipped.
    func subtitles(_ edit: RecordingEdit) -> String
    func composer(_ request: ComposerRequest) -> any FrameComposing
}
```

### 4.3 Captions seam (`Motion/CaptionPreparing.swift`; captions implements, timeline calls)

```swift
public struct CaptionRequest: Sendable {
    public var movie: URL
    public var capture: CaptureID
    public var duration: Double
    public var timeline: TimelineFile?
    /// A cached transcript: when set, nothing is transcribed again (Redo Captions).
    public var transcript: SpeechTranscript?
    public init(movie: URL, capture: CaptureID, duration: Double, timeline: TimelineFile?,
                transcript: SpeechTranscript? = nil)
}

public enum CaptionStage: Hashable, Sendable {
    case downloadingModel(fraction: Double?)
    case readingScreen
    case transcribing(fraction: Double)
    case cleaning(fraction: Double)
}

public enum ClaudeFallbackReason: String, Hashable, Sendable {
    case noKey, keyRejected, unreachable, refused, declined, unusable
    /// "no API key is saved", "the API key was rejected", "Anthropic couldn't be reached", "Anthropic refused the
    /// request", "Claude declined", "Claude's answer couldn't be used"
    public var phrase: String { get }
}

public enum OnDeviceFallbackReason: String, Hashable, Sendable {
    case appleIntelligenceOff, notSupported, notReady, failed, busy
    /// "Apple Intelligence is off", "this Mac can't run Apple Intelligence", "Apple Intelligence is still getting
    /// ready", "the on-device model couldn't clean them up", "Apple Intelligence was busy" (N25)
    public var phrase: String { get }
}

/// The one line the window shows under the captions lane (N10). `message` strings are settled here, character for
/// character; `<a>`, `<b>` are the phrases above.
public enum CaptionNotice: Hashable, Sendable {
    /// "Captions cleaned up by Claude. Sent: transcript text and matching on-screen words."
    case cleanedByClaude
    /// "Captions cleaned up on this Mac."
    case cleanedOnDevice
    /// "Claude couldn't clean up the captions (<a>), so this Mac did."
    case claudeFellBack(ClaudeFallbackReason)
    /// "Captions are the raw transcript (<b>)." — or with a Claude reason first: "(<a>; <b>)."
    case raw(claude: ClaudeFallbackReason?, onDevice: OnDeviceFallbackReason)
    /// "Some captions are the raw transcript (<b>)." — or with a Claude reason first: "(<a>; <b>)." (N20)
    case partlyRaw(claude: ClaudeFallbackReason?, onDevice: OnDeviceFallbackReason)
    /// "No speech found. Captions describe your clicks and shortcuts."
    case actions
    /// "No speech found."
    case noSpeech
    /// "Speech transcription isn't available on this Mac."
    case transcriptionUnavailable
    /// "The English speech model couldn't be downloaded. Check your connection, then use ⋯ → Redo Captions."
    case modelDownloadFailed
    /// "Couldn't transcribe this recording."
    case transcriptionFailed
    public var message: String { get }
}

public struct CaptionResult: Hashable, Sendable {
    /// The transcript used (for the cache); nil when transcription didn't run or failed.
    public var transcript: SpeechTranscript?
    public var cues: [CaptionCue]
    public var origin: CaptionOrigin
    public var notice: CaptionNotice
    /// At least one request body was handed to `LLMClient.send` during this preparation (N20). A `noKey` fallback
    /// sends nothing; a request that then failed still counts.
    public var sentToClaude: Bool
    public init(transcript: SpeechTranscript?, cues: [CaptionCue], origin: CaptionOrigin, notice: CaptionNotice,
                sentToClaude: Bool = false)
    /// What the window shows (N20): `notice.message`, plus " Sent to Claude: transcript text and matching on-screen
    /// words." when `sentToClaude` and the notice isn't `.cleanedByClaude`.
    /// E.g. "Claude couldn't clean up the captions (Claude's answer couldn't be used), so this Mac did. Sent to Claude:
    /// transcript text and matching on-screen words."
    public var message: String { get }
}

/// Turns a recording into a caption track (N10). Never throws. On task cancellation it returns at once
/// `CaptionResult(transcript: nil, cues: [], origin: .none, notice: .transcriptionFailed, sentToClaude: false)`, which
/// the caller discards (N26). Slow: never blocks the main actor.
public protocol CaptionPreparing: Sendable {
    func prepare(_ request: CaptionRequest, progress: @escaping @Sendable (CaptionStage) -> Void) async -> CaptionResult
}
```

Tests: every `message`, every `phrase` (`busy` included), character for character; the `raw` and `partlyRaw` forms with and without a Claude reason; `CaptionResult.message` with `sentToClaude` false, true on `.cleanedByClaude` (no suffix), and true on `.claudeFellBack`, `.raw(claude:…)`, `.partlyRaw(claude:…)` (suffix once).

### 4.4 Ports the captions epic owns (moved in by A1; N3)

The contracts PR creates these files with this starting shape and its fake; after the merge they are the captions epic's to reshape with a ruling in its own ledger.

```swift
// Sources/BugeyeCore/Ports/Captions/SpeechTranscribing.swift
public enum SpeechAvailability: Hashable, Sendable { case ready, needsDownload, unsupported }
public enum SpeechFailure: Error, Hashable, Sendable { case unsupported, downloadFailed, failed(String), cancelled }
/// On-device speech to text, English (B3). Slow: never on the main actor.
public protocol SpeechTranscribing: Sendable {
    func availability() async -> SpeechAvailability
    func transcribe(movie: URL, vocabulary: [String],
                    progress: @escaping @Sendable (CaptionStage) -> Void) async throws(SpeechFailure) -> SpeechTranscript
}
// Sources/BugeyeTestSupport/Captions/FakeSpeechTranscriber.swift: scripted availability and result; records calls.
```

### 4.5 Export seam (`Motion/MediaExporting.swift`; export implements, timeline calls)

```swift
public enum CaptionExport: String, Hashable, Codable, Sendable, CaseIterable { case off, burnedIn, sidecar }
public enum GifWidth: Int, Hashable, Codable, Sendable, CaseIterable {
    case w480 = 480, w720 = 720, original = 0
}
public enum ExportFormat: Hashable, Sendable {
    case mp4(captions: CaptionExport)
    /// fps ∈ {10, 15, 24}.
    case gif(width: GifWidth, fps: Int, burnCaptions: Bool)
}

public struct ExportJob: Sendable {
    public var source: URL
    public var edit: RecordingEdit
    public var format: ExportFormat
    /// An empty folder the exporter writes into; the caller removes it afterwards.
    public var workFolder: URL
    /// File stem for the outputs ("Recording 2026-12-05 at 10.03.12 (edited)").
    public var stem: String
    /// Builds the composer for an output size (the exporter decides the size; the caller fixes the rest).
    public var composer: @Sendable (Size2D) -> any FrameComposing
    /// The .srt text, for `.mp4(captions: .sidecar)` only.
    public var subtitles: String?
    public init(source: URL, edit: RecordingEdit, format: ExportFormat, workFolder: URL, stem: String,
                composer: @escaping @Sendable (Size2D) -> any FrameComposing, subtitles: String? = nil)
}

public struct ExportOutput: Hashable, Sendable {
    /// <workFolder>/<stem>.mp4 or .gif.
    public var file: URL
    /// <workFolder>/<stem>.srt, for a sidecar export.
    public var sidecar: URL?
    public var duration: Double
    public var pixelSize: Size2D
    /// The first output frame, at most `CaptureEvent.previewMaxWidth` wide; nil if it couldn't be made.
    public var preview: PixelBuffer?
    public init(file: URL, sidecar: URL?, duration: Double, pixelSize: Size2D, preview: PixelBuffer?)
}

/// GIF sizing and timing, pure (design/04 §2.14). Implemented and tested here: the export epic encodes with it and the
/// timeline's sheet shows the size it will give.
public enum GifPlan {
    public static let pixelBudget = 150_000_000
    /// Scaled to the preset width (480 or 720), never up; `original` keeps `source`. Height rounded, at least 1.
    public static func outputSize(source: Size2D, width: GifWidth) -> Size2D
    /// frames = ceil(duration × fps); over `pixelBudget` total pixels, both sides scale by √(budget ÷ total),
    /// rounded down, at least 16 px wide.
    public static func budgetedSize(_ size: Size2D, duration: Double, fps: Int) -> Size2D
    /// 0, 1/fps, … strictly before `duration`.
    public static func frameTimes(duration: Double, fps: Int) -> [Double]
    /// Centisecond delays spread on the frame rate: delay i = round(100(i+1)/fps) − round(100i/fps), rounding half
    /// away from zero (15 fps: 7, 6, 7, 7, 6, 7, …; 24 fps: 4, 4, 5, 4, 4, 4, …).
    public static func delays(count: Int, fps: Int) -> [Int]
}

/// errorDescription settled here (N19).
public enum ExportError: Error, Hashable, Sendable, LocalizedError {
    case cancelled                 // nil description: never shown
    case sourceUnreadable          // "The recording couldn't be read."
    case notEnoughSpace            // "There isn't enough disk space to export it."
    case encoderFailed             // "The video couldn't be encoded."
    case timedOut                  // "Exporting took too long and was stopped."
}

/// Renders one export (N11). Slow: never on the main actor. Cancelling the task stops it, removes partial files
/// and throws `.cancelled`. `progress` goes from 0 to 1, at most 10 times a second.
public protocol MediaExporting: Sendable {
    func export(_ job: ExportJob, progress: @escaping @Sendable (Double) -> Void) async throws(ExportError) -> ExportOutput
}
```

### 4.6 Fakes (`Sources/BugeyeTestSupport/Motion/`), each with a self-test

- `FakeMotionEngine`: `zoomPlan` returns its settable `plan`; `zoomSegment(at:)` a 3 s automatic-false segment at `t` with `geometry.defaultZoom` and the area centre, nil within 1 s of the end; `draftSpans` one span per 5 words, text = the words joined by spaces; `timedCues` start = first word's start, end = last word's end; `actionCaptions` returns its settable `actions`; `captionLines` splits at 42 characters on a space; `subtitles` one line per non-empty cue, its 1-based index (`1\n2\n`; empty string without such cues; a marker the timeline's tests compare, N28); `composer` returns `FakeFrameComposer`. Records each call.
- `FakeFrameComposer`: draws `image(FrameImage.id, rect: 0, 0, outputSize)` only; records the times asked.
- `FakeCaptionPreparer`: returns scripted results (with `sentToClaude`) after scripted stages; can be held on a gate (`FakeGate`, Wave 1) to test late results; records requests.
- `FakeMediaExporter`: writes a small file named `<stem>.mp4|gif` (and `.srt` with `subtitles`) into the work folder, reports progress 0, 0.5, 1, can be held on a gate or scripted to throw; records jobs.

### 4.7 Shell (`BugeyeApp`)

```swift
// Sources/BugeyeApp/Wiring/CaptionsWiring.swift (captions epic after the merge; empty until its last PR, Wave 1 K7)
@MainActor
enum CaptionsWiring {
    static let modules: [any FeatureModule] = []
    /// Returns the caption pipeline the timeline uses.
    static func install(_ context: AppContext) -> any CaptionPreparing { UnavailableCaptions() }
}
// Sources/BugeyeApp/Wiring/TimelineWiring.swift (timeline epic after the merge)
@MainActor
enum TimelineWiring {
    static let modules: [any FeatureModule] = []
    /// After its wiring PR: the window, Quick Access `Edit` and `Export GIF…` (N33), the opener.
    static func install(_ context: AppContext, captions: any CaptionPreparing) {}
}
// Sources/BugeyeCore/Motion/CaptionPreparing.swift also holds, contract:
// public struct UnavailableCaptions: CaptionPreparing — returns no cues, origin .none, notice .transcriptionUnavailable.
```

No new debug-channel built-in; each epic registers its own commands through `AppContext.debugCommands` (Wave 1 K23), named in its spec.

## 5. Who implements what

| Item | Used by | Behaviour implemented by |
|---|---|---|
| `MediaRange`, `SpokenWord`, `SpeechTranscript`, `VideoGeometry` (incl. `zoomChoices`, `defaultZoom`) | all | contracts |
| `ZoomSegment`, `CaptionCue`, `CaptionSpan`, `CaptionOrigin`, `RecordingEdit.normalized()` | all | contracts |
| `MotionEngine`, `FrameComposing`, `ComposerRequest` (incl. `captionScaleHeight`), `FrameImage` | timeline, captions, export (composer only) | motion (`Motion`) |
| `CaptionPreparing`, request, stage, result (`sentToClaude`, `message`), `CaptionNotice.message`, phrases, `UnavailableCaptions` | timeline, captions | contracts (types, strings); captions (`CaptionPipeline`) |
| `SpeechTranscribing` (moved, A1) | captions | captions |
| `MediaExporting`, job, output, `ExportError` descriptions, `GifPlan` | timeline, export | contracts (types, strings, `GifPlan`); export (`MediaExporter`) |
| `JSONValue`, `LLMRequest.outputSchema`, wire encoding (A2) | captions | contracts |
| `AppContext.llm`, install order, wiring stubs (A3) | captions, timeline | contracts |
| `TextMeasuring` thread rule (A4) | motion, export | contracts (doc + test) |
| `CaptureFileWriter.move(…, attributesFrom:)` (A7) | timeline | contracts |
| `TimelineFile.init(header:lines:)` (A8) | motion, captions, timeline (tests) | contracts |
| Fakes (§4.6) | all | contracts |
| Ownership (A5) | all | contracts |

## 6. Ownership after the merge

`design/` is read-only. Every path not owned below by a Wave 2 epic is **contract**, including all Wave 1 epic folders not listed (they were their epics' until Wave 1 closed): `Sources/Core/RecordingCore/` outside `Timeline/` and `Export/`, `Sources/Mac/MacAdapters/DisplayList/`, `Sources/BugeyeApp/Recording/`, `Sources/Core/AICore/` outside `Captions/`, `Sources/BugeyeCore/Motion/`, `Sources/BugeyeTestSupport/Motion/`, `CLAUDE.md`, `docs/backlog.md`.

| Epic (branch prefix) | Writes only |
|---|---|
| Motion (`feat/wave2-motion-`) | `Sources/Core/MotionCore/` · `Tests/MotionCoreTests/` · `docs/*wave-2-motion*` |
| Captions (`feat/wave2-captions-`) | `Sources/Core/AICore/Captions/` · `Tests/AICoreTests/Captions/` · `Tests/AICoreTests/Fixtures/Captions/` · `Sources/BugeyeCore/Ports/Captions/` · `Tests/BugeyeCoreTests/Captions/` · `Sources/BugeyeTestSupport/Captions/` · `Tests/BugeyeTestSupportTests/Captions/` · `Sources/Mac/MacAdapters/Speech/` · `Tests/MacAdaptersTests/Speech/` · `Sources/BugeyeApp/Captions/` · `Sources/BugeyeApp/Wiring/CaptionsWiring.swift` · `Tests/BugeyeAppTests/Captions/` · `docs/*wave-2-captions*` |
| Export (`feat/wave2-export-`) | `Sources/Core/RecordingCore/Export/` · `Tests/RecordingCoreTests/Export/` · `Tests/RecordingCoreTests/Fixtures/Export/` · `Sources/BugeyeApp/Export/` · `Tests/BugeyeAppTests/Export/` · `docs/*wave-2-export*` |
| Timeline (`feat/wave2-timeline-`) | `Sources/Core/RecordingCore/Timeline/` · `Tests/RecordingCoreTests/Timeline/` · `Tests/RecordingCoreTests/Fixtures/Timeline/` · `Sources/BugeyeApp/Timeline/` · `Sources/BugeyeApp/Wiring/TimelineWiring.swift` · `Tests/BugeyeAppTests/Timeline/` · `docs/*wave-2-timeline*` |

Settings keys: `captions.*` captions; `timeline.*` and `recording.gifWidth`, `recording.gifFps` timeline (N14); `ai.model` stays the shell's (read, never written, by captions). Quick Access action ids: `timeline.edit` (primary) and `timeline.exportGif` (⋯, order 850, N33) are the timeline's. A `CaptureEvent.origin` is the publisher's `FeatureModule.id`: `timeline` for exports and for the window's `editingStarted` / `editingEnded` (timeline L15).

**The ownership check (A5, N16).** `scripts/ownership.sh` keeps its interface and messages and becomes per wave:
- `waves=(1 2)`; `epics_1=(capture quick-access editor recording ocr)`, `epics_2=(motion captions export timeline)`; `owned_paths <wave> <epic>`; a branch `feat/wave<w>-<epic>-<slice>` is checked against its wave's row. `docs/*wave-<w>-<epic>*` matches by file name as in Wave 1 (K25).
- A path owned by a Wave 2 epic fails on any branch but that epic's, Wave 1 branches included: `ownership <epic>: <path> belongs to <owner>`.
- `^feat/wave-?2-` that isn't `feat/wave2-contracts…` or one of the four prefixes fails: `ownership: <branch> looks like a Wave 2 branch but has no known prefix`. Wave 1's rule stays.
- `scripts/test-ownership.sh` adds: each Wave 2 epic's owned path passes on its branch; `Sources/Core/RecordingCore/Timeline/X.swift` fails on `feat/wave2-export-x` (owner `timeline`) and on `feat/wave1-recording-x` (owner `timeline`); `Sources/Core/RecordingCore/MediaTime.swift` passes on `feat/wave1-recording-x` and fails on `feat/wave2-timeline-x` as contract; `Sources/Core/AICore/AnthropicWire.swift` fails on `feat/wave2-captions-x` as contract; `docs/ledgers/wave-2-motion.md` passes on a motion branch; `feat/wave-2-motion-x` and `feat/wave2-moton-x` fail as unknown Wave 2 branches.

## 7. Testing

- **Linux (`make test-core`):** `MediaRange` (duration, contains at both ends, clamped); `VideoGeometry` (pixelsPerPoint, choices and default at 1×, 1.49, 1.5 and 2×); `RecordingEdit.normalized()`, each rule with a named test, plus idempotence on 200 random documents (seeded); Codable round trips of every type, and decoding a document with an unknown key; `CaptionNotice.message`, `CaptionResult.message` (N20) and both `phrase` tables character for character; `ComposerRequest.captionScaleHeight` defaults to nil; A8's in-memory `TimelineFile`; `ExportError` descriptions; `GifPlan` (sizes for every preset at 2560 × 1440, 1280 × 800 and 400 × 300, never upscaled, the budget at 60 s Original, frame times at the edges, delays at 10, 15 and 24 fps summing to 100 per second); `JSONValue` encoding (keys sorted) and the A2 wire bodies; `UnavailableCaptions`; every fake's self-test.
- **`make guards`:** the ownership self-test (§6).
- **macOS CI:** A3 (`AppServices` builds with fakes, the seven wiring lists, `AppContext.testing(llm:)`); A4's concurrent-measure test; A7's attribute tests (they need real xattrs).
- No user Mac step (Wave 1 K19).

## 8. Done when

1. The Wave 1 wave-closing PR has merged; `feat/wave2-contracts` is cut from `main` with its ledger; a draft PR is open; `make test-core lint guards` is the check while it is a draft.
2. Ready for review; `linux` and `macos` green on its head; `claude-review` has posted.
3. Critical and Important findings fixed, each with a test that failed first.
4. The PR description maps every item of each epic's "Uses from the contracts" list to its merged file and name.
5. You merge it; then the four epic sessions start.

## 9. Wave 2 sequencing

**Branches and docs.** Every Wave 2 branch, fix and stacked PRs included, is `feat/wave2-<epic>-<slice>`; amendments `feat/wave2-contracts-<slug>`. Ledger `docs/ledgers/wave-2-<epic>.md` (backlog items under `Backlog:`), plan `docs/plans/<date>-wave-2-<epic>.md`, checklist `docs/checklists/wave-2-<epic>.md`.

**Merging (N15), for every Wave 2 PR.** One PR merges at a time. Before asking you to merge, the session checks `main`'s head with `gh api repos/{owner}/{repo}/commits/main/check-runs`: `linux` and `macos` completed and green. It says so in a PR comment: `Ready to merge: main <short sha> is green on linux and macos; this PR is green on <short sha>.` If `main` is red, nothing merges until the PR that broke it has a fix merged; the session whose merge turned it red writes that fix first.

**Before the wiring PRs.** Each epic's PRs merge whenever green, under the rule above; nothing is reachable in the app until the timeline's wiring PR (Wave 1 K7). Motion and export have no wiring PR: their **last PR** is the one their spec's "Done when" names.

**Wiring PRs, strictly in this order:**

| Order | PR | Merges after | Because |
|---|---|---|---|
| 1 | Captions wiring (`CaptionsWiring`: the Captions pane, the pipeline) | the contracts PR and motion's last PR | The pipeline calls `Motion()` to split and time captions; the timeline's wiring needs the real pipeline |
| 2 | Timeline wiring (`TimelineWiring`: Quick Access `Edit` and `Export GIF…`, the window, the opener, the export adapters) | the captions wiring, **and** motion's last PR, **and** export's last PR, each on `main` with `main` green | It installs `Motion()`, `MediaExporter()` and the preview composition; its batch exercises all four epics |
| 3 | Wave-closing PR `feat/wave2-contracts-claude-md` | both wiring PRs | Applies the wiring PRs' `CLAUDE.md changes` blocks; moves `Backlog:` items to `docs/backlog.md` |

Each wiring PR is rebased onto `main` after its predecessor's merge and after `main`'s run on that merge commit is green on both jobs; its own CI re-runs on the rebased head before you merge it.

**Mac checks.** `needs-mac-check` goes on the two wiring PRs and on later PRs that change their wired feature (Wave 1 K22). The captions batch runs the speech and on-device model tests (`SpeechProbe`, `OnDeviceModelProbe`) with `BUGEYE_REQUIRE_SPEECH=1 BUGEYE_REQUIRE_APPLE_INTELLIGENCE=1` (N24), then its batch list; the timeline batch runs the export epic's `EncoderProbe`-gated tests with `BUGEYE_REQUIRE_ENCODER=1`, then the end-to-end list in the timeline spec, which covers motion's and export's visible behaviour. Each wiring PR merges after you say "all good" on its manual pass.

**Wave close.** Each wiring PR's description ends with a `CLAUDE.md changes` block. No epic edits `CLAUDE.md` or `docs/backlog.md`.
