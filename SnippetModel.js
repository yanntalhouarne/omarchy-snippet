.pragma library

var MAX_DELAY_SECONDS = 30
var MIN_SELECTION_PX = 4
var MAX_FILENAME_LENGTH = 180
var MAX_PATH_LENGTH = 1024
var MAX_DISPLAY_LENGTH = 240
var MAX_OUTPUT_NAME_LENGTH = 128
var MAX_STROKES = 500
var MAX_TOTAL_POINTS = 50000
var MIN_BRUSH_SIZE = 1
var MAX_BRUSH_SIZE = 32
var DEFAULT_BRUSH_COLOR = "#ef4444"
var DEFAULT_BRUSH_SIZE = 4
var MIN_POINT_DISTANCE = 1.5
var DRAW_SWATCHES = [
  "#ef4444",
  "#f97316",
  "#facc15",
  "#22c55e",
  "#06b6d4",
  "#3b82f6",
  "#f8fafc",
  "#111827"
]
var DRAW_SIZE_PRESETS = [2, 4, 8, 16]
var DRAW_TOOLS = ["pen", "arrow", "rect", "highlighter", "blur", "step", "text"]
var DEFAULT_DRAW_TOOL = "pen"
var MAX_TEXT_LENGTH = 160
var MAX_OCR_LENGTH = 65536
var MAX_HISTORY_ITEMS = 8
var HIGHLIGHTER_OPACITY = 0.36
var BEAUTIFY_PRESETS = [
  { id: "midnight", label: "Midnight", from: "#1e1e2e", to: "#313244", swatch: "#313244" },
  { id: "ocean",    label: "Ocean",    from: "#0f2027", to: "#2c5364", swatch: "#2c5364" },
  { id: "mauve",    label: "Mauve",    from: "#2b193d", to: "#5b3b8c", swatch: "#6d4c9f" },
  { id: "amber",    label: "Amber",    from: "#3a2314", to: "#8c4a27", swatch: "#b86b35" },
  { id: "forest",   label: "Forest",   from: "#14281d", to: "#2e5e4e", swatch: "#3c7a65" }
]
var DEFAULT_BEAUTIFY_PRESET = "midnight"

// Neutralize markup-shaped input before passing dynamic text to any shared
// Omarchy tooltip or notification sink whose internal Text format we cannot
// force to Text.PlainText.
function neutralizeMarkup(value, maxLength) {
  var limit = (typeof maxLength === "number" && maxLength > 0) ? Math.floor(maxLength) : MAX_DISPLAY_LENGTH
  var text = String(value === undefined || value === null ? "" : value)
  text = text.replace(/[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]/g, "")
  text = text.replace(/[\r\n\t]+/g, " ")
  text = text.replace(/&/g, "&amp;")
  text = text.replace(/</g, "&lt;")
  text = text.replace(/>/g, "&gt;")
  text = text.trim()
  if (text.length > limit) {
    text = text.slice(0, Math.max(1, limit - 1)) + "…"
  }
  return text
}

// Strip control characters and clamp length for Text.PlainText display sinks.
function sanitizePlainText(value, maxLength) {
  var limit = (typeof maxLength === "number" && maxLength > 0) ? Math.floor(maxLength) : MAX_DISPLAY_LENGTH
  var text = String(value === undefined || value === null ? "" : value)
  text = text.replace(/[\x00-\x1f\x7f]/g, "")
  text = text.trim()
  if (text.length > limit) {
    text = text.slice(0, Math.max(1, limit - 1)) + "…"
  }
  return text
}

// Validate a Wayland/Hyprland monitor output name (e.g. eDP-1, DP-2, HDMI-A-1).
function sanitizeOutputName(value) {
  var text = String(value === undefined || value === null ? "" : value).trim()
  if (!text || text.length > MAX_OUTPUT_NAME_LENGTH) return ""
  if (!/^[A-Za-z0-9._:-]+$/.test(text)) return ""
  if (text.charAt(0) === "-") return ""
  return text
}

// Safely parse and bound an incoming summon JSON payload.
function parsePayload(rawJson) {
  var parsed = null
  if (rawJson && typeof rawJson === "object") {
    parsed = rawJson
  } else {
    var raw = String(rawJson === undefined || rawJson === null ? "" : rawJson)
    if (raw.length > 0 && raw.length <= 8192) {
      try {
        var decoded = JSON.parse(raw)
        if (decoded && typeof decoded === "object" && !Array.isArray(decoded)) {
          parsed = decoded
        }
      } catch (e) {
        parsed = null
      }
    }
  }
  if (!parsed) parsed = {}

  var mode = "region"
  if (parsed.mode === "fullscreen") mode = "fullscreen"
  else if (parsed.mode === "window") mode = "window"
  else if (parsed.mode === "chooseFolder") mode = "chooseFolder"
  else if (parsed.mode === "reopen") mode = "reopen"
  var delayNum = Number(parsed.delay)
  var delay = isFinite(delayNum) && delayNum > 0
    ? Math.min(MAX_DELAY_SECONDS, Math.round(delayNum))
    : 0
  var screenName = sanitizeOutputName(parsed.screenName)
  var saveDir = typeof parsed.saveDir === "string" ? parsed.saveDir : ""
  var reopenPath = typeof parsed.reopenPath === "string" ? parsed.reopenPath : ""

  return {
    mode: mode,
    delay: delay,
    screenName: screenName,
    saveDir: sanitizeDirectoryPath(saveDir, ""),
    reopenPath: reopenPath,
    hasSaveDir: typeof parsed.saveDir === "string",
    closeAfterCopy: parsed.closeAfterCopy === true,
    hasCloseAfterCopy: typeof parsed.closeAfterCopy === "boolean",
    closeAfterSave: parsed.closeAfterSave === true,
    hasCloseAfterSave: typeof parsed.closeAfterSave === "boolean",
    includeCursor: parsed.includeCursor === true,
    hasIncludeCursor: typeof parsed.includeCursor === "boolean",
    windowSnap: parsed.windowSnap !== false,
    hasWindowSnap: typeof parsed.windowSnap === "boolean",
    beautifyDefault: parsed.beautifyDefault === true,
    hasBeautifyDefault: typeof parsed.beautifyDefault === "boolean",
    notifyOnAction: parsed.notifyOnAction !== false,
    hasNotifyOnAction: typeof parsed.notifyOnAction === "boolean"
  }
}

// Convert a local POSIX file path to a properly percent-encoded file:// URL.
function toFileUrl(filePath) {
  var raw = String(filePath === undefined || filePath === null ? "" : filePath)
  if (!raw || raw.charAt(0) !== "/") return ""
  var parts = raw.split("/")
  var encoded = []
  for (var i = 0; i < parts.length; i++) {
    encoded.push(encodeURIComponent(parts[i]))
  }
  return "file://" + encoded.join("/")
}

function clamp(value, minValue, maxValue) {
  var v = Number(value)
  if (!isFinite(v)) return minValue
  if (maxValue < minValue) return minValue
  if (v < minValue) return minValue
  if (v > maxValue) return maxValue
  return v
}

