# SnipLens

A fast, native freeze-screen screenshot and markup plugin for `omarchy-shell` *(formerly Omarchy Snippet)*. Click the scissors icon in your bar (or trigger a Hyprland keybinding) to drag a region or **click any window to snap**, annotate with **arrows, boxes, highlighter, pixelate redaction, numbered steps, and text**, copy text via **OCR**, wrap in a **Beautify frame**, and **right-click to Copy, Save, or Save as…**.

![SnipLens preview](preview.png)

## Features

- **Bar widget with Recent Snips history** — placed in the `right` section by default (supports horizontal, vertical, and transparent bars). Right-click for capture modes (**Region**, **Window snap**, **Fullscreen**, **Delay 3s**, **Delay 5s**), **recent session snip thumbnails** (click to reopen in the editor, or hover-copy back to clipboard), live toggle options, and the graphical default save folder picker.
- **Click-to-snap window capture (`W`)** — reads visible Hyprland windows on the active monitor so hovering highlights any window with its dimensions; single-click captures that window instantly, or drag anywhere for a freeform region.
- **7-tool annotation suite (`D`)** — all exported losslessly at native capture resolution and anchored to screenshot pixels if you adjust the crop:
  - **Pen (`P`)** — smooth anti-aliased freehand curves (`Shift` for straight lines)
  - **Arrow (`A`)** — directional callout with proportioned arrowhead
  - **Box (`B`)** — rounded rectangle outline (`Shift` for square)
  - **Highlight (`H`)** — wide translucent highlighter marker
  - **Redact (`X`)** — irreversible ImageMagick pixelation box for API keys, emails, and tokens
  - **Step (`E`)** — auto-incrementing numbered badges (`1`, `2`, `3`…) with auto-contrast numerals
  - **Text (`T`)** — click anywhere to type a crisp haloed label inline
  - Plus 8 high-contrast swatches, custom `#RRGGBB` hex input, thickness presets + `1–32 px` slider (`[` / `]`), and full **Undo** / **Redo** (even after **Clear**).
- **One-click OCR — Copy text (`O`)** — optional button powered by `tesseract` (automatically shown when `tesseract` is installed) that extracts text from the exact cropped region before annotations and copies it to the Wayland clipboard.
- **Beautify presentation frames (`G`)** — live toggle adding rounded corners, padding, soft drop shadow, and 5 curated gradient backdrops (*Midnight*, *Ocean*, *Mauve*, *Amber*, *Forest*).
- **Adjust crop (`R`)** on the same frozen screenshot with 8 resize handles, drag-to-move, and arrow-key pixel nudging (`Shift+Arrow` for 10 px), plus right-click Copy/Save straight from the selection box.
- **Native graphical folder browser & Safe Save As** — quick-place chips (`Screenshots`, `Pictures`, `Downloads`, `Documents`, `Home`), breadcrumbs, hidden-folder toggle, inline **New folder**, overwrite warning with explicit **Replace**, and one-toggle default folder update.
- **Localized, theme-aware & private** — ships in **7 languages** (`en`, `da`, `de`, `es`, `fr`, `ja`, `pt-BR`), follows live Omarchy themes, motion (`omarchy toggle animations`), and RTL mirroring. Zero network requests, runs strictly as your user with no elevated privileges, and temporary files / session history live in owner-only `0700` runtime directories.

## Dependencies

All required dependencies ship with a standard Omarchy installation:

- `grim` — screen capture
- `imagemagick` (`magick`) — lossless native-resolution PNG cropping, annotations, pixelation, and beautify frames
- `wl-clipboard` (`wl-copy`) — copying images and OCR text to the Wayland clipboard
- `hyprctl` *(optional)* — click-to-snap window geometry on Hyprland
- `tesseract` *(optional)* — enables the **Copy text (OCR)** button when installed
- `xdg-user-dir` *(optional)* — resolves XDG quick-place folders

## Installation

```bash
omarchy plugin add https://github.com/yanntalhouarne/omarchy-snippet.git --enable --section right
```

Or install from a local copy (without symlinks):

