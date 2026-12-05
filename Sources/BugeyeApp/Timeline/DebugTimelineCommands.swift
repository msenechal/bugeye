#if DEBUG
    import BugeyeCore
    import Foundation
    import RecordingCore

    /// The timeline's debug commands (§5.8, L27). Handlers are synchronous: long work answers `started` and reports
    /// through `timeline.state` and `timeline.lastExport`. File names may contain spaces.
    @MainActor
    enum DebugTimelineCommands {
        static let noSuchRecording = "error: no such recording"

        static func register(_ commands: DebugCommands, sessions: TimelineSessions) {
            commands.register("timeline.open") { argument in
                guard let item = recording(argument, in: sessions) else { return noSuchRecording }
                sessions.open(item)
                return "started"
            }
            commands.register("timeline.state") { _ in TimelineDebugState.text(sessions) }
            commands.register("timeline.set") { argument in
                guard let parsed = TimelineDebugParsing.set(argument) else {
                    return "error: expected <file name> <RecordingEdit JSON>"
                }
                guard let session = sessions.session(named: parsed.fileName) else { return "error: no open window" }
                guard let edit = try? JSONDecoder().decode(RecordingEdit.self, from: Data(parsed.json.utf8)) else {
                    return "error: invalid RecordingEdit JSON"
                }
                session.replaceDocument(edit)
                return "ok"
            }
            commands.register("timeline.export") { argument in
                guard let parsed = TimelineDebugParsing.export(argument) else {
                    return "error: expected <file name> <mode>"
                }
                guard let session = sessions.session(named: parsed.fileName) else { return "error: no open window" }
                guard !session.isExporting else { return "error: an export is running" }
                session.export(parsed.choices)
                return "started"
            }
            commands.register("timeline.exportGif") { argument in
                guard let item = recording(argument, in: sessions) else { return noSuchRecording }
                sessions.quickGif.perform(item)
                return "started"
            }
            commands.register("timeline.lastExport") { _ in sessions.lastExport ?? "none" }
        }

        /// `last` or a file name.
        private static func recording(_ argument: String, in sessions: TimelineSessions) -> CaptureItem? {
            let name = argument.trimmingCharacters(in: .whitespaces)
            return name == "last" ? sessions.lastRecording : sessions.recording(named: name)
        }
    }
#endif
