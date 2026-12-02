---
name: snipzy
description: Use when you need to take a macOS screenshot, read text and its position from an image, or draw arrows, boxes, text, highlights or pixelation on an image with the snipzy CLI.
---
# snipzy CLI

`snipzy` is the Snipzy app's command line (installed by `brew install --cask epulla/tap/snipzy`). It prints the output path (or JSON) to stdout, errors to stderr, and exits `0` on success, `1` on failure (cancelled capture, unreadable file, missing permission), `2` on bad arguments or spec. Run `snipzy <command> --help` for details. If `snipzy` dies silently with exit `137`, macOS has not approved the app yet: ask the user to open Snipzy.app once (Control-click > Open).

All image coordinates are **image pixels, origin top-left**. `--rect` for capture is in **screen points**.

## Capture

```sh
snipzy capture --display 1 -o shot.png            # whole display (1 = main)
snipzy capture --rect 0,0,800,600 -o shot.png     # screen area in points
snipzy capture --window "Safari" -o shot.png      # frontmost on-screen window of an app
snipzy capture --interactive -o shot.png          # user drags a region; exit 1 if cancelled
snipzy capture --window Safari -o shot.png --json # {"path": "/abs/shot.png"}
```

Capturing needs Screen Recording permission for the app that runs `snipzy` (Terminal, iTerm, your IDE or agent host) in System Settings > Privacy & Security > Screen Recording. Without it, capture exits `1` with "could not create image". Ask the user to grant it and restart that app; do not work around it.

Retina screenshots have 2 pixels per point, so pixel coordinates are double the `--rect` point values.

## Read text

```sh
snipzy ocr shot.png          # plain text, top to bottom
snipzy ocr shot.png --json   # [{"text":"Sign in","x":120,"y":48,"w":96,"h":22,"confidence":1}]
```

Boxes are pixels, top-left. Use them to place annotations. OCR can miss text over transparent pixels; real screenshots are opaque.

## Annotate

```sh
snipzy annotate shot.png --spec spec.json -o out.png
snipzy annotate shot.png --spec - -o out.png < spec.json   # spec from stdin
snipzy annotate shot.png --spec spec.json -o out.png --open # also open it in the Snipzy editor
```

Spec:

```json
{"annotations": [
  {"tool": "arrow", "from": [40, 40], "to": [300, 180], "color": "#ff3b30", "width": 4},
  {"tool": "line", "from": [10, 380], "to": [400, 380]},
  {"tool": "rectangle", "rect": [300, 180, 220, 60]},
  {"tool": "ellipse", "rect": [50, 250, 120, 80]},
  {"tool": "pixelate", "rect": [10, 10, 200, 40]},
  {"tool": "pen", "points": [[400, 300], [420, 320], [450, 300]]},
  {"tool": "highlighter", "points": [[20, 200], [250, 200]]},
  {"tool": "text", "at": [320, 250], "text": "Click here", "size": 22}
]}
```

- `rect` is `[x, y, w, h]`; `at` is the text's top-left. Every coordinate must lie inside the image.
- `color` is `#rrggbb` or `#rrggbbaa`; default system red.
- `width` (default 3) and `size` (default 22) are image points, like the editor: on a Retina screenshot they draw twice as many pixels.
- `highlighter` draws like the editor's highlighter: translucent and at least 12 points wide.
- Annotations draw in order; later ones cover earlier ones.
- A bad item exits `2` naming it, e.g. `annotations[3]: unknown tool "star"`.

## History

`capture` and `annotate` save their output to Snipzy's History (menu bar **Recent** and the editor's history panel). `annotate` replaces the entry its input came from, so capture → annotate → annotate stays one entry; other inputs add a new entry. Add `--no-history` to skip it, e.g. for scratch or sensitive images. `ocr` never touches History.

## Recipe: point at something on screen

```sh
snipzy capture --window Safari -o /tmp/s.png
snipzy ocr /tmp/s.png --json            # find the box of the target text
# Suppose "Sign in" is at x=120, y=48, w=96, h=22:
snipzy annotate /tmp/s.png --spec - -o /tmp/out.png <<'EOF'
{"annotations": [
  {"tool": "rectangle", "rect": [112, 40, 112, 38]},
  {"tool": "arrow", "from": [20, 160], "to": [110, 70]},
  {"tool": "text", "at": [20, 170], "text": "Click Sign in"}
]}
EOF
```

Then view `/tmp/out.png` to check placement before sharing it.
