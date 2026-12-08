# Omarchy Snippet

A Windows Snipping Tool–style screenshot plugin for `omarchy-shell`. Click the scissors icon in the top-right bar (or trigger it from a Hyprland keybinding), drag to select a region on a frozen screen capture, and **right-click the preview** to quickly **Copy**, **Save**, or **Save as…**.

![Omarchy Snippet preview](preview.png)

## Features

- **Bar widget** placed in the `right` section by default (supports horizontal, vertical, and transparent bars).
- **Right-click bar menu with live options** — switch capture modes (**Region**, **Fullscreen**, **Delay 3s**, **Delay 5s**), toggle preferences without editing JSON, and pick your default save folder graphically.
- **Instant frozen-screen region selection** with subtle crosshair alignment guides and HiDPI-accurate native pixel cropping.
- **Classic preview card** with top toolbar (`New`, `Crop`, `Draw`, `Copy`, `Save`, `Save as`, `Close`) and a **right-click context menu** directly on the image.
- **Quick drawing & markup (`D`)** — draw smooth anti-aliased freehand strokes (or hold `Shift` for straight lines) with 8 high-contrast color swatches plus a custom `#RRGGBB` hex input, 4 thickness presets plus a `1–32 px` slider (`[` / `]`), live scaled brush cursor ring, **Undo** / **Redo** (even recovers **Clear**), and lossless native-resolution PNG export. Drawings stay anchored to the exact screenshot pixels if you adjust the crop.
- **Adjust crop (`R`)** on the same frozen screenshot with 8 resize handles, drag-to-move, and arrow-key pixel nudging (`Shift+Arrow` for 10 px), plus right-click Copy/Save straight from the selection box.
- **Native graphical folder browser** — click **Browse** in **Save as…**, click the folder path in the bottom-right status bar, or click **Save folder** in the bar menu to navigate folders with quick-place chips (`Screenshots`, `Pictures`, `Downloads`, `Documents`, `Home`), clickable breadcrumbs, hidden-folder toggle, and inline **New folder** creation.
- **Safe Save As** — validates PNG filenames and paths, warns before overwriting an existing file with an explicit **Replace** button, and lets you mark any chosen folder as the new default with one toggle.
- **Theme, motion, RTL & i18n ready** — runs inside `omarchy-shell` (no second Quickshell process), respects `omarchy toggle animations`, follows live theme colors, corners, and fonts, and loads translations from `i18n/`.
- **Clean & private** — zero network requests, no install scripts, all temporary captures live in a `0700` temp directory deleted automatically on close.

## Dependencies

All dependencies are included in a standard Omarchy installation (`omarchy-base.packages`):

- `grim` — screen capture
- `imagemagick` (`magick`) — lossless native-resolution PNG cropping and drawing export
- `wl-clipboard` (`wl-copy`) — copying PNG images to the Wayland clipboard
- `xdg-user-dir` *(optional)* — resolves your XDG `Pictures`, `Downloads`, `Documents`, and `Desktop` quick-place folders

## Installation

Install directly from the Omarchy Plugin Marketplace or with the Omarchy CLI:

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

## Usage

### Bar icon

| Action | Behavior |
| --- | --- |
| **Left-click** | Start a region snip on that monitor (or dismiss if already open) |
| **Right-click** | Open capture modes (Region, Fullscreen, Delay 3s, Delay 5s), live toggle options, and the default save folder picker |
| **Middle-click** | Start an immediate fullscreen snip |

### Preview & selection shortcuts

| Key | Action |
| --- | --- |
| **Right-click image** | Open context menu (Copy, Save, Save as…, Adjust crop, New, Fullscreen, Close) |
| `Ctrl+C` | Copy snippet PNG to clipboard |
| `Ctrl+S` | Quick save to your default save folder |
| `Ctrl+Shift+S` | Open inline Save as… drawer with folder browser |
| `D` | Toggle **Draw** mode (left-drag to draw, hold `Shift` for straight lines) |
| `[` / `]` | Decrease / increase brush thickness while drawing |
| `Ctrl+Z` | Undo last stroke (or restore after Clear) |
| `Ctrl+Shift+Z` / `Ctrl+Y` | Redo stroke |
| `R` | Adjust crop handles on the current frozen screenshot |
| `Arrow` / `Shift+Arrow` | Nudge selection by 1 px / 10 px while adjusting crop |
| `N` | Take a new region snip |
| `F` | Take a fullscreen snip |
| `Enter` | Confirm crop (while adjusting) / confirm Save as / save default folder |
| `Esc` | Close menu / Save as bar / cancel & dismiss |

### Optional Hyprland keybindings

Hotkey summons automatically inherit the options and default save folder saved from the bar menu:

```conf
# Instant region snip
bindd = SUPER SHIFT, S, Snippet region, exec, omarchy-shell shell summon io.github.yanntalhouarne.omarchy-snippet

# Fullscreen snip into preview
bindd = SUPER SHIFT ALT, S, Snippet fullscreen, exec, omarchy-shell shell summon io.github.yanntalhouarne.omarchy-snippet '{"mode":"fullscreen"}'

# 3-second delayed region snip
bindd = SUPER CTRL, S, Snippet delayed, exec, omarchy-shell shell summon io.github.yanntalhouarne.omarchy-snippet '{"mode":"region","delay":3}'
```

## Configuration

Every option can be toggled right from the bar icon's right-click menu (and the default save folder can be picked graphically from either the bar menu or the preview card). Settings are stored directly on the widget's inline entry in `~/.config/omarchy/shell.json`:

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `saveDir` | `string` | `""` | Custom directory for saved PNGs (`~/` supported). Empty uses `$OMARCHY_SCREENSHOT_DIR`, then `$(xdg-user-dir PICTURES)/Screenshots`, then `~/Pictures/Screenshots`. |
| `closeAfterCopy` | `boolean` | `false` | Automatically close the preview after copying. |
| `closeAfterSave` | `boolean` | `false` | Automatically close the preview after saving. |
| `includeCursor` | `boolean` | `false` | Include the mouse cursor in captures (`grim -c`). |
| `notifyOnAction` | `boolean` | `true` | Show a transient notification on copy or save. |

Example inline entry inside `bar.layout.right` in `~/.config/omarchy/shell.json`:

```json
{
  "id": "io.github.yanntalhouarne.omarchy-snippet",
  "saveDir": "~/Pictures/Screenshots",
  "closeAfterCopy": false,
  "closeAfterSave": false,
  "includeCursor": false,
  "notifyOnAction": true
}
```

## Development & Verification

```bash
omarchy plugin validate .
node tests/snippet_model_test.mjs
omarchy agent look plugin .
omarchy agent look plugin . --set snipActive=true
```

## Updating & Removal

```bash
# Update a git-managed install
omarchy plugin update io.github.yanntalhouarne.omarchy-snippet

# Disable without deleting
omarchy plugin disable io.github.yanntalhouarne.omarchy-snippet

# Uninstall completely
omarchy plugin remove io.github.yanntalhouarne.omarchy-snippet
```

## License

[MIT](LICENSE)
