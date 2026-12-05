import BugeyeCore
import RecordingCore
import Testing

/// Every user-visible string of spec §5, character for character.
@Suite struct TimelineStringsTests {
    typealias S = TimelineStrings

    @Test func openingAlert() {
        #expect(S.openFailedTitle == "Couldn't open this recording")
        #expect(S.openFailedMessage == "It may have been moved, deleted or damaged.")
        #expect(S.ok == "OK")
    }

    @Test func transportBar() {
        #expect(S.playTooltip == "Play (Space)")
        #expect(S.pauseTooltip == "Pause (Space)")
        #expect(S.addZoom == "Add Zoom")
        #expect(S.addZoomTooltip == "Add a zoom at the playhead (Z)")
        #expect(S.addCaption == "Add Caption")
        #expect(S.addCaptionTooltip == "Add a caption at the playhead (C)")
        #expect(S.more == "⋯")
        #expect(S.moreTooltip == "More")
        #expect(S.export == "Export…")
        #expect(S.exportTooltip == "Export a video or GIF (⌘E)")
        #expect(S.transportTime(playhead: 12.4, duration: 90) == "0:12.4 / 1:30.0")
    }

    @Test func lanes() {
        #expect(S.videoLane == "Video")
        #expect(S.zoomLane == "Zoom")
        #expect(S.captionsLane == "Captions")
        #expect(S.emptyCaption == "(empty)")
    }

    @Test(arguments: [
        (1.25, false, "1.25×"), (1.5, false, "1.5×"), (2, false, "2×"), (2.5, false, "2.5×"), (2, true, "2× · follow"),
    ])
    func zoomLabels(scale: Double, follows: Bool, expected: String) {
        #expect(S.zoomLabel(scale: scale, followsPointer: follows) == expected)
    }

    @Test func statusLine() {
        #expect(S.saveFailed == "Changes couldn't be saved. Check free disk space.")
        #expect(S.noTimeline == "No pointer activity was recorded, so nothing is zoomed automatically.")
        #expect(S.noClicks == "No clicks to zoom on. Use Add Zoom to add one.")
        #expect(
            S.captionsDiscarded
                == "Captions were ready, but you had already edited yours. Use ⋯ → Redo Captions to replace them.")
    }

    @Test func stages() {
        #expect(S.stage(.readingScreen) == "Reading the screen…")
        #expect(S.stage(.downloadingModel(fraction: 0.425)) == "Downloading the English speech model… 42 %")
        #expect(S.stage(.downloadingModel(fraction: nil)) == "Downloading the English speech model…")
        #expect(S.stage(.transcribing(fraction: 0.999)) == "Transcribing… 99 %")
        #expect(S.stage(.cleaning(fraction: 1)) == "Cleaning up captions… 100 %")
        #expect(S.stage(.transcribing(fraction: -0.5)) == "Transcribing… 0 %")
        #expect(S.stage(.cleaning(fraction: .nan)) == "Cleaning up captions… 0 %")
    }

    @Test func inspector() {
        #expect(S.inspectorNone == "Drag the yellow handles to trim. Click a zoom or a caption to edit it.")
        #expect(S.inspectorZoom == "Zoom")
        #expect(S.followPointer == "Follow the pointer")
        #expect(S.zoomHint == "Drag the yellow frame in the preview to choose where it zooms.")
        #expect(S.delete == "Delete")
        #expect(S.captionPlaceholder == "Caption text")
        #expect(S.captionCounter(17) == "17/84")
        #expect(S.range(MediaRange(start: 12.4, end: 16)) == "0:12.4 – 0:16.0")
    }

    @Test func moreMenu() {
        #expect(S.replanZoom == "Re-plan Zoom")
        #expect(S.removeAllZooms == "Remove All Zooms")
        #expect(S.redoCaptions == "Redo Captions")
        #expect(S.removeAllCaptions == "Remove All Captions")
        #expect(S.resetTrim == "Reset Trim")
    }

    @Test func exportSheet() {
        #expect(S.sheetTitle == "Export")
        #expect(S.format == "Format")
        #expect(S.mp4 == "MP4")
        #expect(S.gif == "GIF")
        #expect(S.captions == "Captions")
        #expect(S.captionChoice(.off) == "Off")
        #expect(S.captionChoice(.burnedIn) == "Burned in")
        #expect(S.captionChoice(.sidecar) == ".srt file")
        #expect(S.width == "Width")
        #expect(S.widthChoice(.w480) == "480 px")
        #expect(S.widthChoice(.w720) == "720 px")
        #expect(S.widthChoice(.original) == "Original")
        #expect(S.frameRate == "Frame rate")
        #expect(S.fpsChoice(10) == "10 fps")
        #expect(S.fpsChoice(15) == "15 fps")
        #expect(S.fpsChoice(24) == "24 fps")
        #expect(S.burnInCaptions == "Burn in captions")
        #expect(S.noCaptionsYet == "No captions yet.")
        #expect(S.cancel == "Cancel")
        #expect(S.exportButton == "Export")
        #expect(S.exporting(0.426) == "Exporting… 42 %")
        #expect(S.mp4Summary(size: Size2D(width: 2560, height: 1440), duration: 75.4) == "2560 × 1440 · 01:15")
        #expect(
            S.gifSummary(size: Size2D(width: 480, height: 270), fps: 15, duration: 9.9) == "480 × 270 · 15 fps · 00:09")
    }

    @Test func exportAlerts() {
        #expect(S.exportFailedTitle == "Couldn't export")
        #expect(S.stopExportTitle == "Stop the export?")
        #expect(S.stopExportMessage == "The export in progress will be cancelled.")
        #expect(S.stopExport == "Stop Export")
        #expect(S.keepExporting == "Keep Exporting")
    }

    @Test func quickAccess() {
        #expect(S.edit == "Edit")
        #expect(S.exportGifAction == "Export GIF…")
        #expect(S.gifPanelTitle(fileName: "Recording 1.mp4") == "Export GIF — Recording 1.mp4")
    }
}