// Normalize a drag between two points into a clamped positive rectangle.
function normalizeRect(x1, y1, x2, y2, boundsW, boundsH) {
  var bw = Math.max(0, Number(boundsW) || 0)
  var bh = Math.max(0, Number(boundsH) || 0)
  var cx1 = clamp(x1, 0, bw)
  var cy1 = clamp(y1, 0, bh)
  var cx2 = clamp(x2, 0, bw)
  var cy2 = clamp(y2, 0, bh)
  var left = Math.min(cx1, cx2)
  var top = Math.min(cy1, cy2)
  var right = Math.max(cx1, cx2)
  var bottom = Math.max(cy1, cy2)
  return {
    x: left,
    y: top,
    width: Math.max(0, right - left),
    height: Math.max(0, bottom - top)
  }
}

function isUsableSelection(rect, minSize) {
  var threshold = (typeof minSize === "number" && minSize > 0) ? minSize : MIN_SELECTION_PX
  if (!rect) return false
  return Number(rect.width) >= threshold && Number(rect.height) >= threshold
}

// Resize or translate an existing selection rectangle via an 8-point handle or "move".
function adjustRect(startRect, handle, dx, dy, boundsW, boundsH, minSize) {
  var bw = Math.max(1, Number(boundsW) || 1)
  var bh = Math.max(1, Number(boundsH) || 1)
  var floor = Math.min(bw, bh, (typeof minSize === "number" && minSize > 0) ? minSize : MIN_SELECTION_PX)
  var sx = Number(startRect && startRect.x) || 0
  var sy = Number(startRect && startRect.y) || 0
  var sw = clamp(Number(startRect && startRect.width) || floor, floor, bw)
  var sh = clamp(Number(startRect && startRect.height) || floor, floor, bh)
  var deltaX = Number(dx) || 0
  var deltaY = Number(dy) || 0

  if (handle === "move") {
    return {
      x: clamp(sx + deltaX, 0, bw - sw),
      y: clamp(sy + deltaY, 0, bh - sh),
      width: sw,
      height: sh
    }
  }

  var left = sx
  var top = sy
  var right = sx + sw
  var bottom = sy + sh

  if (handle.indexOf("w") !== -1) {
    left = clamp(sx + deltaX, 0, right - floor)
  }
  if (handle.indexOf("e") !== -1) {
    right = clamp(sx + sw + deltaX, left + floor, bw)
  }
  if (handle.indexOf("n") !== -1) {
    top = clamp(sy + deltaY, 0, bottom - floor)
  }
  if (handle.indexOf("s") !== -1) {
    bottom = clamp(sy + sh + deltaY, top + floor, bh)
  }

  return {
    x: left,
    y: top,
    width: Math.max(floor, right - left),
    height: Math.max(floor, bottom - top)
  }
}

// Map a logical overlay selection rectangle to exact native image pixel bounds.
function logicalToPixelRect(rect, logicalW, logicalH, pixelW, pixelH) {
  var lw = Number(logicalW) || 0
  var lh = Number(logicalH) || 0
  var pw = Math.max(0, Math.round(Number(pixelW) || 0))
  var ph = Math.max(0, Math.round(Number(pixelH) || 0))
  if (lw <= 0 || lh <= 0 || pw <= 0 || ph <= 0 || !rect) {
    return { x: 0, y: 0, width: 0, height: 0 }
  }
  var scaleX = pw / lw
  var scaleY = ph / lh
  var rx = clamp(rect.x, 0, lw)
  var ry = clamp(rect.y, 0, lh)
  var rr = clamp(rect.x + rect.width, 0, lw)
  var rb = clamp(rect.y + rect.height, 0, lh)

  var x = Math.max(0, Math.min(pw - 1, Math.round(rx * scaleX)))
  var y = Math.max(0, Math.min(ph - 1, Math.round(ry * scaleY)))
  var right = Math.max(x + 1, Math.min(pw, Math.round(rr * scaleX)))
  var bottom = Math.max(y + 1, Math.min(ph, Math.round(rb * scaleY)))

  return {
    x: x,
    y: y,
    width: right - x,
    height: bottom - y
  }
}

// Build a strict ImageMagick crop geometry string (<W>x<H>+<X>+<Y>).
function magickCropGeometry(pixelRect) {
  if (!pixelRect) return ""
  var x = Math.round(Number(pixelRect.x) || 0)
  var y = Math.round(Number(pixelRect.y) || 0)
  var w = Math.round(Number(pixelRect.width) || 0)
  var h = Math.round(Number(pixelRect.height) || 0)
  if (x < 0 || y < 0 || w <= 0 || h <= 0) return ""
  return String(w) + "x" + String(h) + "+" + String(x) + "+" + String(y)
}

function isFullImageCrop(pixelRect, pixelW, pixelH) {
  if (!pixelRect) return false
  return pixelRect.x === 0
    && pixelRect.y === 0
    && pixelRect.width === Math.round(Number(pixelW) || 0)
    && pixelRect.height === Math.round(Number(pixelH) || 0)
}

// Clamp a context menu inside the viewport, flipping across the pointer if needed.
function clampMenuPosition(clickX, clickY, menuW, menuH, viewW, viewH, margin) {
  var pad = Math.max(0, Number(margin) || 8)
  var mw = Math.max(0, Number(menuW) || 0)
  var mh = Math.max(0, Number(menuH) || 0)
  var vw = Math.max(0, Number(viewW) || 0)
  var vh = Math.max(0, Number(viewH) || 0)
  var x = Number(clickX) || 0
  var y = Number(clickY) || 0

  if (x + mw + pad > vw) {
    x = x - mw
  }
  if (y + mh + pad > vh) {
    y = y - mh
  }

  return {
    x: Math.round(clamp(x, pad, Math.max(pad, vw - mw - pad))),
    y: Math.round(clamp(y, pad, Math.max(pad, vh - mh - pad)))
  }
}

// Compute comfortable preview card size around an image of (pixelW x pixelH).
function computePreviewCardSize(pixelW, pixelH, viewW, viewH, chromeW, chromeH, minW, minH) {
  var vw = Math.max(240, Number(viewW) || 1280)
  var vh = Math.max(200, Number(viewH) || 800)
  var cw = Math.max(0, Number(chromeW) || 0)
  var ch = Math.max(0, Number(chromeH) || 0)
  var maxCardW = Math.max(240, Math.round(vw * 0.86))
  var maxCardH = Math.max(200, Math.round(vh * 0.84))
  var floorW = Math.min(maxCardW, Math.max(240, Number(minW) || 480))
  var floorH = Math.min(maxCardH, Math.max(180, Number(minH) || 260))

  var maxImgW = Math.max(120, maxCardW - cw)
  var maxImgH = Math.max(100, maxCardH - ch)

  var iw = Math.max(1, Number(pixelW) || 1)
  var ih = Math.max(1, Number(pixelH) || 1)

  // Scale down large screenshots smoothly, and gently cap logical display size
  // so 1x screenshots appear natural while huge HiDPI shots fit comfortably.
  var fitScale = Math.min(1, maxImgW / iw, maxImgH / ih)
  var displayW = Math.round(iw * fitScale)
  var displayH = Math.round(ih * fitScale)

  return {
    width: Math.round(clamp(displayW + cw, floorW, maxCardW)),
    height: Math.round(clamp(displayH + ch, floorH, maxCardH))
  }
}

