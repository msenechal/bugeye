import BugeyeCore
import Foundation
import Observation

/// The English speech model's line in the pane (captions §4).
public enum SpeechModelStatus: Hashable, Sendable {
    case installed, needsDownload, downloading(percent: Int), failed, unsupported

    public var message: String {
        switch self {
        case .installed: CaptionStrings.speechInstalled
        case .needsDownload: CaptionStrings.speechNeedsDownload
        case .downloading(let percent): CaptionStrings.speechDownloading(percent: percent)
        case .failed: CaptionStrings.speechDownloadFailed
        case .unsupported: CaptionStrings.speechUnsupported
        }
    }

    /// `Download Now` is offered when the model is missing or the last download failed.
    public var offersDownload: Bool { self == .needsDownload || self == .failed }

    public init(availability: SpeechAvailability, download: SpeechDownloadState) {
        if case .downloading(let fraction) = download {
            let percent = Int(((fraction ?? 0) * 100).rounded(.down))
            self = .downloading(percent: min(100, max(0, percent)))
            return
        }
        switch availability {
        case .ready: self = .installed
        case .unsupported: self = .unsupported
        case .needsDownload: self = download == .failed ? .failed : .needsDownload
        }
    }
}

/// The Captions pane's logic (captions §4, S9, S19, S20). Portable and tested on Linux; the SwiftUI pane renders it.
/// Statuses are read off the main actor, when the pane appears and every 2 s while it is visible (every 0.5 s while
/// a download runs, plan P12); a read that finishes after a newer one started is dropped.
@MainActor @Observable
public final class CaptionsPaneModel {
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    public static let refreshInterval: Duration = .seconds(2)
    public static let downloadRefreshInterval: Duration = .milliseconds(500)

    /// The option shown selected: `claude` only with consent (S9).
    public private(set) var engine: CaptionCleanupEngine
    public private(set) var describeActions: Bool
    /// nil until first read.
    public private(set) var appleIntelligence: AppleIntelligenceStatus?
    public private(set) var speech: SpeechModelStatus?
    /// The consent alert is showing (Choosing Claude without `claudeAgreed`).
    public private(set) var isAskingConsent = false

    @ObservationIgnored private let store: any SettingsStore
    @ObservationIgnored private let transcriber: any SpeechTranscribing
    @ObservationIgnored private let onDevice: any CaptionCleaning
    @ObservationIgnored private let sleep: Sleep
    @ObservationIgnored private var generation = 0

    public init(
        store: any SettingsStore, speech: any SpeechTranscribing, onDevice: any CaptionCleaning,
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) }
    ) {
        self.store = store
        transcriber = speech
        self.onDevice = onDevice
        self.sleep = sleep
        let settings = CaptionSettings.load(from: store)
        engine = settings.engine
        describeActions = settings.describeActions
    }

    /// The Apple Intelligence line for the selected option (nil until read).
    public var appleIntelligenceLine: String? { appleIntelligence?.message(for: engine) }

    /// The picker. Claude without consent asks first and leaves `This Mac` selected meanwhile.
    public func choose(_ choice: CaptionCleanupEngine) {
        switch choice {
        case .onDevice:
            store.setValue(.string(CaptionCleanupEngine.onDevice.rawValue), forKey: CaptionSettings.Key.cleanup)
            engine = .onDevice
            isAskingConsent = false
        case .claude:
            if CaptionSettings.load(from: store).claudeAgreed {
                store.setValue(.string(CaptionCleanupEngine.claude.rawValue), forKey: CaptionSettings.Key.cleanup)
                engine = .claude
            } else {
                isAskingConsent = true
            }
        }
    }

    /// `Use Claude`: sets both keys.
    public func confirmClaude() {
        store.setValue(.bool(true), forKey: CaptionSettings.Key.claudeAgreed)
        store.setValue(.string(CaptionCleanupEngine.claude.rawValue), forKey: CaptionSettings.Key.cleanup)
        engine = .claude
        isAskingConsent = false
    }

    /// `Cancel`: `This Mac` stays selected.
    public func cancelClaude() {
        isAskingConsent = false
        engine = CaptionSettings.load(from: store).engine
    }

    public func setDescribeActions(_ value: Bool) {
        store.setValue(.bool(value), forKey: CaptionSettings.Key.describeActions)
        describeActions = value
    }

    /// Reads both statuses off the main actor.
    public func refresh() async {
        generation += 1
        let started = generation
        let transcriber = transcriber
        let onDevice = onDevice
        let read = await Task.detached { () -> (AppleIntelligenceStatus, SpeechModelStatus) in
            let intelligence = AppleIntelligenceStatus(await onDevice.availability())
            let speech = SpeechModelStatus(
                availability: await transcriber.availability(), download: await transcriber.downloadState())
            return (intelligence, speech)
        }.value
        guard generation == started else { return }
        appleIntelligence = read.0
        speech = read.1
    }

    /// `Download Now`: starts the shared download or joins the running one (S20), then reads the statuses.
    public func downloadNow() async {
        let transcriber = transcriber
        // Detached on purpose: the download is shared (S20) and keeps going if the pane closes.
        let download = Task.detached { () -> Void in try? await transcriber.downloadModel() }
        // Show "Downloading…" first (final review of #41, M4): wait, briefly, until the download says it runs.
        for _ in 0..<100 {
            if case .downloading = await transcriber.downloadState() { break }
            do { try await sleep(.milliseconds(10)) } catch { break }
        }
        await refresh()
        await download.value
        await refresh()
    }

    /// While the pane is visible (`.task`): refreshes until cancelled.
    public func run() async {
        while !Task.isCancelled {
            await refresh()
            let interval: Duration
            if case .downloading? = speech {
                interval = Self.downloadRefreshInterval
            } else {
                interval = Self.refreshInterval
            }
            do { try await sleep(interval) } catch { return }
        }
    }
}
