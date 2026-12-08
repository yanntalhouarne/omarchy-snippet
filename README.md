# Omarchy Snippet

A Windows Snipping Tool–style screenshot plugin for `omarchy-shell`. Click the scissors icon in the top-right bar (or trigger it from a Hyprland keybinding), drag to select a region on a frozen screen capture, and **right-click the preview** to quickly **Copy**, **Save**, or **Save as…**.

![Omarchy Snippet preview](preview.png)

## Features

- **Bar widget** placed in the `right` section by default (supports horizontal, vertical, and transparent bars).
- **Instant frozen-screen region selection** with HiDPI-accurate native pixel cropping.
- **Classic preview card** with top toolbar (`New`, `Crop`, `Copy`, `Save`, `Save as`, `Close`) and a **right-click context menu** right on the image.
- **Adjust crop (`R`)** on the same frozen screenshot using 8 resize handles and drag-to-move, with right-click Copy/Save straight from the selection box.
- **Quick modes** via right-click on the bar icon: **Region snip**, **Fullscreen snip**, **3s delay**, and **5s delay**.
- **Inline Save As** with PNG filename and destination validation plus duplicate-file protection.
- **Theme, motion, RTL & i18n ready** — runs inside `omarchy-shell` (no second Quickshell process), respects `omarchy toggle animations`, follows live theme colors and fonts, and loads translations from `i18n/`.
- **Clean & private** — zero network requests, no install scripts, all temporary captures live in a `0700` temp directory deleted automatically on close.

## Dependencies

All dependencies are included in a standard Omarchy installation (`omarchy-base.packages`):

- `grim` — screen capture
- `imagemagick` (`magick`) — lossless native-resolution PNG cropping
- `wl-clipboard` (`wl-copy`) — copying PNG images to the Wayland clipboard
- `xdg-user-dir` *(optional)* — resolves your default `Pictures` folder when `OMARCHY_SCREENSHOT_DIR` is not set

## Installation

Install directly from Git with the Omarchy CLI:

```bash
omarchy plugin add https://github.com/yanntalhouarne/omarchy-snippet.git --enable --section right
```

Or validate and install from a local clone (copy without symlinks):

```bash
git clone https://github.com/yanntalhouarne/omarchy-snippet.git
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
| **Right-click** | Open the mode menu (Region, Fullscreen, Delay 3s, Delay 5s) |
| **Middle-click** | Start an immediate fullscreen snip |

### Preview & selection shortcuts

| Key | Action |
| --- | --- |
| **Right-click image** | Open context menu (Copy, Save, Save as…, Adjust crop, New, Fullscreen, Close) |
| `Ctrl+C` | Copy snippet PNG to clipboard |
| `Ctrl+S` | Quick save to your Screenshots folder |
| `Ctrl+Shift+S` | Open inline Save as… bar |
| `R` | Adjust crop handles on the current frozen screenshot |
| `N` | Take a new region snip |
| `F` | Take a fullscreen snip |
| `Enter` | Confirm crop (while adjusting) / confirm Save as |
| `Esc` | Close menu / Save as bar / cancel & dismiss |

### Optional Hyprland keybindings

Bind any shortcut in `~/.config/hypr/bindings.conf` using `omarchy-shell shell summon`:

```conf
# Instant region snip
bindd = SUPER SHIFT, S, Snippet region, exec, omarchy-shell shell summon io.github.yanntalhouarne.omarchy-snippet

# Fullscreen snip into preview
bindd = SUPER SHIFT ALT, S, Snippet fullscreen, exec, omarchy-shell shell summon io.github.yanntalhouarne.omarchy-snippet '{"mode":"fullscreen"}'

# 3-second delayed region snip
bindd = SUPER CTRL, S, Snippet delayed, exec, omarchy-shell shell summon io.github.yanntalhouarne.omarchy-snippet '{"mode":"region","delay":3}'
```

## Configuration

Optional per-widget settings in `~/.config/omarchy/shell.json` under your bar layout entry for `io.github.yanntalhouarne.omarchy-snippet`:

| Key | Type | Default | Description |
| --- | --- | --- | --- |
| `saveDir` | `string` | `""` | Custom directory for saved PNGs (`~/` supported). Empty uses `$OMARCHY_SCREENSHOT_DIR`, then `$(xdg-user-dir PICTURES)/Screenshots`, then `~/Pictures/Screenshots`. |
| `closeAfterCopy` | `boolean` | `false` | Automatically close the preview after copying. |
| `closeAfterSave` | `boolean` | `false` | Automatically close the preview after saving. |
| `includeCursor` | `boolean` | `false` | Include the mouse cursor in captures (`grim -c`). |
| `notifyOnAction` | `boolean` | `true` | Show a transient notification on copy or save. |

Example inline entry:

```json
{
  "id": "io.github.yanntalhouarne.omarchy-snippet",
  "settings": {
    "closeAfterCopy": false,
    "notifyOnAction": true,
    "saveDir": "~/Pictures/Screenshots"
  }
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
