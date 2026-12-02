<p align="center">
  <img src="Resources/Branding/SnipzyMascot.png" width="160" alt="Snipzy mascot: winking cyan scissors">
</p>

<h1 align="center">Snipzy</h1>

<p align="center">
  A tiny macOS menu-bar app that captures a region, lets you <b>annotate</b> it, then copies or saves it.<br>
  <a href="https://github.com/epulla/snipzy/actions/workflows/ci.yml"><img src="https://github.com/epulla/snipzy/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
</p>

<p align="center">
  <a href="https://github.com/epulla/snipzy/releases/download/v0.7.0/Snipzy-0.7.0.zip"><img src="https://img.shields.io/github/v/release/epulla/snipzy?style=for-the-badge&logo=apple&label=Download%20for%20macOS&color=2ea44f" height="48" alt="Download Snipzy for macOS"></a><br>
  <sub>macOS 14 or later · Apple Silicon and Intel · <a href="#install">install steps</a> · <a href="https://github.com/epulla/snipzy/releases">all releases</a></sub>
</p>

https://github.com/user-attachments/assets/9b0de0cd-086a-4c2d-9d2b-c9600d550014

## Features

- **Quick capture.** Start from the menu bar with `Cmd-Shift-4`.
- **Draw on screen.** Press `Cmd-Shift-6` to freeze the display under the mouse and annotate it in place.
- **Mark up screenshots.** Use pen, highlighter, lines, arrows, rectangles, ellipses, and text.
- **Hide private details.** Pixelate parts of an image.
- **Read Text.** Copy text out of a screenshot with on-device recognition.
- **Undo and redo.** Step backward or forward through edits.
- **Copy or save.** Copy the finished image or save it as PNG.
- **Auto-copy (optional).** Turn on "Copy image to clipboard after each edit" in Settings (`Cmd-,`) to keep the clipboard up to date while you annotate.
- **Launch at login.** On by default; turn it off in Settings.
- **Recent captures.** Reopen your last captures from the menu bar **Recent** menu. Snipzy keeps the last 10 by default (change it in Settings) in `~/Library/Application Support/Snipzy/History/`, including your annotations after you copy or save.
- **History panel.** Click the clock button in the editor toolbar to show recent captures on the right; click one, use the ▲/▼ arrows floating at the top and bottom of the image, or press `↑`/`↓`, to switch the same window to a newer or older capture. Click an item's trash icon to delete it from history. Drawings stay editable until you quit Snipzy; after that, history keeps the flattened image.

## Shortcuts

| Key | Tool |
| --- | --- |
| V | Move |
| P | Pen |
| H | Highlight |
| L | Line |
| A | Arrow |
| R | Rectangle |
| E | Ellipse |
| T | Text |
| B | Pixelate |
| O | Read Text |

In the editor, `↑` shows the newer capture and `↓` the older one.

In draw mode, `Enter` opens the drawing in the editor (and copies it), `Shift-Enter` saves it as PNG, and `Esc` exits.

## Requirements

- macOS 14 or newer
- Swift 6 toolchain for local builds
- Screen Recording permission

## Install

```sh
brew install --cask epulla/tap/snipzy
```

Or download the latest ZIP from [Releases](https://github.com/epulla/snipzy/releases),
unzip it, and move `Snipzy.app` to `/Applications`.

Release builds are ad-hoc signed and not notarized. On first launch, Control-click
`Snipzy.app`, choose **Open**, and confirm. macOS may instead show **Open Anyway**
under **System Settings > Privacy & Security**. After each upgrade, you may need to
re-grant Screen Recording permission.

## Setup

Grant Screen Recording permission in `System Settings > Privacy & Security >
Screen Recording`. For `make run`, grant permission to the terminal or IDE running
Snipzy, then restart it after changing permission.

Snipzy uses `Cmd-Shift-4`. Disable macOS's default shortcut in `System Settings >
Keyboard > Keyboard Shortcuts > Screenshots` so Snipzy can receive it.

## Use

1. Press `Cmd-Shift-4` and select an area.
2. Edit the capture with the annotation tools.
3. Copy the image or save it as PNG.

A new capture closes editor windows that have no annotations; annotated ones stay
open. Older captures are in the editor's history panel and the menu bar **Recent** menu.

To draw on screen, press `Cmd-Shift-6` and use the same tools. Press `Enter` to
open the result in the editor, `Shift-Enter` to save it, or `Esc` to exit. Saved
files are named `snipzy-<date>_<time>.png`.

For OCR, press `O` or click the eye button, then select text. OCR runs on-device;
edit or copy its result from the popover.

## CLI

The Homebrew cask also installs `snipzy`, so scripts and AI agents can capture,
read text and annotate without the UI:

```sh
snipzy capture --window Safari -o shot.png   # or --display 1, --rect x,y,w,h, --interactive
snipzy ocr shot.png --json                   # text lines with pixel boxes
snipzy annotate shot.png --spec spec.json -o out.png [--open]
```

Annotation specs use image pixels with the origin at the top-left:

```json
{"annotations": [
  {"tool": "arrow", "from": [40, 40], "to": [300, 180]},
  {"tool": "rectangle", "rect": [300, 180, 220, 60]},
  {"tool": "text", "at": [320, 250], "text": "Click here"}
]}
```

`capture` and `annotate` also save to History; annotating a capture updates its
entry instead of adding one. Pass `--no-history` to skip.

Run `snipzy <command> --help` for every option and tool. Capture needs Screen
Recording permission for the terminal or app running `snipzy`. Open Snipzy once
after each install or upgrade (see above); until then macOS kills `snipzy`
silently (exit 137). Agents can use
[`skills/snipzy/SKILL.md`](skills/snipzy/SKILL.md).

## Build

```sh
make build
make test
make bundle
open dist/Snipzy.app
```

`make bundle` creates `dist/Snipzy.app`. Use `make run` to launch the development
build directly.

## More

- [Roadmap](docs/ROADMAP.md)
- [Cross-platform plan](docs/CROSS_PLATFORM_PLAN.md)
