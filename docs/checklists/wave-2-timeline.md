# Wave 2 timeline manual checklist

This pass checks the recording timeline window on your Mac: opening it, the preview and transport, trimming, the automatic zoom with no edits, editing zooms and captions, exporting, Quick Access ⋯ → Export GIF…, undo, and the window following its file. CI and the Mac batch already checked the editing rules, the store, delivery and identity, the strings, the exports' sizes and durations and the burned-in captions. Only your eyes and hands can check what follows, above all **D: whether the zoom looks good with no edits**.

## Before you start

1. Turn Apple Intelligence on (System Settings → Apple Intelligence & Siri) and let it finish downloading.
2. Build and install the wiring branch (it includes `main` with motion, captions and export):
   ```sh
   cd ~/path/to/bugeye
   git fetch origin && git checkout feat/wave2-timeline-wiring && git pull
   make install          # a release build is fine here; the Mac batch (docs/checklists/wave-2-timeline-mac-batch.md) uses the debug build
   ```
3. Record three real 1–3 minute demos of your own work with ⇧⌘5, Mic on, **speaking** as you go and clicking normally. Record one on the built-in Retina display and, if you can, one on a 1× external display (test J).
4. Keep a fourth short recording you never open in the window (test G6).

## Shortcuts

| Key or item | Where | Does |
|---|---|---|
| Edit, or double-click | a recording's Quick Access thumbnail | opens the timeline window |
| Open Last Capture | the Bugeye menu | opens the last recording in the window |
| ⋯ → Export GIF… | a recording's Quick Access thumbnail | exports the whole recording as a GIF, no window |
| Space | the window | play / pause |
| ← / → , ⇧← / ⇧→ | the window | one frame, one second |
| I / O | the window | trim start / end at the playhead |
| Z / C | the window | Add Zoom / Add Caption at the playhead |
| Delete or ⌫, Esc | the window | delete the selection, deselect |
| ⌘E | the window | Export… |
| ⌘Z / ⇧⌘Z | Edit menu | undo / redo |
| ⌘= ⌘− ⌘0 | View menu | zoom the lanes in, out, to fit |
| ⋯ | the transport bar | Re-plan Zoom, Remove All Zooms, Redo Captions, Remove All Captions, Reset Trim |

## How to check

```sh
ls -l ~/Library/Application\ Support/dev.msenechal.bugeye/Edits         # one <id>.edit.json per opened recording
ls -l ~/Library/Application\ Support/dev.msenechal.bugeye/Transcripts
ls -l ~/Pictures/Bugeye                                                   # exports
xattr -l ~/Pictures/Bugeye/<file>                                         # dev.msenechal.bugeye.* on exports
log show --last 10m --info --predicate 'subsystem == "dev.msenechal.bugeye" && (category == "timeline" || category == "captions" || category == "export")'
```

## A. Opening

1. Click Edit on a demo's thumbnail. **Expected:** a window titled with the file name, the preview at the start, zoom blocks already on the Zoom lane, and the status line `Transcribing… <n> %` then a captions line such as `Captions cleaned up on this Mac.`
2. Close it; double-click the thumbnail. **Expected:** the same window, restored.
3. Bugeye menu → Open Last Capture right after a recording. **Expected:** the timeline window, not the editor.
4. Click Edit again while the window is open. **Expected:** the same window comes forward; no second window.

## B. Preview and transport

1. Press Space, Space. **Expected:** it plays with captions burned in, then pauses; the clock reads `0:12.4 / 1:30.0`-style.
2. ← → ⇧← ⇧→. **Expected:** one frame and one second steps.
3. Trim the end to the middle (O), move the playhead past it, press Space. **Expected:** playback starts at the trim start and stops at the trim end.

## C. Trim

1. Drag both yellow handles. **Expected:** outside the trim every lane is dimmed.
2. I and O at two playhead positions. **Expected:** the handles jump there.
3. ⋯ → Reset Trim. **Expected:** the whole recording again.

## D. Zoom with no edits (B1)

1. For each of the three demos, without touching the zoom, ⌘E → MP4 → Export. Watch each export.
2. **Expected:** zooms follow your clicks and look good. Note any moment that zooms **too much, too often or in the wrong place**, with the demo and the time. Say whether you'd ship it as is.

## E. Zoom editing

1. Drag a zoom block, resize it by its edges, select it and press Delete. **Expected:** it moves, resizes (never under 1 s), disappears.
2. Z at a free spot. **Expected:** a new `2×` block, selected. Change its scale in the inspector and tick `Follow the pointer`. **Expected:** the block reads e.g. `2.5× · follow`.
3. With the block selected and paused, drag the yellow frame in the preview. **Expected:** the preview shows the whole frame with the yellow frame; playing shows the zoom on the new spot.
4. ⋯ → Re-plan Zoom. **Expected:** your edited blocks stay; automatic ones are re-planned.

## F. Captions

1. Watch the status line while captions arrive. **Expected:** stage lines, then one notice line.
2. Click a caption, edit its text, press Return. **Expected:** the counter `<n>/84`, the new text in the block and the preview.
3. Drag and resize a caption (never under 0.3 s). Select a caption and press Delete. C at a free spot, then Esc without typing. **Expected:** the deleted caption is gone (⌘Z brings it back); the empty caption disappears.
4. ⋯ → Redo Captions after editing. **Expected:** your edits are replaced; ⌘Z brings them back.
5. Turn on Claude cleanup in the Captions pane, open a never-opened demo. **Expected:** a notice saying what was sent to Claude.

## G. Export

1. ⌘E on a recording with captions. **Expected:** MP4 with Captions `Burned in` selected. On one without captions: `Off`, disabled, with `No captions yet.`
2. Export MP4 Off, Burned in and .srt file. **Expected:** `<name> (edited).mp4`, then ` (2)`, ` (3)`; the `.srt` beside the third; each appears in Quick Access with a `▶ mm:ss` badge.
3. Export GIF at 480 and Original. **Expected:** `<name>.gif` with a `GIF` badge; it opens and loops in Safari.
4. Start a long export and press Cancel. **Expected:** nothing delivered. Start one and close the window. **Expected:** `Stop the export?` / `The export in progress will be cancelled.`, `Keep Exporting` keeps going. Start one and quit Bugeye. **Expected:** the same alert, app-modal; Keep Exporting keeps Bugeye running.
5. Quick Access ⋯ → Export GIF… on a recording opened and trimmed. **Expected:** a small panel `Export GIF — <file name>` with progress; the GIF is the whole recording at your last GIF width and fps, with your zooms.
6. The same on the never-opened recording. **Expected:** the automatic zooms are visible, no captions, and `ls Edits` shows no file for it. Cancel one halfway: no file, nothing on the clipboard. Quit during one: the `Stop the export?` alert.

## H. Undo and redo

1. Make ten different edits (trim, zoom, caption), then ⌘Z ten times and ⇧⌘Z ten times. **Expected:** each edit undoes and redoes as one step; a drag is one step.

## I. The file changes while open

1. Quick Access Save on a recording in the temp folder while its window is open. **Expected:** the window's title follows; exports still work.
2. Quick Access Delete while the window is open. **Expected:** the window closes; `ls Edits` no longer has its file.
3. While the window is open, the recording's thumbnail doesn't auto-dismiss; after closing it does.

## J. The 1× display

1. Open the demo recorded on the 1× external display. **Expected:** automatic zooms at `1.5×`, and the scale choices `1.25×` `1.5×`.

When done, say "all good", or list the numbers that failed (and for D, your notes on the zoom).