function pad2(n) {
  var v = Math.floor(Math.max(0, Number(n) || 0))
  return v < 10 ? "0" + String(v) : String(v)
}

function defaultFilename(date) {
  var d = date instanceof Date ? date : new Date()
  return "snippet-"
    + d.getFullYear() + "-"
    + pad2(d.getMonth() + 1) + "-"
    + pad2(d.getDate()) + "_"
    + pad2(d.getHours()) + "-"
    + pad2(d.getMinutes()) + "-"
    + pad2(d.getSeconds())
    + ".png"
}

// Validate a basename entered in the Save As input. Returns "" if invalid.
function sanitizeFilename(input) {
  var raw = String(input === undefined || input === null ? "" : input)
  if (/[\x00-\x1f\x7f]/.test(raw)) return ""
  var name = raw.trim()
  if (!name) return ""
  if (name.indexOf("/") !== -1 || name.indexOf("\\") !== -1) return ""
  if (name === "." || name === ".." || name.indexOf("..") !== -1) return ""
  if (name.charAt(0) === ".") return ""
  if (!/\.png$/i.test(name)) {
    name = name + ".png"
  }
  if (name.length > MAX_FILENAME_LENGTH) return ""
  if (name.toLowerCase() === ".png") return ""
  return name
}

// Expand leading "~" and validate an absolute POSIX directory path.
function sanitizeDirectoryPath(input, homeDir) {
  var raw = String(input === undefined || input === null ? "" : input)
  if (/[\x00-\x1f\x7f]/.test(raw)) return ""
  var dir = raw.trim()
  if (!dir) return ""
  var home = String(homeDir === undefined || homeDir === null ? "" : homeDir).replace(/\/+$/, "")
  if (dir === "~") {
    dir = home
  } else if (dir.indexOf("~/") === 0) {
    if (!home) return ""
    dir = home + dir.slice(1)
  }
  if (dir.charAt(0) !== "/") return ""
  var segments = dir.split("/")
  for (var i = 0; i < segments.length; i++) {
    if (segments[i] === "..") return ""
  }
  dir = dir.replace(/\/{2,}/g, "/")
  if (dir.length > 1) dir = dir.replace(/\/+$/, "")
  if (dir.length > MAX_PATH_LENGTH) return ""
  return dir
}

// Resolve screenshot save folder priority:
// explicit setting > OMARCHY_SCREENSHOT_DIR > xdgPicturesDir/Screenshots > home/Pictures/Screenshots.
function resolveDefaultSaveDir(configuredDir, envScreenshotDir, xdgPicturesDir, homeDir) {
  var home = sanitizeDirectoryPath(homeDir, "")
  var configured = sanitizeDirectoryPath(configuredDir, home)
  if (configured) return configured
  var envDir = sanitizeDirectoryPath(envScreenshotDir, home)
  if (envDir) return envDir
  var pics = sanitizeDirectoryPath(xdgPicturesDir, home)
  if (pics) return pics + "/Screenshots"
  if (home) return home + "/Pictures/Screenshots"
  return ""
}

// Shorten a path with "~/" for compact plain-text status display.
function displayPath(path, homeDir) {
  var clean = sanitizePlainText(path, MAX_PATH_LENGTH)
  var home = String(homeDir === undefined || homeDir === null ? "" : homeDir).replace(/\/+$/, "")
  if (home && clean === home) return "~"
  if (home && clean.indexOf(home + "/") === 0) return "~" + clean.slice(home.length)
  return clean
}

function basename(path) {
  var clean = String(path === undefined || path === null ? "" : path).replace(/\/+$/, "")
  if (!clean) return ""
  var idx = clean.lastIndexOf("/")
  return idx === -1 ? clean : clean.slice(idx + 1)
}

// Validate a new single subfolder name entered in the inline FolderPicker.
function sanitizeFolderName(input) {
  var raw = String(input === undefined || input === null ? "" : input)
  if (/[\x00-\x1f\x7f]/.test(raw)) return ""
  var name = raw.trim()
  if (!name || name.length > 120) return ""
  if (name.indexOf("/") !== -1 || name.indexOf("\\") !== -1) return ""
  if (name === "." || name === ".." || name.indexOf("..") !== -1) return ""
  if (name.charAt(0) === ".") return ""
  return name
}

function parentDirectory(dirPath) {
  var clean = sanitizeDirectoryPath(dirPath, "")
  if (!clean || clean === "/") return "/"
  var idx = clean.lastIndexOf("/")
  return idx <= 0 ? "/" : clean.slice(0, idx)
}

function joinPath(dirPath, childName) {
  var base = sanitizeDirectoryPath(dirPath, "")
  if (!base || !childName) return ""
  return (base === "/" ? "" : base) + "/" + childName
}

// Build clickable breadcrumb segments for the folder browser, collapsing very
// deep paths to keep the trail on a single calm row.
function pathBreadcrumbs(dirPath, homeDir) {
  var clean = sanitizeDirectoryPath(dirPath, homeDir)
  if (!clean) return []
  var home = sanitizeDirectoryPath(homeDir, "")
  var crumbs = []

  if (home && (clean === home || clean.indexOf(home + "/") === 0)) {
    crumbs.push({ label: "~", path: home, clickable: true })
    var rest = clean.slice(home.length).replace(/^\/+/, "")
    if (rest) {
      var parts = rest.split("/")
      var acc = home
      for (var i = 0; i < parts.length; i++) {
        if (!parts[i]) continue
        acc = acc + "/" + parts[i]
        crumbs.push({ label: sanitizePlainText(parts[i], 36), path: acc, clickable: true })
      }
    }
  } else {
    crumbs.push({ label: "/", path: "/", clickable: true })
    var rootParts = clean.replace(/^\/+/, "").split("/")
    var rootAcc = ""
    for (var j = 0; j < rootParts.length; j++) {
      if (!rootParts[j]) continue
      rootAcc = rootAcc + "/" + rootParts[j]
      crumbs.push({ label: sanitizePlainText(rootParts[j], 36), path: rootAcc, clickable: true })
    }
  }

  if (crumbs.length > 5) {
    return [
      crumbs[0],
      { label: "…", path: "", clickable: false },
      crumbs[crumbs.length - 3],
      crumbs[crumbs.length - 2],
      crumbs[crumbs.length - 1]
    ]
  }
  return crumbs
}

