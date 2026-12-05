import Foundation

// The speech port (Wave 2 contracts A1, §4.4, N5), captions-owned since the contracts merge. Reshaped by the captions
// epic (ledger ruling R2): the shared model download (S20) is part of the port, so the Captions pane and a
// transcription share one download and the pane sees its progress.

public enum SpeechAvailability: Hashable, Sendable { case ready, needsDownload, unsupported }

public enum SpeechFailure: Error, Hashable, Sendable { case unsupported, downloadFailed, failed(String), cancelled }

/// The shared English model download (S20), as the pane shows it.
public enum SpeechDownloadState: Hashable, Sendable {
    /// No download is running, and the last one (if any) didn't fail.
    case idle
    case downloading(fraction: Double?)
    /// The last download failed; a new one may start.
    case failed
}

/// On-device speech to text, English (B3). Slow: never on the main actor.
public protocol SpeechTranscribing: Sendable {
    func availability() async -> SpeechAvailability
    /// Downloads and transcribes (the download, when needed, is the shared one, S20).
    func transcribe(
        movie: URL, vocabulary: [String], progress: @escaping @Sendable (CaptionStage) -> Void
    ) async throws(SpeechFailure) -> SpeechTranscript
    /// Starts the shared download, or joins the one running, and returns when it ends (the pane's Download Now).
    func downloadModel() async throws(SpeechFailure)
    func downloadState() async -> SpeechDownloadState
}
