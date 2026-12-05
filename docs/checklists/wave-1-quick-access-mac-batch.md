# Wave 1 Quick Access: Mac batch

For the Claude session that runs the `needs-mac-check` batch on the user's Mac (`design/14` §5 step 9, contracts §9, spec §8.4). It runs on PR #19's head, with Capture's wiring already on `main` and merged in. The user's manual pass (`docs/checklists/wave-1-quick-access.md`) follows on the same build.

## Setup

```sh
cd ~/path/to/bugeye
git fetch origin && git checkout feat/wave1-quick-access-wiring && git pull
make test                                   # every target, the Quick Access macOS tests included
CONFIG=debug SIGN_IDENTITY="Bugeye Dev" scripts/bundle.sh && scripts/install.sh ~/Applications   # a debug build: the debug channel exists only there
SOCK="$(getconf DARWIN_USER_TEMP_DIR)bugeye-debug.sock"
dbg() { printf '%s\n' "$*" | nc -U "$SOCK"; }   # one command, one answer line
dbg ping                                    # expect: pong
dbg modules                                 # includes capture and quickAccess
```

The first build's Bugeye must not be running (it holds ⇧⌘3 / ⇧⌘4). Screen & System Audio Recording must be granted to the new Bugeye.

## Batch

Each step: drive with the debug channel, read the result with `dbg quickAccess.stack` (one JSON array, oldest first; each row `id`, `file`, `kind`, `saved`, `hovered`, `selected`, `editing`, `frame` = `[x, y, width, height]` in Cocoa global points, origin bottom-left of the primary display; flip y with the primary display's height for CGEvent / screen coordinates).

1. **A thumbnail per capture.** `dbg 'set quickAccess.autoDismissSeconds 0'`, then `dbg 'hotkey capture.fullscreen'`.
   Pass: `dbg events` ends with a `created` from `capture`, and `dbg quickAccess.stack` has one row whose `file` is that capture's file name.
2. **Drag-out copies the current file.** `dbg 'set capture.saveToFolder false'`, take a capture (step 1), then post a mouse drag (CGEvent: down at the centre of the image area, which is the top 136 pt of `frame`, move, up) onto a Finder window showing a temp folder (e.g. `mktemp -d`, opened with `open`).
   Pass: that folder now holds a copy of the file named in the row. Then save it (click `Save` in the strip, or the drag test's own step), drag again into a second folder: the copy is the saved file (same bytes as `~/Pictures/Bugeye/<file>`).
3. **Focus returns to the fixture.** `make fixture` (or open the fixture app), click its `Type here` field, take a capture, move the pointer (CGEvent mouse move) over the thumbnail's `frame`: `hovered` becomes `true`; move it away, then type `abc` with CGEvent key events.
   Pass: the fixture's field contains `abc`, and the row's `hovered` is `false`.
4. **Thumbnails never appear in a capture.** With one or more thumbnails shown, `dbg 'hotkey capture.fullscreen'` again and read the new capture's PNG at the pixels under each earlier row's `frame` (scaled by the display's scale).
   Pass: those pixels are the desktop behind, not the night-chrome gradient (`#2B3242` → `#1B1F29`).
5. Put settings back: `dbg 'set quickAccess.autoDismissSeconds 5'`, `dbg 'set capture.saveToFolder true'`.

Record pass or fail for each step on PR #19, with the run's log lines (`log show --last 10m --info --predicate 'subsystem == "dev.msenechal.bugeye" && category == "quickAccess"'`). A failure gets a fix PR on a `feat/wave1-quick-access-<slice>` branch.
