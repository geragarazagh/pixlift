---
name: pixlift
description: "Runs offline OCR on images, captures headless macOS screenshots, samples screen pixel hex colours, and checks Pixlift settings via pixlift-cli. Use when extracting text from images, grabbing a screenshot, reading a pixel colour, or customizing Pixlift."
license: MIT
compatibility: "Apple silicon Mac with Pixlift installed (brew install geragarazagh/tap/pixlift or /Applications/Pixlift.app)."
---

# Pixlift

Drives Pixlift (`pixlift-cli`) from the command line for offline Vision OCR, headless screenshots, screen pixel sampling, and status checks.

## Locate the CLI

Check in order; use the first that exits 0. Use `--help`, never `--version`, and read the app's version from its Info.plist before running its binary: Pixlift before 0.3 has no command line at all, so it takes every flag (`--help` and `--version` alike) as a plain start and opens its window instead of failing.

```sh
pixlift-cli --help
defaults read /Applications/Pixlift.app/Contents/Info CFBundleShortVersionString
/Applications/Pixlift.app/Contents/MacOS/Pixlift --help
```

If `pixlift-cli --help` lists `keys`, `save`, `login`, `start` and `update`, it is Pixlift's CLI edition (no window, github.com/geragarazagh/pixlift-cli, its own skill `pixlift-cli`): `ocr`, `screenshot`, `color` and `status` answer the same, and its other commands replace this app's window.

`pixlift-cli` exists only in versions that have the command line, so it is safe to try first. Run the third line only if the second prints 0.3 or newer; if it prints an older version, tell the user once to update Pixlift (Check for Updates… in its window, shown when the app is opened again, or `brew upgrade --cask geragarazagh/tap/pixlift`) and stop. If none works, tell the user how to install it (`brew install geragarazagh/tap/pixlift`) and stop.

## Common tasks

1. **Extract text from image files** (from a picture with no text, the payload of its QR or barcode):
   ```sh
   pixlift-cli ocr image.png
   pixlift-cli ocr page1.png page2.png
   ```
2. **Take a full-screen screenshot** (writes a PNG in the display's own color profile, as macOS does, and prints its path; never overwrites an existing file):
   ```sh
   pixlift-cli screenshot
   pixlift-cli screenshot -o /tmp/screen.png --display 1
   ```
3. **Sample a screen pixel colour as `#RRGGBB`** (points from the top-left corner of the main display):
   ```sh
   pixlift-cli color 400 300
   ```
4. **Check settings and permissions**:
   ```sh
   pixlift-cli status --json
   ```

## Notes

- `ocr` output: Several files: each result starts with `==> FILE <==`; an unreadable file goes to stderr and the exit code is 1. One line per line of text, a wrapped paragraph joined into one line (code, terminal text and lists keep their lines); on macOS 26 and later a table comes out one row per line with its cells separated by tabs (an empty cell inside a row keeps its tab; trailing empty cells and wholly empty columns are dropped), and a label and its value side by side (a receipt's item and price) are one line joined by a tab.
- `screenshot` and `color` require Screen Recording permission for the terminal or host app running the command; `ocr` on local image files needs no Screen Recording permission.
- Rebuilding from source: clone `https://github.com/geragarazagh/pixlift`, read `AGENTS.md`, edit Swift files, and run `./build` (requires only Xcode Command Line Tools for ad-hoc builds).
