# Wave 2 Captions manual checklist

This pass checks the Captions settings pane and the caption pipeline's privacy promises on your Mac. CI already checked every fallback, the redaction tables, the vocabulary filter, the validator, the request sent to Claude and every string; the Mac batch checked transcription, the on-device model, timing and speed. Captions in the timeline window (C) are checked in the timeline's pass. Only your eyes and hands can check what follows.

## Before you start

1. Apple Intelligence on: System Settings → Apple Intelligence & Siri.
2. An Anthropic key saved and tested: Settings → AI → Save, then Test key shows `Key works.`
3. Build and install a **debug** build of the wiring branch (D, E and F use the debug channel, which only debug builds have; the timeline window isn't wired yet):
   ```sh
   cd ~/path/to/bugeye
   git fetch origin && git checkout feat/wave2-captions-wiring && git pull
   CONFIG=debug SIGN_IDENTITY="Bugeye Dev" scripts/bundle.sh && scripts/install.sh ~/Applications
   ```
4. Make two short recordings with the mic on (⇧⌘5), saying a few sentences: one of about 10 s, one of about 1 minute naming something on screen (e.g. "GitHub"). Their files are in `~/Pictures/Bugeye/` (names like `Recording 2026-12-05 at 14.03.12.mp4`).

## How to check

```sh
log show --last 10m --predicate 'subsystem == "dev.msenechal.bugeye" && category == "captions"'
SOCK="$(getconf DARWIN_USER_TEMP_DIR)bugeye-debug.sock"
dbg() { printf '%s\n' "$*" | nc -U "$SOCK"; }   # one command, one answer line
dbg ping                                         # expect: pong
dbg captions.state                               # the last read; call it twice for a fresh one
SHORT="$HOME/Pictures/Bugeye/Recording … .mp4"   # paste the 10 s recording's path (spaces are fine)
LONG="$HOME/Pictures/Bugeye/Recording … .mp4"    # and the 1-minute one's
dbg captions.prepare "$SHORT"                    # expect: started
dbg captions.result                              # running, then {"origin":…,"notice":…,"sent":…,"cues":[…]}
```

## A. The pane

1. Settings → Captions. You see `Clean up captions with` with `This Mac` selected and its note `Uses Apple Intelligence on this Mac. Nothing leaves your Mac.`, and `Claude` with its note `Sends the transcript text, and on-screen words that match it, to Claude after removing anything that looks like a secret. Audio and video never leave your Mac. Uses the key in the AI pane; without it, offline, or if Claude declines, this Mac cleans them up instead.`
2. The Apple Intelligence line says `Apple Intelligence is ready.`
3. `English speech model` says `Installed`, or `Not downloaded yet. It downloads the first time captions are made.` with `Download Now`.
4. If it offers Download Now: press it. You see `Downloading… <n> %` move, then `Installed`. (If it was already installed, note it and skip.)
5. Turn Apple Intelligence off in System Settings and come back: within 2 s the line says `Apple Intelligence is off, so captions stay the raw transcript. Turn it on in System Settings → Apple Intelligence & Siri.` Turn it back on.
6. The toggle `Describe clicks and shortcuts when a recording has no speech` is on; turn it off and on again; quit and relaunch Bugeye: it keeps your last choice.

## B. Choosing Claude

1. Select `Claude`. Bugeye comes to the front and an alert shows: `Clean up captions with Claude?`, the body `When you open a recording in the timeline, Bugeye will send its transcript text, and on-screen words that match it, to Claude. It removes anything that looks like a secret first. Audio and video never leave your Mac.`, and the buttons `Use Claude` (default) and `Cancel`.
2. `Cancel`: `This Mac` stays selected.
3. Select `Claude` again, then `Use Claude`: `Claude` is selected. Turn Apple Intelligence off in System Settings for this step: within 2 s the line says `Apple Intelligence is off, so captions stay the raw transcript if Claude can't clean them up. Turn it on in System Settings → Apple Intelligence & Siri.` Turn it back on.
4. Select `This Mac`, then `Claude` again: no alert this time.

## C. Captions in the timeline window

Checked in the timeline's manual pass (needs the timeline wiring).

## D. Claude offline falls back

With `Claude` selected, Wi-Fi off: `dbg captions.prepare "$SHORT"`, then `dbg captions.result` until it isn't `running`. The notice ends `Sent to Claude: transcript text and matching on-screen words.` and starts `Claude couldn't clean up the captions (Anthropic couldn't be reached), so this Mac did.` Wi-Fi back on.

## E. No key falls back, with nothing sent

Remove the key (Keychain Access: delete the `dev.msenechal.bugeye` Anthropic item), then `dbg captions.prepare "$SHORT"` and `dbg captions.result`: `Claude couldn't clean up the captions (no API key is saved), so this Mac did.`, with no "Sent to Claude" line. Save the key again.

## F. One real Claude cleanup

With `Claude` selected: `dbg captions.prepare "$LONG"`, then `dbg captions.result`. Check: product names spelled as on screen, punctuation, the notice `Captions cleaned up by Claude. Sent: transcript text and matching on-screen words.` Then run the log command above: no recognised words, no on-screen text and no caption text appear, only counts and case names.

Say "all good", or list what failed with the step number.