```bash
omarchy plugin validate ./omarchy-snippet
cp -r ./omarchy-snippet ~/.config/omarchy/plugins/io.github.yanntalhouarne.omarchy-snippet
omarchy-shell shell rescanPlugins
omarchy plugin enable io.github.yanntalhouarne.omarchy-snippet --section right
```

## Usage & Shortcuts

### Bar icon

| Action | Behavior |
| --- | --- |
| **Left-click** | Start a region / click-to-snap window snip (or dismiss if open) |
| **Right-click** | Open capture modes, recent session snips, live toggles, and save folder picker |
| **Middle-click** | Start an immediate fullscreen snip |

### Selection & preview shortcuts

| Key | Action |
| --- | --- |
| **Right-click image** | Context menu (Copy, Copy text OCR, Save, Save as…, Annotate, Beautify, Adjust crop, New, Fullscreen, Close) |
| `Ctrl+C` | Copy snippet PNG to clipboard |
| `O` | Extract and copy text via OCR (when `tesseract` is installed) |
| `Ctrl+S` / `Ctrl+Shift+S` | Quick save / Save as… with folder browser |
| `D` | Toggle **Annotate** toolbar |
| `P` / `A` / `B` / `H` / `X` / `E` / `T` | Switch tool while annotating (Pen, Arrow, Box, Highlight, Redact, Step, Text) |
| `[` / `]` | Decrease / increase tool thickness |
| `Ctrl+Z` / `Ctrl+Shift+Z` (`Ctrl+Y`) | Undo / Redo annotation |
| `G` | Toggle **Polish** (Beautify rounded shadow backdrop frame) |
| `W` | Toggle click-to-snap Hyprland windows while selecting |
| `R` | Adjust crop handles on the frozen capture (`Arrow` / `Shift+Arrow` nudge) |
| `N` / `F` | New region snip / Fullscreen snip |
| `Enter` / `Esc` | Confirm crop or text input / dismiss menu or overlay |

### Optional Hyprland keybindings

```conf
# Instant region / click-to-snap window snip
bindd = SUPER SHIFT, S, SnipLens region, exec, omarchy-shell shell summon io.github.yanntalhouarne.omarchy-snippet

# Fullscreen snip into preview
bindd = SUPER SHIFT ALT, S, SnipLens fullscreen, exec, omarchy-shell shell summon io.github.yanntalhouarne.omarchy-snippet '{"mode":"fullscreen"}'

# 3-second delayed snip
bindd = SUPER CTRL, S, SnipLens delayed, exec, omarchy-shell shell summon io.github.yanntalhouarne.omarchy-snippet '{"mode":"region","delay":3}'
```

## Configuration

Toggle options live from the bar right-click menu or in `~/.config/omarchy/shell.json`:

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `saveDir` | `string` | `""` | Custom PNG save directory (`~/` supported). Empty resolves `$OMARCHY_SCREENSHOT_DIR` → `~/Pictures/Screenshots`. |
| `windowSnap` | `boolean` | `true` | Highlight Hyprland windows during selection for single-click capture. |
| `beautifyDefault` | `boolean` | `false` | Apply rounded card frame + shadow + gradient backdrop by default. |
| `closeAfterCopy` | `boolean` | `false` | Automatically close preview after copying image or OCR text. |
| `closeAfterSave` | `boolean` | `false` | Automatically close preview after saving to disk. |
| `includeCursor` | `boolean` | `false` | Include the mouse cursor in captures (`grim -c`). |
| `notifyOnAction` | `boolean` | `true` | Show transient notification after copy, OCR, or save. |

## Development & Verification

```bash
omarchy plugin validate .
node tests/snippet_model_test.mjs
omarchy agent look plugin .
omarchy agent look plugin . --set snipActive=true
```

## Updating & Removal

```bash
omarchy plugin update io.github.yanntalhouarne.omarchy-snippet
omarchy plugin disable io.github.yanntalhouarne.omarchy-snippet
omarchy plugin remove io.github.yanntalhouarne.omarchy-snippet
```

## License

[MIT](LICENSE)