// Build deduplicated one-click destination chips for FolderPicker.
// Omarchy often leaves XDG_DESKTOP_DIR equal to $HOME; deduplication collapses it.
function buildQuickPlaces(defaultSaveDir, xdgDirs, homeDir, labels) {
  var home = sanitizeDirectoryPath(homeDir, "")
  var xdg = xdgDirs && typeof xdgDirs === "object" ? xdgDirs : {}
  var lbl = labels && typeof labels === "object" ? labels : {}

  var pics = sanitizeDirectoryPath(xdg.pictures || "", home) || (home ? home + "/Pictures" : "")
  var defaultShots = sanitizeDirectoryPath(defaultSaveDir || "", home) || (pics ? pics + "/Screenshots" : "")
  var candidates = [
    { id: "screenshots", icon: "󰥶", label: lbl.screenshots || "Screenshots", path: defaultShots },
    { id: "pictures",    icon: "󰋯", label: lbl.pictures || "Pictures",       path: pics },
    { id: "downloads",   icon: "󰇚", label: lbl.downloads || "Downloads",     path: sanitizeDirectoryPath(xdg.downloads || "", home) },
    { id: "documents",   icon: "󰧮", label: lbl.documents || "Documents",     path: sanitizeDirectoryPath(xdg.documents || "", home) },
    { id: "desktop",     icon: "󰇄", label: lbl.desktop || "Desktop",         path: sanitizeDirectoryPath(xdg.desktop || "", home) },
    { id: "home",        icon: "󰚡", label: lbl.home || "Home",               path: home }
  ]

  var seen = Object.create(null)
  var out = []
  for (var i = 0; i < candidates.length; i++) {
    var c = candidates[i]
    if (!c.path || seen[c.path]) continue
    // If Desktop resolves to $HOME, prefer showing Home instead of Desktop.
    if (c.id === "desktop" && home && c.path === home) continue
    seen[c.path] = true
    out.push(c)
  }
  return out
}

// Read this plugin's inline bar layout settings from shell.barConfig so hotkey
// summons inherit preferences configured from the bar menu or folder picker.
function extractEntrySettings(barConfig, pluginId) {
  if (!barConfig || typeof barConfig !== "object" || !pluginId) return {}
  var layout = barConfig.layout
  if (!layout || typeof layout !== "object") return {}
  var sections = ["left", "centerBegin", "center", "centerEnd", "tray", "right"]
  for (var s = 0; s < sections.length; s++) {
    var arr = layout[sections[s]]
    if (!Array.isArray(arr)) continue
    for (var i = 0; i < arr.length; i++) {
      var entry = arr[i]
      if (!entry || typeof entry !== "object") continue
      if (String(entry.id || "") === pluginId) {
        var copy = {}
        for (var k in entry) {
          if (k !== "id" && k !== "__proto__" && k !== "constructor" && k !== "prototype") {
            copy[k] = entry[k]
          }
        }
        return copy
      }
    }
  }
  return {}
}

// Produce a clean inline settings payload for shell.updateEntryInline.
function mergeInlineSettings(existing, patch) {
  var next = {}
  if (existing && typeof existing === "object") {
    for (var k in existing) {
      if (k !== "id" && k !== "__proto__" && k !== "constructor" && k !== "prototype") {
        next[k] = existing[k]
      }
    }
  }
  if (patch && typeof patch === "object") {
    for (var pk in patch) {
      if (pk === "id" || pk === "__proto__" || pk === "constructor" || pk === "prototype") continue
      if (patch[pk] === undefined) delete next[pk]
      else next[pk] = patch[pk]
    }
  }
  return next
}

// ------------------------------------------------------------------ annotations

