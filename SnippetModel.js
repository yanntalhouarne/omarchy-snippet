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
  else if (parsed.mode === "chooseFolder") mode = "chooseFolder"
  var delayNum = Number(parsed.delay)
  var delay = isFinite(delayNum) && delayNum > 0
    ? Math.min(MAX_DELAY_SECONDS, Math.round(delayNum))
    : 0
  var screenName = sanitizeOutputName(parsed.screenName)
  var saveDir = typeof parsed.saveDir === "string" ? parsed.saveDir : ""

  return {
    mode: mode,
    delay: delay,
    screenName: screenName,
    saveDir: sanitizeDirectoryPath(saveDir, ""),
    hasSaveDir: typeof parsed.saveDir === "string",
    closeAfterCopy: parsed.closeAfterCopy === true,
    hasCloseAfterCopy: typeof parsed.closeAfterCopy === "boolean",
    closeAfterSave: parsed.closeAfterSave === true,
    hasCloseAfterSave: typeof parsed.closeAfterSave === "boolean",
    includeCursor: parsed.includeCursor === true,
    hasIncludeCursor: typeof parsed.includeCursor === "boolean",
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
    out.push({
      color: sanitizeHexColor(st.color, DEFAULT_BRUSH_COLOR),
      width: clamp(Number(st.width) || DEFAULT_BRUSH_SIZE, 0.5, 256),
      straight: st.straight === true,
      points: pts
    })
  }
  return out
}

// Build strict, numeric-only ImageMagick MVG drawing commands relative to the
// cropped output image (cropX, cropY). Uses the exact same midpoint quadratic
// Bezier smoothing as the live QML Canvas so preview and export match.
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
    var color = sanitizeHexColor(st.color, "")
    if (!/^#[0-9a-f]{6}$/.test(color)) continue
    var w = clamp(Number(st.width) || DEFAULT_BRUSH_SIZE, 1, 256)
    var pts = st.points

    // Quick bounding-box reject against the visible crop (+ stroke pad)
    var pad = w + 2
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

    if (pts.length === 1) {
      var r = Math.max(0.5, w / 2)
      lines.push("stroke none")
      lines.push("fill " + color)
      lines.push("circle " + formatCoord(p0x) + "," + formatCoord(p0y) + " "
        + formatCoord(p0x + r) + "," + formatCoord(p0y))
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

    lines.push("fill none")
    lines.push("stroke " + color)
    lines.push("stroke-width " + formatCoord(w))
    lines.push("path '" + pathParts.join(" ") + "'")
    rendered += 1
  }

  return rendered > 0 ? lines.join("\n") + "\n" : ""
}
