# AGENTS.md — Pixlift

Offline macOS screenshots, screen recording, OCR, and colour picker in plain Swift (AppKit, ScreenCaptureKit, Vision, AVFoundation). No Xcode project; `./build` compiles directly with `swiftc`.

A windowless edition with the same function, every setting a `pixlift-cli` command and silent updates, is a separate repo (geragarazagh/pixlift-cli, a copy of this source with window.swift cut out, its hot-key half kept as keys.swift); a fix to the function code (app, capture, record, ocr, destinations, control) goes into both.

## Architecture

- `main.swift` — entry point, `answersForItself()` guard, calls `runPixliftCLI`.
- `cli.swift` — `pixlift-cli` (`ocr`, `screenshot`, `color`, `status`, `--file`, `--version`, `--help`).
- `app.swift` — `App` delegate, hot-key actions, permission flows, shutter sound, OCR/colour handlers.
- `capture.swift` — `/usr/sbin/screencapture` wrapper (the PNG keeps the display's color profile), names `yyyy-MM-dd HH-mm-ss`, clipboard `NSPasteboardItemDataProvider`.
- `crosshair.swift` — the area or text key pressed again while its crosshair is up takes the last selected portion (`screencapture -R`).
- `portion.swift` — where on the screen a selection was, read from the picture's `kMDItemScreenCaptureGlobalRect` attribute; Record Selected Portion records that place (`Crop` in record.swift).
- `destinations.swift` — per-kind (`shot`, `video`) save/clipboard settings and `com.apple.screencapture` one-time migration.
- `record.swift` — `ScreenCaptureKit` H.264 recorder (frames only when the screen changes, up to the display's refresh rate; at most 4096 x 2304, as macOS's own) + system audio & mic mixer into AAC `.mp4`; written as a QuickTime movie with a fragment every 10 s and remuxed (passthrough) to MP4 when finished (`MovieFile`), so a crash loses at most the last 10 s (some 15 of a screen that stands still): the next launch delivers the leftover movie (`App.recoverRecordings`). A microphone unplugged mid-recording is replaced by the default one; a recording that macOS ended, or that finished without its microphone, says so; no idle sleep while one runs.
- `ocr.swift` — Vision text recognition (Swift API on macOS 15+, legacy on 13–14) + QR fallback. On macOS 26+ the document reader (`RecognizeDocumentsRequest`) gives only geometry: a table comes out one row per line, cells joined by tabs; one-line label/value pairs side by side are one line joined by a tab; the characters and every other line stay the line reader's (section «tables and columns»).
- `paragraphs.swift` — joins the lines of a wrapped paragraph into one (a line is joined when the next word had no room at its end); fixed-width text, lists and tables keep their lines. Pure Foundation, tested without Vision.
- `window.swift` — fixed settings window, Carbon hot-key recorder, Open at Login helper.
- `control.swift` — local Unix socket `~/Library/Application Support/Pixlift/control.sock` (`state`, `access`, `toggle`, `start`, `stop`; `access` is what macOS allows Pixlift itself; `start` and `toggle` only from a program signed by the same team as the app) and the `com.geragaraza.pixlift.recordingStateChanged` broadcast.
- `updates.swift` — Sparkle 2.10.1 updater.
- `order.swift` — `RecordingOrder`: which recording ⌘Esc cancels when STT records too (the one started last); start time and cancel key on the `com.geragaraza.recording.changed` distributed notification. The same file is STT's `mac/order.swift`, in both repos of each: change all four.

## Build & Test

- `./build` — builds ad-hoc signed `Pixlift.app` (`-target arm64-apple-macos13.0`). Works with Xcode Command Line Tools alone (falls back to `iconutil`). Full Xcode is used for `Assets.car` (required when `SIGN_ID` is set).
- `./test docs/icon.png` — off-screen, after `./build` (which fetches Sparkle): what guards pictures and recordings (names, sweep, leftovers, fallback) and the faults that happened (socket, formats, gate, audio mix).
- `$TMPDIR/pixlift-tests recorder` — records the screen for eight seconds and compares the length of picture and sound; not in `./test`: only in a test machine, with Screen Recording allowed.
- A recording is written in `~/Library/Application Support/Pixlift/Recordings` (macOS empties the temporary folder when it starts); one that no folder takes ends in `~/Movies`.

## Invariants

- **Security**: CLI modes check `answersForItself()` so another app cannot borrow Pixlift's Screen Recording or folder permissions via `open -n -a Pixlift --args …`.
- **Zero network**: no network calls except Sparkle's: the appcast and, once the person clicks Install Update, the signed update.
- **Customizing locally**: edit source, run `./build`, replace `/Applications/Pixlift.app`. Ad-hoc re-signing resets Screen Recording TCC approval.