function sanitizeHexColor(value, fallback) {
  var fb = (typeof fallback === "string" && /^#[0-9A-Fa-f]{6}$/.test(fallback))
    ? fallback.toLowerCase()
    : DEFAULT_BRUSH_COLOR
  var raw = String(value === undefined || value === null ? "" : value).trim()
  if (/^[0-9A-Fa-f]{6}$/.test(raw)) raw = "#" + raw
  if (/^#([0-9A-Fa-f]{3})$/.test(raw)) {
    var s = raw.slice(1)
    return ("#" + s.charAt(0) + s.charAt(0) + s.charAt(1) + s.charAt(1) + s.charAt(2) + s.charAt(2)).toLowerCase()
  }
  if (/^#[0-9A-Fa-f]{6}$/.test(raw)) return raw.toLowerCase()
  return fb
}

function isValidHexColorInput(value) {
  var raw = String(value === undefined || value === null ? "" : value).trim()
  return /^#?([0-9A-Fa-f]{3}|[0-9A-Fa-f]{6})$/.test(raw)
}

function clampBrushSize(value) {
  var n = Number(value)
  if (!isFinite(n)) return DEFAULT_BRUSH_SIZE
  return Math.round(clamp(n, MIN_BRUSH_SIZE, MAX_BRUSH_SIZE))
}

function formatCoord(value) {
  var n = clamp(value, -10000, 30000)
  return String(Math.round(n * 10) / 10)
}

// Map a logical point inside the painted preview image rect to full capture-image
// native pixel coordinates so drawings stay anchored if the user re-crops.
function paintedToImagePoint(localX, localY, paintedW, paintedH, cropX, cropY, cropW, cropH) {
  var pw = Number(paintedW) || 0
  var ph = Number(paintedH) || 0
  var cw = Number(cropW) || 0
  var ch = Number(cropH) || 0
  if (pw <= 0 || ph <= 0 || cw <= 0 || ch <= 0) return { x: 0, y: 0 }
  var u = clamp(localX, 0, pw) / pw
  var v = clamp(localY, 0, ph) / ph
  return {
    x: (Number(cropX) || 0) + u * cw,
    y: (Number(cropY) || 0) + v * ch
  }
}

// Decide whether a new point is far enough from the previous point to keep
// freehand paths smooth without storing redundant sub-pixel samples.
function shouldAppendPoint(prevPoint, nextPoint, minDist) {
  if (!prevPoint) return true
  if (!nextPoint) return false
  var floor = (typeof minDist === "number" && minDist > 0) ? minDist : MIN_POINT_DISTANCE
  var dx = (Number(nextPoint.x) || 0) - (Number(prevPoint.x) || 0)
  var dy = (Number(nextPoint.y) || 0) - (Number(prevPoint.y) || 0)
  return (dx * dx + dy * dy) >= (floor * floor)
}

function countStrokePoints(strokes) {
  if (!Array.isArray(strokes)) return 0
  var total = 0
  for (var i = 0; i < strokes.length; i++) {
    var st = strokes[i]
    if (st && Array.isArray(st.points)) total += st.points.length
  }
  return total
}

function sanitizeDrawTool(value) {
  var raw = String(value === undefined || value === null ? "" : value).trim().toLowerCase()
  for (var i = 0; i < DRAW_TOOLS.length; i++) {
    if (DRAW_TOOLS[i] === raw) return raw
  }
  return DEFAULT_DRAW_TOOL
}

function sanitizeBeautifyPreset(value) {
  var raw = String(value === undefined || value === null ? "" : value).trim().toLowerCase()
  for (var i = 0; i < BEAUTIFY_PRESETS.length; i++) {
    if (BEAUTIFY_PRESETS[i].id === raw) return raw
  }
  return DEFAULT_BEAUTIFY_PRESET
}

function findBeautifyPreset(presetId) {
  var id = sanitizeBeautifyPreset(presetId)
  for (var i = 0; i < BEAUTIFY_PRESETS.length; i++) {
    if (BEAUTIFY_PRESETS[i].id === id) return BEAUTIFY_PRESETS[i]
  }
  return BEAUTIFY_PRESETS[0]
}

function sanitizeAnnotationText(value) {
  if (value === undefined || value === null) return ""
  var s = String(value).replace(/[\x00-\x1f\x7f]/g, " ").trim()
  if (s.length > MAX_TEXT_LENGTH) s = s.slice(0, MAX_TEXT_LENGTH)
  return s
}

// Escape literal annotation text for ImageMagick `-annotate` inside `-script -`
// stdin streams so `%` format escapes and leading `@file` references render literally.
function escapeMagickAnnotateText(value) {
  var clean = sanitizeAnnotationText(value)
  if (!clean) return ""
  clean = clean.replace(/\\/g, "\\\\").replace(/%/g, "%%")
  if (clean.charAt(0) === "@") clean = "\\" + clean
  return clean
}

// Quote a single token for an ImageMagick 7 `-script -` stdin stream so
// user-entered annotation text never appears in process arguments (/proc/pid/cmdline).
function quoteMagickScriptToken(token) {
  var s = String(token === undefined || token === null ? "" : token)
    .replace(/[\x00-\x1f\x7f]/g, " ")
  if (s === "(" || s === ")") return s
  return '"' + s.replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"'
}

function pickBadgeTextColor(hexColor) {
  var hex = sanitizeHexColor(hexColor, DEFAULT_BRUSH_COLOR)
  var r = parseInt(hex.slice(1, 3), 16) / 255
  var g = parseInt(hex.slice(3, 5), 16) / 255
  var b = parseInt(hex.slice(5, 7), 16) / 255
  var lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
  return lum > 0.56 ? "#111827" : "#ffffff"
}

function computeArrowHead(x0, y0, x1, y1, strokeWidth) {
  var dx = x1 - x0
  var dy = y1 - y0
  var len = Math.sqrt(dx * dx + dy * dy)
  if (len < 1) return null
  var ux = dx / len
  var uy = dy / len
  var headLen = clamp(Math.max(12, strokeWidth * 3.8), 10, Math.max(10, len * 0.55))
  var headHalfW = headLen * 0.56
  var baseX = x1 - ux * headLen
  var baseY = y1 - uy * headLen
  var px = -uy * headHalfW
  var py = ux * headHalfW
  return {
    tipX: x1,
    tipY: y1,
    leftX: baseX + px,
    leftY: baseY + py,
    rightX: baseX - px,
    rightY: baseY - py,
    shaftEndX: x1 - ux * (headLen * 0.72),
    shaftEndY: y1 - uy * (headLen * 0.72)
  }
}

function nextStepNumber(strokes) {
  if (!Array.isArray(strokes)) return 1
  var maxN = 0
  for (var i = 0; i < strokes.length; i++) {
    var st = strokes[i]
    if (st && st.tool === "step") {
      var n = Math.floor(Number(st.stepNumber) || 0)
      if (n > maxN) maxN = n
    }
  }
  return Math.min(99, maxN + 1)
}

function cloneStrokes(strokes) {
  if (!Array.isArray(strokes)) return []
  var out = []
  for (var i = 0; i < strokes.length; i++) {
    var st = strokes[i]
    if (!st || !Array.isArray(st.points) || st.points.length === 0) continue
    var pts = []
    for (var j = 0; j < st.points.length; j++) {
      pts.push({ x: Number(st.points[j].x) || 0, y: Number(st.points[j].y) || 0 })
    }
    var item = {
      tool: sanitizeDrawTool(st.tool || "pen"),
      color: sanitizeHexColor(st.color, DEFAULT_BRUSH_COLOR),
      width: clamp(Number(st.width) || DEFAULT_BRUSH_SIZE, 0.5, 256),
      straight: st.straight === true,
      points: pts
    }
    if (item.tool === "step") {
      item.stepNumber = Math.max(1, Math.min(99, Math.floor(Number(st.stepNumber) || 1)))
    }
    if (item.tool === "text") {
      item.text = sanitizeAnnotationText(st.text)
    }
    out.push(item)
  }
  return out
}

// Extract strictly-clamped redaction rectangles for ImageMagick destructive pixelation.
function collectBlurRegions(strokes, cropX, cropY, cropW, cropH) {
  var regions = []
  if (!Array.isArray(strokes) || strokes.length === 0) return regions
  var ox = Number(cropX) || 0
  var oy = Number(cropY) || 0
  var cw = Math.max(1, Math.round(Number(cropW) || 0))
  var ch = Math.max(1, Math.round(Number(cropH) || 0))
  var limit = Math.min(strokes.length, MAX_STROKES)
  for (var i = 0; i < limit; i++) {
    var st = strokes[i]
    if (!st || st.tool !== "blur" || !Array.isArray(st.points) || st.points.length < 2) continue
    var p0 = st.points[0]
    var p1 = st.points[st.points.length - 1]
    var x1 = Math.max(0, Math.floor(Math.min(p0.x, p1.x) - ox))
    var y1 = Math.max(0, Math.floor(Math.min(p0.y, p1.y) - oy))
    var x2 = Math.min(cw, Math.ceil(Math.max(p0.x, p1.x) - ox))
    var y2 = Math.min(ch, Math.ceil(Math.max(p0.y, p1.y) - oy))
    var rw = x2 - x1
    var rh = y2 - y1
    if (rw < 4 || rh < 4) continue
    var blockPx = Math.max(8, Math.min(36, Math.round((Number(st.width) || 8) * 1.8)))
    var downW = Math.max(1, Math.round(rw / blockPx))
    var downH = Math.max(1, Math.round(rh / blockPx))
    regions.push({ x: x1, y: y1, width: rw, height: rh, downW: downW, downH: downH })
  }
  return regions
}

// Collect step badge numerals and text callouts rendered safely via `-annotate`
// inside an ImageMagick `-script -` stdin stream (never exposed in process argv).
function collectTextAnnotations(strokes, cropX, cropY, cropW, cropH) {
  var out = []
  if (!Array.isArray(strokes) || strokes.length === 0) return out
  var ox = Number(cropX) || 0
  var oy = Number(cropY) || 0
  var cw = Math.max(1, Number(cropW) || 1)
  var ch = Math.max(1, Number(cropH) || 1)
  var limit = Math.min(strokes.length, MAX_STROKES)
  for (var i = 0; i < limit; i++) {
    var st = strokes[i]
    if (!st || !Array.isArray(st.points) || st.points.length === 0) continue
    var tool = sanitizeDrawTool(st.tool || "pen")
    var px = (Number(st.points[0].x) || 0) - ox
    var py = (Number(st.points[0].y) || 0) - oy
    var w = clamp(Number(st.width) || DEFAULT_BRUSH_SIZE, 1, 256)
    if (tool === "step") {
      var r = clamp(Math.max(14, w * 2.6), 12, 56)
      if (px < -r || py < -r || px > cw + r || py > ch + r) continue
      var num = String(Math.max(1, Math.min(99, Math.floor(Number(st.stepNumber) || 1))))
      var badgeColor = sanitizeHexColor(st.color, DEFAULT_BRUSH_COLOR)
      out.push({
        kind: "step",
        x: Math.round(px),
        y: Math.round(py),
        radius: r,
        text: num,
        escapedText: num,
        color: pickBadgeTextColor(badgeColor),
        haloColor: "",
        fontSize: Math.max(12, Math.round(r * 1.12))
      })
    } else if (tool === "text") {
      var escaped = escapeMagickAnnotateText(st.text)
      if (!escaped) continue
      if (px < -200 || py < -120 || px > cw + 200 || py > ch + 120) continue
      var color = sanitizeHexColor(st.color, DEFAULT_BRUSH_COLOR)
      var fontSize = Math.round(clamp(Math.max(16, w * 3.4), 14, 96))
      var halo = pickBadgeTextColor(color) === "#111827" ? "#0b0d12" : "#f8fafc"
      out.push({
        kind: "text",
        x: Math.round(px),
        y: Math.round(py),
        text: sanitizeAnnotationText(st.text),
        escapedText: escaped,
        color: color,
        haloColor: halo,
        fontSize: fontSize
      })
    }
  }
  return out
}

// Build strict, numeric-only ImageMagick MVG drawing commands relative to the
// cropped output image (cropX, cropY). Uses the exact same geometry and
// midpoint quadratic Bezier smoothing as AnnotationPainter.js.
function buildMagickMvg(strokes, cropX, cropY, cropW, cropH) {
  if (!Array.isArray(strokes) || strokes.length === 0) return ""
  var ox = Number(cropX) || 0
  var oy = Number(cropY) || 0
  var cw = Math.max(1, Number(cropW) || 1)
  var ch = Math.max(1, Number(cropH) || 1)

  var lines = [
    "stroke-antialias 1",
    "stroke-linecap round",
    "stroke-linejoin round",
    "stroke-opacity 1"
  ]

  var rendered = 0
  var limit = Math.min(strokes.length, MAX_STROKES)
  for (var i = 0; i < limit; i++) {
    var st = strokes[i]
    if (!st || !Array.isArray(st.points) || st.points.length === 0) continue
    var tool = sanitizeDrawTool(st.tool || "pen")
    if (tool === "blur" || tool === "text") continue
    var color = sanitizeHexColor(st.color, "")
    if (!/^#[0-9a-f]{6}$/.test(color)) continue
    var w = clamp(Number(st.width) || DEFAULT_BRUSH_SIZE, 1, 256)
    var pts = st.points

    // Quick bounding-box reject against the visible crop (+ stroke pad)
    var pad = (tool === "highlighter" ? w * 3.2 : (tool === "step" ? Math.max(16, w * 2.8) : w * 4)) + 4
    var minX = Infinity
    var minY = Infinity
    var maxX = -Infinity
    var maxY = -Infinity
    for (var b = 0; b < pts.length; b++) {
      var bx = (Number(pts[b].x) || 0) - ox
      var by = (Number(pts[b].y) || 0) - oy
      if (bx < minX) minX = bx
      if (by < minY) minY = by
      if (bx > maxX) maxX = bx
      if (by > maxY) maxY = by
    }
    if (maxX < -pad || maxY < -pad || minX > cw + pad || minY > ch + pad) continue

    var p0x = (Number(pts[0].x) || 0) - ox
    var p0y = (Number(pts[0].y) || 0) - oy

    if (tool === "step") {
      var sr = clamp(Math.max(14, w * 2.6), 12, 56)
      var ring = pickBadgeTextColor(color) === "#111827" ? "#111827" : "#ffffff"
      lines.push("fill-opacity 1")
      lines.push("stroke-opacity 0.92")
      lines.push("fill " + color)
      lines.push("stroke " + ring)
      lines.push("stroke-width " + formatCoord(Math.max(2, sr * 0.12)))
      lines.push("circle " + formatCoord(p0x) + "," + formatCoord(p0y) + " "
        + formatCoord(p0x + sr) + "," + formatCoord(p0y))
      lines.push("stroke-opacity 1")
      rendered += 1
      continue
    }

    if (tool === "rect") {
      if (pts.length < 2) continue
      var rp = pts[pts.length - 1]
      var rx1 = Math.min(p0x, (Number(rp.x) || 0) - ox)
      var ry1 = Math.min(p0y, (Number(rp.y) || 0) - oy)
      var rx2 = Math.max(p0x, (Number(rp.x) || 0) - ox)
      var ry2 = Math.max(p0y, (Number(rp.y) || 0) - oy)
      if (rx2 - rx1 < 1 && ry2 - ry1 < 1) continue
      var cr = Math.min(8, Math.min(rx2 - rx1, ry2 - ry1) * 0.15)
      lines.push("stroke-opacity 1")
      lines.push("fill none")
      lines.push("stroke " + color)
      lines.push("stroke-width " + formatCoord(w))
      lines.push("roundrectangle " + formatCoord(rx1) + "," + formatCoord(ry1) + " "
        + formatCoord(rx2) + "," + formatCoord(ry2) + " "
        + formatCoord(cr) + "," + formatCoord(cr))
      rendered += 1
      continue
    }

    if (tool === "arrow") {
      if (pts.length < 2) continue
      var ap = pts[pts.length - 1]
      var ax1 = (Number(ap.x) || 0) - ox
      var ay1 = (Number(ap.y) || 0) - oy
      var head = computeArrowHead(p0x, p0y, ax1, ay1, w)
      if (!head) continue
      lines.push("stroke-opacity 1")
      lines.push("fill-opacity 1")
      lines.push("fill none")
      lines.push("stroke " + color)
      lines.push("stroke-width " + formatCoord(w))
      lines.push("line " + formatCoord(p0x) + "," + formatCoord(p0y) + " "
        + formatCoord(head.shaftEndX) + "," + formatCoord(head.shaftEndY))
      lines.push("stroke none")
      lines.push("fill " + color)
      lines.push("polygon " + formatCoord(head.tipX) + "," + formatCoord(head.tipY) + " "
        + formatCoord(head.leftX) + "," + formatCoord(head.leftY) + " "
        + formatCoord(head.rightX) + "," + formatCoord(head.rightY))
      rendered += 1
      continue
    }

    // "pen" or "highlighter"
    var effW = tool === "highlighter" ? clamp(w * 3.2, 6, 128) : w
    var opacityStr = tool === "highlighter" ? String(HIGHLIGHTER_OPACITY) : "1"

    if (pts.length === 1) {
      var r = Math.max(0.5, effW / 2)
      lines.push("fill-opacity " + opacityStr)
      lines.push("stroke none")
      lines.push("fill " + color)
      lines.push("circle " + formatCoord(p0x) + "," + formatCoord(p0y) + " "
        + formatCoord(p0x + r) + "," + formatCoord(p0y))
      lines.push("fill-opacity 1")
      rendered += 1
      continue
    }

    var pathParts = ["M " + formatCoord(p0x) + "," + formatCoord(p0y)]
    if (pts.length === 2 || st.straight === true) {
      var last = pts[pts.length - 1]
      var lx = (Number(last.x) || 0) - ox
      var ly = (Number(last.y) || 0) - oy
      pathParts.push("L " + formatCoord(lx) + "," + formatCoord(ly))
    } else {
      for (var k = 1; k < pts.length - 1; k++) {
        var cx = (Number(pts[k].x) || 0) - ox
        var cy = (Number(pts[k].y) || 0) - oy
        var nx = (Number(pts[k + 1].x) || 0) - ox
        var ny = (Number(pts[k + 1].y) || 0) - oy
        var mx = (cx + nx) / 2
        var my = (cy + ny) / 2
        pathParts.push("Q " + formatCoord(cx) + "," + formatCoord(cy) + " "
          + formatCoord(mx) + "," + formatCoord(my))
      }
      var end = pts[pts.length - 1]
      pathParts.push("L " + formatCoord((Number(end.x) || 0) - ox) + ","
        + formatCoord((Number(end.y) || 0) - oy))
    }

    if (tool === "highlighter") lines.push("stroke-opacity " + opacityStr)
    lines.push("fill none")
    lines.push("stroke " + color)
    lines.push("stroke-width " + formatCoord(effW))
    lines.push("path '" + pathParts.join(" ") + "'")
    if (tool === "highlighter") lines.push("stroke-opacity 1")
    rendered += 1
  }

  return rendered > 0 ? lines.join("\n") + "\n" : ""
}

// Assemble an ImageMagick 7 `-script -` stdin script (crop + pixelate redact +
// MVG vector markup + escaped `-annotate` text/step badges + optional beautify card).
// Streaming the script over stdin ensures user-entered text annotations never appear
// in process arguments (`/proc/<pid>/cmdline`).
function buildMagickExportScript(capturePath, outPath, opts) {
  var o = opts || {}
  var cw = Math.max(1, Math.round(Number(o.cropW) || 1))
  var ch = Math.max(1, Math.round(Number(o.cropH) || 1))
  var tokens = ["png:" + String(capturePath || "")]

  if (!o.fullCrop && o.geom) {
    tokens.push("-crop", String(o.geom), "+repage")
  }

  // 1. Destructive pixelation for redaction boxes (applied BEFORE vector markup).
  // Use clone/crop/resize/composite instead of -region ... -resize, because
  // ImageMagick 7 shrinks the full canvas to the resized region geometry.
  var blurs = Array.isArray(o.blurRegions) ? o.blurRegions : []
  for (var b = 0; b < blurs.length; b++) {
    var br = blurs[b]
    if (!br) continue
    tokens.push(
      "(", "+clone",
      "-crop", br.width + "x" + br.height + "+" + br.x + "+" + br.y, "+repage",
      "-filter", "Point",
      "-resize", br.downW + "x" + br.downH + "!",
      "-resize", br.width + "x" + br.height + "!",
      ")",
      "-gravity", "NorthWest",
      "-geometry", "+" + br.x + "+" + br.y,
      "-compose", "Copy", "-composite",
      "-geometry", "+0+0",
      "-compose", "Over"
    )
  }

  // 2. Vector markup via numeric-only MVG file
  if (o.mvgPath) {
    tokens.push("-draw", "@" + String(o.mvgPath))
  }

  // 3. Text & step badge numerals serialized safely inside stdin script tokens
  var texts = Array.isArray(o.textAnnotations) ? o.textAnnotations : []
  var fontArg = (typeof o.fontPath === "string" && o.fontPath.length > 0 && o.fontPath.charAt(0) === "/")
    ? o.fontPath
    : "Adwaita-Sans-Bold"
  for (var t = 0; t < texts.length; t++) {
    var ta = texts[t]
    if (!ta || !ta.escapedText) continue
    tokens.push("-font", fontArg, "-pointsize", String(ta.fontSize))
    if (ta.kind === "step") {
      // Center badge numeral inside circle using Center gravity offset from image center
      var offX = Math.round(ta.x - cw / 2)
      var offY = Math.round(ta.y - ch / 2)
      var signX = offX >= 0 ? ("+" + offX) : String(offX)
      var signY = offY >= 0 ? ("+" + offY) : String(offY)
      tokens.push("-gravity", "Center", "-stroke", "none", "-fill", ta.color,
        "-annotate", signX + signY, ta.escapedText)
    } else {
      var tx = Math.round(ta.x)
      var ty = Math.round(ta.y)
      var sx = tx >= 0 ? ("+" + tx) : String(tx)
      var sy = ty >= 0 ? ("+" + ty) : String(ty)
      var haloW = Math.max(2, Math.round(ta.fontSize * 0.14))
      tokens.push("-gravity", "NorthWest",
        "-stroke", ta.haloColor || "#0b0d12", "-strokewidth", String(haloW),
        "-fill", ta.haloColor || "#0b0d12",
        "-annotate", sx + sy, ta.escapedText,
        "-stroke", "none", "-fill", ta.color,
        "-annotate", sx + sy, ta.escapedText)
    }
  }
  if (texts.length > 0) {
    tokens.push("-gravity", "NorthWest", "-stroke", "none")
  }

  // 4. Optional Beautify presentation card (rounded corners + drop shadow + gradient backdrop)
  if (o.beautify === true) {
    var preset = findBeautifyPreset(o.beautifyPreset)
    var pad = Math.round(clamp(Math.min(cw, ch) * 0.08, 32, 96))
    var radius = Math.round(clamp(Math.min(cw, ch) * 0.025, 10, 22))
    var canvasW = cw + pad * 2
    var canvasH = ch + pad * 2
    var cornerDraw = "fill black polygon 0,0 0," + radius + " " + radius + ",0 "
      + "fill white circle " + radius + "," + radius + " " + radius + ",0"
    tokens.push(
      "-alpha", "set",
      "(", "+clone", "-alpha", "extract", "-draw", cornerDraw,
      "(", "+clone", "-flip", ")", "-compose", "Multiply", "-composite",
      "(", "+clone", "-flop", ")", "-compose", "Multiply", "-composite",
      ")", "-alpha", "off", "-compose", "CopyOpacity", "-composite",
      "(", "+clone", "-background", "black", "-shadow", "48x22+0+12", ")",
      "+swap", "-background", "none", "-layers", "merge", "+repage",
      "(", "-size", canvasW + "x" + canvasH, "gradient:" + preset.from + "-" + preset.to, ")",
      "+swap", "-gravity", "center", "-compose", "over", "-composite"
    )
  }

  tokens.push("-depth", "8", "-write", "png:" + String(outPath || ""), "-exit")
  var quoted = []
  for (var i = 0; i < tokens.length; i++) {
    quoted.push(quoteMagickScriptToken(tokens[i]))
  }
  return quoted.join("\n") + "\n"
}

// ------------------------------------------------------------------ Hyprland window snap

function parseHyprlandWindows(clientsJson, monitorsJson, outputName) {
  var clients = null
  var monitors = null
  try {
    clients = typeof clientsJson === "string" ? JSON.parse(clientsJson) : clientsJson
    monitors = typeof monitorsJson === "string" ? JSON.parse(monitorsJson) : monitorsJson
  } catch (e) {
    return []
  }
  if (!Array.isArray(clients) || !Array.isArray(monitors)) return []

  var mon = null
  for (var i = 0; i < monitors.length; i++) {
    if (monitors[i] && monitors[i].name === outputName) {
      mon = monitors[i]
      break
    }
  }
  if (!mon && monitors.length > 0) mon = monitors[0]
  if (!mon) return []

  var scale = (Number(mon.scale) > 0) ? Number(mon.scale) : 1
  var monX = Number(mon.x) || 0
  var monY = Number(mon.y) || 0
  var monW = Math.round((Number(mon.width) || 0) / scale)
  var monH = Math.round((Number(mon.height) || 0) / scale)
  if (monW <= 0 || monH <= 0) return []

  var activeWsName = mon.activeWorkspace ? String(mon.activeWorkspace.name || "") : ""
  var activeWsId = (mon.activeWorkspace && mon.activeWorkspace.id !== undefined) ? mon.activeWorkspace.id : null
  var specialWsName = (mon.specialWorkspace && mon.specialWorkspace.name) ? String(mon.specialWorkspace.name) : ""

  var out = []
  for (var j = 0; j < clients.length; j++) {
    var c = clients[j]
    if (!c || c.mapped === false || c.hidden === true) continue
    if (!Array.isArray(c.at) || !Array.isArray(c.size)) continue
    var ws = c.workspace || {}
    var wsName = String(ws.name || "")
    var onActive = false
    if (specialWsName && wsName === specialWsName) onActive = true
    else if (activeWsName && wsName === activeWsName) onActive = true
    else if (activeWsId !== null && ws.id === activeWsId) onActive = true
    if (!onActive) continue
    if (c.monitor !== undefined && mon.id !== undefined && c.monitor !== mon.id) continue

    var lx = Math.max(0, (Number(c.at[0]) || 0) - monX)
    var ly = Math.max(0, (Number(c.at[1]) || 0) - monY)
    var rx = Math.min(monW, (Number(c.at[0]) || 0) + (Number(c.size[0]) || 0) - monX)
    var ry = Math.min(monH, (Number(c.at[1]) || 0) + (Number(c.size[1]) || 0) - monY)
    var rw = rx - lx
    var rh = ry - ly
    if (rw < 16 || rh < 16) continue

    out.push({
      x: Math.round(lx),
      y: Math.round(ly),
      width: Math.round(rw),
      height: Math.round(rh),
      floating: c.floating === true,
      area: rw * rh,
      title: sanitizePlainText(c.title || c.class || "", 60),
      appClass: sanitizePlainText(c.class || "", 40)
    })
  }
  // Floating windows win over tiled; smaller windows win over enclosing ones
  out.sort(function(a, b) {
    if (a.floating !== b.floating) return a.floating ? -1 : 1
    return a.area - b.area
  })
  return out.slice(0, 40)
}

function hitTestWindow(windows, x, y) {
  if (!Array.isArray(windows) || windows.length === 0) return null
  var px = Number(x)
  var py = Number(y)
  if (!isFinite(px) || !isFinite(py)) return null
  for (var i = 0; i < windows.length; i++) {
    var w = windows[i]
    if (px >= w.x && px <= w.x + w.width && py >= w.y && py <= w.y + w.height) {
      return w
    }
  }
  return null
}

// ------------------------------------------------------------------ OCR & session history

function cleanOcrText(raw) {
  if (raw === undefined || raw === null) return ""
  var text = String(raw).replace(/\r\n/g, "\n").replace(/\f/g, "\n")
  text = text.replace(/[\x00-\x08\x0b\x0e-\x1f\x7f]/g, "")
  text = text.replace(/[ \t]+\n/g, "\n").replace(/\n{3,}/g, "\n\n").trim()
  if (text.length > MAX_OCR_LENGTH) text = text.slice(0, MAX_OCR_LENGTH)
  return text
}

function sanitizeHistoryPath(filePath, historyDir) {
  if (typeof filePath !== "string" || typeof historyDir !== "string") return ""
  var base = historyDir.replace(/\/+$/, "")
  if (!base || base.charAt(0) !== "/" || base.indexOf("..") !== -1) return ""
  var p = filePath.trim()
  if (!p || p.length > MAX_PATH_LENGTH || p.indexOf("\x00") !== -1 || p.indexOf("..") !== -1) return ""
  if (p.indexOf(base + "/") !== 0) return ""
  var rel = p.slice(base.length + 1)
  if (!/^[A-Za-z0-9._-]+\.png$/.test(rel)) return ""
  return p
}

function parseHistoryManifest(rawJson, historyDir) {
  if (typeof rawJson !== "string" || !rawJson.trim() || rawJson.length > 65536) return []
  var list = null
  try {
    list = JSON.parse(rawJson)
  } catch (e) {
    return []
  }
  if (!Array.isArray(list)) return []
  var out = []
  for (var i = 0; i < Math.min(list.length, MAX_HISTORY_ITEMS); i++) {
    var it = list[i]
    if (!it || typeof it !== "object") continue
    var cleanPath = sanitizeHistoryPath(it.path, historyDir)
    if (!cleanPath) continue
    out.push({
      id: sanitizePlainText(it.id || cleanPath, 64),
      path: cleanPath,
      width: Math.max(0, Math.round(Number(it.width) || 0)),
      height: Math.max(0, Math.round(Number(it.height) || 0)),
      timestamp: sanitizePlainText(it.timestamp || "", 24),
      action: it.action === "save" ? "save" : "copy"
    })
  }
  return out
}

function appendHistoryEntry(existing, entry, historyDir) {
  var cleanPath = entry ? sanitizeHistoryPath(entry.path, historyDir) : ""
  if (!cleanPath) return { entries: Array.isArray(existing) ? existing.slice(0, MAX_HISTORY_ITEMS) : [], evicted: [] }
  var next = [{
    id: sanitizePlainText(entry.id || basename(cleanPath), 64),
    path: cleanPath,
    width: Math.max(0, Math.round(Number(entry.width) || 0)),
    height: Math.max(0, Math.round(Number(entry.height) || 0)),
    timestamp: sanitizePlainText(entry.timestamp || "", 24),
    action: entry.action === "save" ? "save" : "copy"
  }]
  if (Array.isArray(existing)) {
    for (var i = 0; i < existing.length; i++) {
      var cur = existing[i]
      if (!cur || cur.path === cleanPath) continue
      if (sanitizeHistoryPath(cur.path, historyDir)) next.push(cur)
    }
  }
  var evicted = next.slice(MAX_HISTORY_ITEMS).map(function(e) { return e.path })
  return { entries: next.slice(0, MAX_HISTORY_ITEMS), evicted: evicted }
}
