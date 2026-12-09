import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons as Commons
import qs.Ui
import "SnippetModel.js" as Model
import "AnnotationPainter.js" as Painter

// Fullscreen screen-freeze region selector, Windows Snipping Tool style
// preview overlay with right-click Copy / Save / Save As + graphical folder
// browser, and standalone default save folder picker.
Item {
  id: root

  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  property var shell: null
  property var manifest: null
  property bool opened: false

  readonly property string pluginId: (manifest && manifest.id)
    ? String(manifest.id)
    : "io.github.yanntalhouarne.omarchy-snippet"
  readonly property string homeDir: String(Quickshell.env("HOME") || "")
  readonly property string envScreenshotDir: String(Quickshell.env("OMARCHY_SCREENSHOT_DIR") || "")
  readonly property string runtimeDir: String(Quickshell.env("XDG_RUNTIME_DIR") || "")
  readonly property string historyDir: runtimeDir ? (runtimeDir.replace(/\/+$/, "") + "/omarchy-snippet/history") : ""
  readonly property string historyManifestPath: historyDir ? (historyDir + "/history.json") : ""

  // "idle" | "countdown" | "capturing" | "selecting" | "preview" | "chooseFolder"
  property string phase: "idle"
  property string captureMode: "region"
  property int countdownRemaining: 0
  property bool adjustMode: false

  // Validated runtime options (loaded from shell.json barConfig, overridden by payload)
  property string configuredSaveDir: ""
  property var xdgDirs: ({ pictures: "", downloads: "", documents: "", desktop: "" })
  property bool xdgResolved: false
  property bool closeAfterCopy: false
  property bool closeAfterSave: false
  property bool includeCursor: false
  property bool windowSnap: true
  property bool beautifyDefault: false
  property bool notifyOnAction: true

  readonly property string defaultSaveDir: Model.resolveDefaultSaveDir(
    configuredSaveDir, envScreenshotDir, xdgDirs.pictures || "", homeDir)
  readonly property string systemDefaultSaveDir: Model.resolveDefaultSaveDir(
    "", envScreenshotDir, xdgDirs.pictures || "", homeDir)

  // Target screen / monitor pinned for the active session
  property string requestedScreenName: ""
  property var captureScreen: null
  property string captureOutputName: ""

  // Private temporary session directory and image files
  property string tempDir: ""
  property int captureSeq: 0
  property string captureImagePath: ""
  readonly property string captureImageUrl: captureImagePath ? Model.toFileUrl(captureImagePath) : ""
  property int imagePixelW: 0
  property int imagePixelH: 0

  // Cached exact-resolution cropped PNG for the current selection + strokes
  property string croppedCachePath: ""
  property string croppedCacheKey: ""
  property string lastMvgPath: ""
  property string pendingAction: "" // "copy" | "save" | "saveAs" | ""
  property string pendingSaveAsDir: ""
  property string pendingSaveAsPath: ""
  property string pendingSaveAsName: ""
  property bool pendingSaveAsOverwrite: false
  property bool pendingSaveAsSetDefault: false
  property bool busyAction: false

  // Drawing / annotation state (coordinates stored in full capture pixel space
  // so strokes stay anchored to the exact pixels if the user adjusts crop)
  property bool drawMode: false
  property string drawTool: Model.DEFAULT_DRAW_TOOL // "pen"|"arrow"|"rect"|"highlighter"|"blur"|"step"|"text"
  property string brushColor: Model.DEFAULT_BRUSH_COLOR
  property int brushSize: Model.DEFAULT_BRUSH_SIZE
  property var strokes: []
  property var activeStroke: null
  property var undoHistory: []
  property var redoHistory: []
  property int strokeRevision: 0
  property real drawCursorX: -1
  property real drawCursorY: -1
  property bool drawCursorInside: false
  readonly property int nextStepNumber: Model.nextStepNumber(strokes)

  // Inline floating text annotation input state
  property bool textInputOpen: false
  property real textInputLocalX: 0
  property real textInputLocalY: 0
  property real textInputImgX: 0
  property real textInputImgY: 0

  // Beautify card frame state (rounded corners + drop shadow + gradient backdrop)
  property bool beautifyEnabled: false
  property string beautifyPreset: Model.DEFAULT_BEAUTIFY_PRESET

  // Optional OCR (tesseract) & font probe state
  property bool envProbed: false
  property bool tesseractAvailable: false
  property string exportFontPath: ""
  property bool justCopiedOcr: false

  // Hyprland click-to-snap window list for current monitor/workspace
  property bool windowSnapActive: true
  property var detectedWindows: []
  property var hoveredWindow: null

  // Reopen & session history state
  property string reopenSourcePath: ""
  property string lastReadyPngPath: ""
  property var historyEntries: []

  // Logical selection rectangle inside the fullscreen overlay window
  property real selX: 0
  property real selY: 0
  property real selW: 0
  property real selH: 0
  property bool hasSelection: false
  property bool isDragging: false
  property bool tooSmallHint: false
  property string activeHandle: "" // "" | "new" | "move" | "nw"|"n"|"ne"|"e"|"se"|"s"|"sw"|"w"
  property real dragAnchorX: 0
  property real dragAnchorY: 0
  property var dragStartRect: ({ x: 0, y: 0, width: 0, height: 0 })

  // Pointer coordinates for subtle alignment crosshair guides before dragging
  property real hoverX: -1
  property real hoverY: -1
  property bool pointerInside: false

  // Pixel crop rectangle inside captureImagePath
  property int cropX: 0
  property int cropY: 0
  property int cropW: 0
  property int cropH: 0

  // Preview UI state
  property bool menuVisible: false
  property real menuClickX: 0
  property real menuClickY: 0
  property int menuHighlight: -1
  property bool saveAsOpen: false
  property bool folderBrowserOpen: false
  property bool saveAsSetDefault: false
  property string saveAsError: ""
  property string saveAsConflictPath: ""
  property string statusMessage: ""
  property string statusTone: "idle" // "idle" | "success" | "error"
  property bool justCopied: false
  property bool justSaved: false

  // Standalone folder chooser state
  property string chooserPath: ""

  // Guard flag preventing folderField <-> FolderPicker update ping-pong
  property bool _syncingFolderField: false

  // Capture generation counter guards against stale async callbacks
  property int sessionToken: 0
  readonly property var i18nStrings: strings

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  // ------------------------------------------------------------------ public API

  function open(payloadJson) {
    _loadSavedInlineSettings()
    var opts = Model.parsePayload(payloadJson)
    if (opts.hasSaveDir) root.configuredSaveDir = opts.saveDir
    if (opts.hasCloseAfterCopy) root.closeAfterCopy = opts.closeAfterCopy
    if (opts.hasCloseAfterSave) root.closeAfterSave = opts.closeAfterSave
    if (opts.hasIncludeCursor) root.includeCursor = opts.includeCursor
    if (opts.hasWindowSnap) root.windowSnap = opts.windowSnap
    if (opts.hasBeautifyDefault) root.beautifyDefault = opts.beautifyDefault
    if (opts.hasNotifyOnAction) root.notifyOnAction = opts.notifyOnAction

    root.requestedScreenName = opts.screenName
    root.opened = true
    root.sessionToken += 1
    _resetInteractiveUi()
    _resolveXdgDirs()
    _probeOptionalTools()
    if (root.historyManifestPath) historyReadFile.reload()

    if (opts.mode === "chooseFolder") {
      _beginChooseFolderFlow()
    } else if (opts.mode === "reopen") {
      var validReopen = Model.sanitizeHistoryPath(opts.reopenPath, root.historyDir)
      if (validReopen) {
        _beginReopenFlow(validReopen)
      } else {
        _beginCaptureFlow("region", 0)
      }
    } else {
      _beginCaptureFlow(opts.mode, opts.delay)
    }
  }

  function close() {
    if (!root.opened && root.phase === "idle" && !root.tempDir) return
    root.sessionToken += 1
    _stopAllTimersAndProcs()
    _resetInteractiveUi()
    root.phase = "idle"
    root.opened = false
    root.captureImagePath = ""
    root.imagePixelW = 0
    root.imagePixelH = 0
    root.croppedCachePath = ""
    root.croppedCacheKey = ""
    root.lastMvgPath = ""
    _clearAnnotationsAll()
    _cleanupTempDir()
  }

  function dismiss() {
    var id = root.pluginId
    close()
    if (root.shell && typeof root.shell.hide === "function") {
      root.shell.hide(id)
    }
  }

  function toggle(payloadJson) {
    if (root.opened) dismiss()
    else open(payloadJson || "{}")
  }

  Component.onDestruction: {
    _stopAllTimersAndProcs()
    _cleanupTempDir()
  }

  // ------------------------------------------------------------------ helpers

  function _loadSavedInlineSettings() {
    var barCfg = root.shell ? root.shell.barConfig : null
    var saved = Model.extractEntrySettings(barCfg, root.pluginId)
    root.configuredSaveDir = typeof saved.saveDir === "string"
      ? Model.sanitizeDirectoryPath(saved.saveDir, root.homeDir)
      : ""
    root.closeAfterCopy = saved.closeAfterCopy === true
    root.closeAfterSave = saved.closeAfterSave === true
    root.includeCursor = saved.includeCursor === true
    root.windowSnap = saved.windowSnap !== false
    root.beautifyDefault = saved.beautifyDefault === true
    root.notifyOnAction = saved.notifyOnAction !== false
  }

  function persistDefaultSaveDir(absolutePath) {
    var clean = absolutePath ? Model.sanitizeDirectoryPath(absolutePath, root.homeDir) : ""
    var stored = clean ? Model.displayPath(clean, root.homeDir) : ""
    root.configuredSaveDir = clean
    if (root.shell && typeof root.shell.updateEntryInline === "function") {
      var current = Model.extractEntrySettings(root.shell.barConfig, root.pluginId)
      var next = Model.mergeInlineSettings(current, {
        saveDir: stored,
        windowSnap: root.windowSnap,
        beautifyDefault: root.beautifyDefault,
        closeAfterCopy: root.closeAfterCopy,
        closeAfterSave: root.closeAfterSave,
        includeCursor: root.includeCursor,
        notifyOnAction: root.notifyOnAction
      })
      root.shell.updateEntryInline(root.pluginId, next)
    }
  }

  function _resetInteractiveUi() {
    root.menuVisible = false
    root.menuHighlight = -1
    root.drawMode = false
    root.drawCursorInside = false
    root.textInputOpen = false
    root.saveAsOpen = false
    root.folderBrowserOpen = false
    root.saveAsSetDefault = false
    root.saveAsError = ""
    root.saveAsConflictPath = ""
    root.statusMessage = ""
    root.statusTone = "idle"
    root.justCopied = false
    root.justCopiedOcr = false
    root.justSaved = false
    root.busyAction = false
    root.pendingAction = ""
    root.pendingSaveAsOverwrite = false
    root.pendingSaveAsSetDefault = false
    root.isDragging = false
    root.tooSmallHint = false
    root.activeHandle = ""
    root.adjustMode = false
    root.hasSelection = false
    root.pointerInside = false
    root.hoveredWindow = null
    root.detectedWindows = []
    root.reopenSourcePath = ""
    root.lastReadyPngPath = ""
    root.selX = 0
    root.selY = 0
    root.selW = 0
    root.selH = 0
  }

  function _stopAllTimersAndProcs() {
    countdownTimer.stop()
    captureDelayTimer.stop()
    feedbackTimer.stop()
    tooSmallTimer.stop()
    autoCloseTimer.stop()
    if (grimProc.running) grimProc.running = false
    if (cropProc.running) cropProc.running = false
    cropProc.scriptPayload = ""
    cropProc.stdinEnabled = false
    if (copyProc.running) copyProc.running = false
    if (saveProc.running) saveProc.running = false
    if (ocrCropProc.running) ocrCropProc.running = false
    if (ocrProc.running) ocrProc.running = false
    if (ocrCopyProc.running) ocrCopyProc.running = false
    ocrCopyProc.payload = ""
    ocrCopyProc.stdinEnabled = false
    if (hyprWinProc.running) hyprWinProc.running = false
  }

  function _cleanupTempDir() {
    var dir = root.tempDir
    root.tempDir = ""
    if (dir && dir.charAt(0) === "/" && dir.indexOf("omarchy-snippet.") !== -1 && dir.indexOf("..") === -1) {
      Quickshell.execDetached(["rm", "-rf", "--", dir])
    }
  }

  function _isRealScreen(candidate) {
    return !!candidate && !!candidate.name && candidate.name !== "FALLBACK"
      && candidate.width > 0 && candidate.height > 0
  }

  function _pickTargetScreen() {
    var screens = Quickshell.screens
    if (!screens || screens.length === 0) return null

    if (root.requestedScreenName) {
      for (var i = 0; i < screens.length; i++) {
        if (_isRealScreen(screens[i]) && screens[i].name === root.requestedScreenName)
          return screens[i]
      }
    }

    var focused = Hyprland.focusedMonitor
    if (focused && focused.name) {
      for (var j = 0; j < screens.length; j++) {
        if (_isRealScreen(screens[j]) && screens[j].name === focused.name)
          return screens[j]
      }
    }

    for (var k = 0; k < screens.length; k++) {
      if (_isRealScreen(screens[k])) return screens[k]
    }
    return null
  }

  function _resolveXdgDirs() {
    if (root.xdgResolved || xdgProc.running) return
    xdgProc.collected = []
    xdgProc.running = true
  }

  function _probeOptionalTools() {
    if (root.envProbed || envProbeProc.running) return
    envProbeProc.collected = []
    envProbeProc.running = true
  }

  function _queryHyprlandWindows() {
    root.detectedWindows = []
    root.hoveredWindow = null
    if (!root.windowSnapActive) return
    hyprWinProc.token = root.sessionToken
    hyprWinProc.targetOutput = root.captureOutputName
    if (hyprWinProc.running) hyprWinProc.running = false
    hyprWinProc.running = true
  }

  function _beginReopenFlow(validHistoryPng) {
    var screenObj = _pickTargetScreen()
    if (!screenObj) {
      _notifyError(strings.t("error.noScreen"))
      dismiss()
      return
    }
    root.captureScreen = screenObj
    root.captureOutputName = Model.sanitizeOutputName(screenObj.name)
    root.captureMode = "fullscreen"
    _resetInteractiveUi()
    _clearAnnotationsAll()
    root.beautifyEnabled = false
    root.reopenSourcePath = validHistoryPng
    root.phase = "capturing"
    if (root.tempDir) {
      _copyReopenIntoSession()
    } else if (!mktempProc.running) {
      mktempProc.running = true
    }
  }

  function _copyReopenIntoSession() {
    if (!root.tempDir || !root.reopenSourcePath) return
    root.captureSeq += 1
    var nextPath = root.tempDir + "/capture-" + String(root.captureSeq) + ".png"
    reopenCopyProc.targetPath = nextPath
    reopenCopyProc.token = root.sessionToken
    reopenCopyProc.command = ["cp", "--", root.reopenSourcePath, nextPath]
    reopenCopyProc.running = true
  }

  function _recordSessionHistory(pngPath, actionKind) {
    if (!pngPath || !root.historyDir) return
    var now = new Date()
    var stamp = String(now.getTime())
    var fileName = "snip-" + stamp + "-" + String(root.captureSeq) + ".png"
    var destPath = root.historyDir + "/" + fileName
    var cleanDest = Model.sanitizeHistoryPath(destPath, root.historyDir)
    if (!cleanDest) return
    var hh = Model.pad2(now.getHours())
    var mm = Model.pad2(now.getMinutes())
    var res = Model.appendHistoryEntry(root.historyEntries, {
      id: stamp + "-" + String(root.captureSeq),
      path: cleanDest,
      width: root.cropW,
      height: root.cropH,
      timestamp: hh + ":" + mm,
      action: actionKind === "save" ? "save" : "copy"
    }, root.historyDir)
    root.historyEntries = res.entries
    var manifestJson = JSON.stringify(res.entries)
    var args = [
      "bash", "-c",
      'set -euo pipefail; umask 077; parent=$(dirname -- "$1"); [[ ! -L "$parent" && ! -L "$1" ]]; mkdir -p -m 0700 -- "$1"; chmod 0700 -- "$1" 2>/dev/null || true; [[ ! -L "$3" ]]; tmp_png=$(mktemp -- "$1/.png.XXXXXX"); tmp_json=$(mktemp -- "$1/.hist.XXXXXX"); trap \'rm -f -- "$tmp_png" "$tmp_json"\' EXIT; cp -- "$2" "$tmp_png"; chmod 0600 -- "$tmp_png"; mv -f -- "$tmp_png" "$3"; cat > "$tmp_json"; chmod 0600 -- "$tmp_json"; mv -f -- "$tmp_json" "$1/history.json"; shift 3; for old in "$@"; do [[ -n "$old" && ! -L "$old" ]] && rm -f -- "$old"; done',
      "_", root.historyDir, pngPath, cleanDest
    ]
    for (var i = 0; i < res.evicted.length; i++) {
      args.push(res.evicted[i])
    }
    if (historyWriteProc.running) historyWriteProc.running = false
    historyWriteProc.payload = manifestJson
    historyWriteProc.stdinEnabled = true
    historyWriteProc.command = args
    historyWriteProc.running = true
  }

  function _beginChooseFolderFlow() {
    var screenObj = _pickTargetScreen()
    if (!screenObj) {
      _notifyError(strings.t("error.noScreen"))
      dismiss()
      return
    }
    root.captureScreen = screenObj
    root.captureOutputName = Model.sanitizeOutputName(screenObj.name)
    root.chooserPath = root.defaultSaveDir || root.homeDir || "/"
    root.phase = "chooseFolder"
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function confirmStandaloneFolder() {
    var clean = Model.sanitizeDirectoryPath(root.chooserPath, root.homeDir)
    if (!clean) return
    persistDefaultSaveDir(clean)
    var pretty = Model.displayPath(clean, root.homeDir)
    _sendNotification(
      strings.t("notify.folderTitle"),
      strings.t("notify.folderBody").arg(pretty)
    )
    dismiss()
  }

  function resetStandaloneFolder() {
    persistDefaultSaveDir("")
    root.chooserPath = root.systemDefaultSaveDir || root.homeDir || "/"
    var pretty = Model.displayPath(root.chooserPath, root.homeDir)
    _sendNotification(
      strings.t("notify.folderTitle"),
      strings.t("notify.folderBody").arg(pretty)
    )
    dismiss()
  }

  function _clearAnnotationsAll() {
    root.strokes = []
    root.activeStroke = null
    root.undoHistory = []
    root.redoHistory = []
    root.strokeRevision += 1
    _repaintStrokeCanvases()
  }

  function _repaintStrokeCanvases() {
    if (strokeCanvas.available) strokeCanvas.requestPaint()
    if (recropStrokeCanvas.available && recropStrokeCanvas.visible) recropStrokeCanvas.requestPaint()
  }

  function toggleDrawMode() {
    closeContextMenu()
    if (root.phase !== "preview") return
    root.drawMode = !root.drawMode
    if (!root.drawMode) {
      annotationBar.closeCustomColor()
      closeTextInput()
      root.activeStroke = null
      root.drawCursorInside = false
      _repaintStrokeCanvases()
    }
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function setDrawTool(toolId) {
    var clean = Model.sanitizeDrawTool(toolId)
    if (clean !== "text" && root.textInputOpen) closeTextInput()
    root.drawTool = clean
    if (!root.drawMode && root.phase === "preview") root.drawMode = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function toggleBeautify() {
    closeContextMenu()
    if (root.phase !== "preview") return
    root.beautifyEnabled = !root.beautifyEnabled
    root.croppedCacheKey = ""
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function setBeautifyPreset(presetId) {
    root.beautifyPreset = Model.sanitizeBeautifyPreset(presetId)
    root.croppedCacheKey = ""
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function openTextInput(localX, localY) {
    var pt = Model.paintedToImagePoint(
      localX, localY, strokeCanvas.width, strokeCanvas.height,
      root.cropX, root.cropY, root.cropW, root.cropH)
    root.textInputLocalX = Model.clamp(localX, 4, Math.max(4, strokeCanvas.width - 180))
    root.textInputLocalY = Model.clamp(localY - 12, 4, Math.max(4, strokeCanvas.height - 34))
    root.textInputImgX = pt.x
    root.textInputImgY = pt.y
    inlineTextField.text = ""
    root.textInputOpen = true
    Qt.callLater(function() { inlineTextField.forceActiveFocus() })
  }

  function commitTextInput() {
    var txt = Model.sanitizeAnnotationText(inlineTextField.text)
    root.textInputOpen = false
    if (txt && root.strokes.length < Model.MAX_STROKES) {
      var pixelWidth = Math.max(1, root.brushSize * previewLayer.displayScale)
      _pushUndoSnapshot(root.strokes)
      var next = root.strokes.slice()
      next.push({
        tool: "text",
        color: Model.sanitizeHexColor(root.brushColor, Model.DEFAULT_BRUSH_COLOR),
        width: pixelWidth,
        straight: false,
        text: txt,
        points: [{ x: root.textInputImgX, y: root.textInputImgY }]
      })
      root.strokes = next
      root.redoHistory = []
      root.strokeRevision += 1
      _repaintStrokeCanvases()
    }
    inlineTextField.text = ""
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function closeTextInput() {
    if (!root.textInputOpen) return
    root.textInputOpen = false
    inlineTextField.text = ""
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function setBrushColor(hexColor) {
    root.brushColor = Model.sanitizeHexColor(hexColor, root.brushColor)
  }

  function setBrushSize(sizePx) {
    root.brushSize = Model.clampBrushSize(sizePx)
  }

  function stepBrushSize(direction) {
    var cur = root.brushSize
    var delta = direction > 0 ? (cur >= 12 ? 2 : 1) : (cur > 12 ? -2 : -1)
    root.brushSize = Model.clampBrushSize(cur + delta)
  }

  function _pushUndoSnapshot(snapshot) {
    var next = root.undoHistory.slice()
    next.push(Model.cloneStrokes(snapshot))
    if (next.length > 80) next.shift()
    root.undoHistory = next
  }

  function beginStroke(localX, localY, isShift) {
    if (root.strokes.length >= Model.MAX_STROKES) return
    var tool = Model.sanitizeDrawTool(root.drawTool)
    if (tool === "text") {
      if (root.textInputOpen && Model.sanitizeAnnotationText(inlineTextField.text)) {
        commitTextInput()
      }
      openTextInput(localX, localY)
      return
    }
    var pt = Model.paintedToImagePoint(
      localX, localY, strokeCanvas.width, strokeCanvas.height,
      root.cropX, root.cropY, root.cropW, root.cropH)
    var pixelWidth = Math.max(1, root.brushSize * previewLayer.displayScale)
    if (tool === "step") {
      _pushUndoSnapshot(root.strokes)
      var next = root.strokes.slice()
      next.push({
        tool: "step",
        color: Model.sanitizeHexColor(root.brushColor, Model.DEFAULT_BRUSH_COLOR),
        width: pixelWidth,
        straight: false,
        stepNumber: Model.nextStepNumber(root.strokes),
        points: [pt]
      })
      root.strokes = next
      root.redoHistory = []
      root.strokeRevision += 1
      _repaintStrokeCanvases()
      return
    }
    if (Model.countStrokePoints(root.strokes) >= Model.MAX_TOTAL_POINTS) return
    root.activeStroke = {
      tool: tool,
      color: Model.sanitizeHexColor(root.brushColor, Model.DEFAULT_BRUSH_COLOR),
      width: pixelWidth,
      straight: isShift === true,
      points: [pt]
    }
    _repaintStrokeCanvases()
  }

  function extendStroke(localX, localY, isShift) {
    var st = root.activeStroke
    if (!st) return
    var pt = Model.paintedToImagePoint(
      localX, localY, strokeCanvas.width, strokeCanvas.height,
      root.cropX, root.cropY, root.cropW, root.cropH)
    var tool = st.tool || "pen"
    if (tool === "arrow" || tool === "rect" || tool === "blur") {
      if (tool === "rect" && isShift) {
        var dx = pt.x - st.points[0].x
        var dy = pt.y - st.points[0].y
        var side = Math.max(Math.abs(dx), Math.abs(dy))
        pt = {
          x: st.points[0].x + (dx >= 0 ? side : -side),
          y: st.points[0].y + (dy >= 0 ? side : -side)
        }
      }
      if (st.points.length === 1) st.points.push(pt)
      else st.points[1] = pt
      _repaintStrokeCanvases()
      return
    }
    st.straight = isShift === true
    if (st.straight) {
      if (st.points.length === 1) st.points.push(pt)
      else st.points[st.points.length - 1] = pt
      _repaintStrokeCanvases()
      return
    }
    var minImgDist = Model.MIN_POINT_DISTANCE * (root.cropW / Math.max(1, strokeCanvas.width))
    var prev = st.points[st.points.length - 1]
    if (!Model.shouldAppendPoint(prev, pt, Math.max(0.75, minImgDist))) return
    if (Model.countStrokePoints(root.strokes) + st.points.length >= Model.MAX_TOTAL_POINTS) return
    st.points.push(pt)
    _repaintStrokeCanvases()
  }

  function finishStroke() {
    var st = root.activeStroke
    if (!st || !st.points || st.points.length === 0) {
      root.activeStroke = null
      return
    }
    var tool = st.tool || "pen"
    if ((tool === "arrow" || tool === "rect" || tool === "blur") && st.points.length < 2) {
      root.activeStroke = null
      _repaintStrokeCanvases()
      return
    }
    if (tool === "blur" && st.points.length >= 2) {
      var bdx = Math.abs(st.points[1].x - st.points[0].x)
      var bdy = Math.abs(st.points[1].y - st.points[0].y)
      if (bdx < 4 || bdy < 4) {
        root.activeStroke = null
        _repaintStrokeCanvases()
        return
      }
    }
    // Collapse two-endpoint tools cleanly so serialization is minimal.
    var pts = (st.straight || tool === "arrow" || tool === "rect" || tool === "blur") && st.points.length > 2
      ? [st.points[0], st.points[st.points.length - 1]]
      : st.points.slice()
    _pushUndoSnapshot(root.strokes)
    var next = root.strokes.slice()
    next.push({
      tool: tool,
      color: st.color,
      width: st.width,
      straight: st.straight === true,
      points: pts
    })
    root.activeStroke = null
    root.strokes = next
    root.redoHistory = []
    root.strokeRevision += 1
    _repaintStrokeCanvases()
  }

  function undoStroke() {
    if (root.undoHistory.length === 0) return
    var hist = root.undoHistory.slice()
    var prev = hist.pop()
    var nextRedo = root.redoHistory.slice()
    nextRedo.push(Model.cloneStrokes(root.strokes))
    if (nextRedo.length > 80) nextRedo.shift()
    root.undoHistory = hist
    root.redoHistory = nextRedo
    root.strokes = prev
    root.activeStroke = null
    root.strokeRevision += 1
    _repaintStrokeCanvases()
  }

  function redoStroke() {
    if (root.redoHistory.length === 0) return
    var rhist = root.redoHistory.slice()
    var restored = rhist.pop()
    _pushUndoSnapshot(root.strokes)
    root.redoHistory = rhist
    root.strokes = restored
    root.activeStroke = null
    root.strokeRevision += 1
    _repaintStrokeCanvases()
  }

  function clearStrokes() {
    if (root.strokes.length === 0) return
    _pushUndoSnapshot(root.strokes)
    root.strokes = []
    root.activeStroke = null
    root.redoHistory = []
    root.strokeRevision += 1
    _repaintStrokeCanvases()
  }

  // Shared Canvas 2D annotation painter (delegates to AnnotationPainter.js).
  function _paintStrokes(ctx, canvasW, canvasH, originX, originY, viewW, viewH, includeActive) {
    Painter.paintAll(
      ctx, canvasW, canvasH, originX, originY, viewW, viewH,
      root.strokes, includeActive ? root.activeStroke : null,
      Commons.Style.font.family
    )
  }

  function _beginCaptureFlow(mode, delaySec) {
    var screenObj = _pickTargetScreen()
    if (!screenObj) {
      _notifyError(strings.t("error.noScreen"))
      dismiss()
      return
    }
    root.captureScreen = screenObj
    root.captureOutputName = Model.sanitizeOutputName(screenObj.name)
    root.captureMode = mode === "fullscreen" ? "fullscreen" : "region"
    _resetInteractiveUi()
    _clearAnnotationsAll()
    root.windowSnapActive = (mode === "window") ? true : root.windowSnap
    root.beautifyEnabled = root.beautifyDefault

    var delay = Math.max(0, Math.round(Number(delaySec) || 0))
    if (delay > 0) {
      root.countdownRemaining = delay
      root.phase = "countdown"
      countdownTimer.restart()
      Qt.callLater(function() { countdownKeys.forceActiveFocus() })
    } else {
      if (root.captureMode === "region") _queryHyprlandWindows()
      _scheduleGrimCapture(65)
    }
  }

  function _scheduleGrimCapture(waitMs) {
    root.phase = "capturing"
    captureDelayTimer.interval = Math.max(30, waitMs)
    captureDelayTimer.restart()
  }

  function _ensureTempDirAndCapture() {
    if (root.tempDir) {
      _runGrim()
      return
    }
    if (!mktempProc.running) {
      mktempProc.running = true
    }
  }

  function _runGrim() {
    if (!root.tempDir || root.phase !== "capturing") return
    if (root.captureMode === "region" && root.windowSnapActive && root.detectedWindows.length === 0) {
      _queryHyprlandWindows()
    }
    var prevCapture = root.captureImagePath
    var prevCrop = root.croppedCachePath
    root.captureSeq += 1
    var nextPath = root.tempDir + "/capture-" + String(root.captureSeq) + ".png"

    if (prevCapture && prevCapture !== nextPath)
      Quickshell.execDetached(["rm", "-f", "--", prevCapture])
    if (prevCrop)
      Quickshell.execDetached(["rm", "-f", "--", prevCrop])

    root.croppedCachePath = ""
    root.croppedCacheKey = ""
    root.captureImagePath = ""
    root.imagePixelW = 0
    root.imagePixelH = 0

    var args = ["grim", "-t", "png", "-l", "1"]
    if (root.includeCursor) args.push("-c")
    if (root.captureOutputName) {
      args.push("-o")
      args.push(root.captureOutputName)
    }
    args.push(nextPath)
    grimProc.targetPath = nextPath
    grimProc.token = root.sessionToken
    grimProc.command = args
    grimProc.running = true
  }

  function _onFrozenImageLoaded() {
    if (root.phase !== "capturing") return
    var pw = frozenImage.implicitWidth
    var ph = frozenImage.implicitHeight
    if (pw <= 0 || ph <= 0) {
      _notifyError(strings.t("error.capture"))
      dismiss()
      return
    }
    root.imagePixelW = pw
    root.imagePixelH = ph

    if (root.captureMode === "fullscreen") {
      root.selX = 0
      root.selY = 0
      root.selW = overlay.width > 0 ? overlay.width : (root.captureScreen ? root.captureScreen.width : pw)
      root.selH = overlay.height > 0 ? overlay.height : (root.captureScreen ? root.captureScreen.height : ph)
      root.hasSelection = true
      root.cropX = 0
      root.cropY = 0
      root.cropW = pw
      root.cropH = ph
      root.phase = "preview"
    } else {
      root.hasSelection = false
      root.adjustMode = false
      root.phase = "selecting"
    }
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function _updatePixelCropFromSelection() {
    var logicalW = overlay.width > 0 ? overlay.width : (root.captureScreen ? root.captureScreen.width : 0)
    var logicalH = overlay.height > 0 ? overlay.height : (root.captureScreen ? root.captureScreen.height : 0)
    var mapped = Model.logicalToPixelRect(
      { x: root.selX, y: root.selY, width: root.selW, height: root.selH },
      logicalW, logicalH, root.imagePixelW, root.imagePixelH
    )
    root.cropX = mapped.x
    root.cropY = mapped.y
    root.cropW = mapped.width
    root.cropH = mapped.height
  }

  function _nudgeSelection(dx, dy) {
    if (!root.hasSelection || selectLayer.width <= 0 || selectLayer.height <= 0) return
    var next = Model.adjustRect(
      { x: root.selX, y: root.selY, width: root.selW, height: root.selH },
      "move", dx, dy, selectLayer.width, selectLayer.height)
    root.selX = next.x
    root.selY = next.y
    root.selW = next.width
    root.selH = next.height
    _updatePixelCropFromSelection()
  }

  function _currentCropKey() {
    return String(root.captureSeq) + ":"
      + String(root.cropX) + "," + String(root.cropY) + ","
      + String(root.cropW) + "," + String(root.cropH)
      + ":r" + String(root.strokeRevision)
      + ":b" + (root.beautifyEnabled ? root.beautifyPreset : "0")
  }

  function _enterPreviewFromSelection() {
    if (!Model.isUsableSelection({ width: root.selW, height: root.selH })) return
    _updatePixelCropFromSelection()
    if (root.cropW <= 0 || root.cropH <= 0) return
    root.menuVisible = false
    root.menuHighlight = -1
    root.drawMode = false
    root.drawCursorInside = false
    root.saveAsOpen = false
    root.folderBrowserOpen = false
    root.saveAsError = ""
    root.saveAsConflictPath = ""
    root.statusMessage = ""
    root.statusTone = "idle"
    root.adjustMode = false
    root.tooSmallHint = false
    root.phase = "preview"
    Qt.callLater(function() {
      root._repaintStrokeCanvases()
      keyCatcher.forceActiveFocus()
    })
  }

  function _enterFullscreenFromCurrentCapture() {
    if (root.imagePixelW <= 0 || root.imagePixelH <= 0) {
      startNewCapture("fullscreen")
      return
    }
    root.selX = 0
    root.selY = 0
    root.selW = overlay.width
    root.selH = overlay.height
    root.hasSelection = true
    root.cropX = 0
    root.cropY = 0
    root.cropW = root.imagePixelW
    root.cropH = root.imagePixelH
    root.menuVisible = false
    root.menuHighlight = -1
    root.drawMode = false
    root.drawCursorInside = false
    root.saveAsOpen = false
    root.folderBrowserOpen = false
    root.saveAsError = ""
    root.saveAsConflictPath = ""
    root.statusMessage = ""
    root.statusTone = "idle"
    root.adjustMode = false
    root.tooSmallHint = false
    root.phase = "preview"
    Qt.callLater(function() {
      root._repaintStrokeCanvases()
      keyCatcher.forceActiveFocus()
    })
  }

  function enterRecrop() {
    if (!root.captureImagePath || root.imagePixelW <= 0 || root.imagePixelH <= 0) return
    root.menuVisible = false
    root.menuHighlight = -1
    root.drawMode = false
    root.drawCursorInside = false
    root.saveAsOpen = false
    root.folderBrowserOpen = false
    root.saveAsError = ""
    root.saveAsConflictPath = ""
    if (overlay.width > 0 && overlay.height > 0 && root.cropW > 0 && root.cropH > 0) {
      root.selX = root.cropX * (overlay.width / root.imagePixelW)
      root.selY = root.cropY * (overlay.height / root.imagePixelH)
      root.selW = root.cropW * (overlay.width / root.imagePixelW)
      root.selH = root.cropH * (overlay.height / root.imagePixelH)
      root.hasSelection = true
    }
    root.adjustMode = true
    root.phase = "selecting"
    Qt.callLater(function() {
      root._repaintStrokeCanvases()
      keyCatcher.forceActiveFocus()
    })
  }

  function startNewCapture(mode) {
    root.menuVisible = false
    root.menuHighlight = -1
    root.drawMode = false
    root.drawCursorInside = false
    root.saveAsOpen = false
    root.folderBrowserOpen = false
    root.saveAsError = ""
    root.saveAsConflictPath = ""
    root.requestedScreenName = ""
    _beginCaptureFlow(mode || "region", 0)
  }

  function openContextMenu(winX, winY) {
    root.menuClickX = winX
    root.menuClickY = winY
    root.menuHighlight = 0
    root.menuVisible = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function closeContextMenu() {
    root.menuVisible = false
    root.menuHighlight = -1
  }

  function openSaveAs(expandBrowser) {
    closeContextMenu()
    if (root.phase === "selecting") {
      if (!Model.isUsableSelection({ width: root.selW, height: root.selH })) return
      _enterPreviewFromSelection()
    }
    root.saveAsError = ""
    root.saveAsConflictPath = ""
    root.saveAsSetDefault = false
    var targetDir = root.defaultSaveDir || root.homeDir || "/"
    filenameField.text = Model.defaultFilename(new Date())
    root._syncingFolderField = true
    folderField.text = Model.displayPath(targetDir, root.homeDir)
    saveAsFolderPicker.currentPath = targetDir
    root._syncingFolderField = false
    root.folderBrowserOpen = expandBrowser !== false
    root.saveAsOpen = true
    Qt.callLater(function() {
      filenameField.forceActiveFocus()
      var dot = filenameField.text.lastIndexOf(".")
      if (dot > 0) filenameField.select(0, dot)
      else filenameField.selectAll()
    })
  }

  function closeSaveAs() {
    root.saveAsOpen = false
    root.folderBrowserOpen = false
    root.saveAsError = ""
    root.saveAsConflictPath = ""
    saveAsFolderPicker.closeNewFolder()
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function requestCopy() {
    closeContextMenu()
    if (root.busyAction) return
    if (root.phase === "selecting") _updatePixelCropFromSelection()
    if (root.cropW <= 0 || root.cropH <= 0) return
    _prepareCropThen("copy")
  }

  function requestQuickSave() {
    closeContextMenu()
    if (root.busyAction) return
    if (root.phase === "selecting") _updatePixelCropFromSelection()
    if (root.cropW <= 0 || root.cropH <= 0) return
    _prepareCropThen("save")
  }

  function submitSaveAs(allowOverwrite) {
    if (root.busyAction) return
    var cleanName = Model.sanitizeFilename(filenameField.text)
    if (!cleanName) {
      root.saveAsConflictPath = ""
      root.saveAsError = strings.t("saveAs.invalidName")
      filenameField.forceActiveFocus()
      return
    }
    var cleanDir = Model.sanitizeDirectoryPath(folderField.text, root.homeDir)
    if (!cleanDir) {
      root.saveAsConflictPath = ""
      root.saveAsError = strings.t("saveAs.invalidFolder")
      folderField.forceActiveFocus()
      return
    }
    root.saveAsError = ""
    root.saveAsConflictPath = ""
    root.pendingSaveAsDir = cleanDir
    root.pendingSaveAsName = cleanName
    root.pendingSaveAsPath = Model.joinPath(cleanDir, cleanName)
    root.pendingSaveAsOverwrite = allowOverwrite === true
    root.pendingSaveAsSetDefault = root.saveAsSetDefault
    _prepareCropThen("saveAs")
  }

  function requestOcrCopy() {
    closeContextMenu()
    if (root.busyAction || !root.tesseractAvailable || !root.captureImagePath || !root.tempDir) return
    if (root.phase === "selecting") _updatePixelCropFromSelection()
    if (root.cropW <= 0 || root.cropH <= 0) return
    root.busyAction = true
    root.pendingAction = "ocr"
    var pixelRect = { x: root.cropX, y: root.cropY, width: root.cropW, height: root.cropH }
    var fullCrop = Model.isFullImageCrop(pixelRect, root.imagePixelW, root.imagePixelH)
    if (fullCrop) {
      _runTesseractOn(root.captureImagePath)
      return
    }
    var geom = Model.magickCropGeometry(pixelRect)
    if (!geom) {
      _setErrorStatus(strings.t("error.ocr"))
      return
    }
    var ocrPng = root.tempDir + "/ocr-" + String(root.captureSeq) + ".png"
    ocrCropProc.targetPath = ocrPng
    ocrCropProc.token = root.sessionToken
    ocrCropProc.command = ["magick", "png:" + root.captureImagePath, "-crop", geom, "+repage", "png:" + ocrPng]
    ocrCropProc.running = true
  }

  function _runTesseractOn(pngPath) {
    ocrProc.token = root.sessionToken
    ocrProc.command = ["tesseract", pngPath, "stdout", "--psm", "6"]
    ocrProc.running = true
  }

  function _prepareCropThen(action) {
    if (!root.captureImagePath || !root.tempDir) return
    if (root.textInputOpen) commitTextInput()
    root.busyAction = true
    root.pendingAction = action
    var pixelRect = { x: root.cropX, y: root.cropY, width: root.cropW, height: root.cropH }
    var fullCrop = Model.isFullImageCrop(pixelRect, root.imagePixelW, root.imagePixelH)
    var mvgText = Model.buildMagickMvg(root.strokes, root.cropX, root.cropY, root.cropW, root.cropH)
    var blurRegions = Model.collectBlurRegions(root.strokes, root.cropX, root.cropY, root.cropW, root.cropH)
    var textAnnots = Model.collectTextAnnotations(root.strokes, root.cropX, root.cropY, root.cropW, root.cropH)
    var hasMvg = mvgText.length > 0
    var hasEffects = hasMvg || blurRegions.length > 0 || textAnnots.length > 0 || root.beautifyEnabled

    if (fullCrop && !hasEffects) {
      _dispatchReadyPng(root.captureImagePath)
      return
    }

    var key = _currentCropKey()
    if (root.croppedCacheKey === key && root.croppedCachePath) {
      _dispatchReadyPng(root.croppedCachePath)
      return
    }

    var geom = fullCrop ? "" : Model.magickCropGeometry(pixelRect)
    if (!fullCrop && !geom) {
      _setErrorStatus(strings.t("error.crop"))
      return
    }

    var outPath = root.tempDir + "/snip-" + String(root.captureSeq)
      + "-r" + String(root.strokeRevision)
      + (root.beautifyEnabled ? ("-b" + root.beautifyPreset) : "") + "-"
      + String(root.cropX) + "_" + String(root.cropY) + "_"
      + String(root.cropW) + "x" + String(root.cropH) + ".png"

    if (root.croppedCachePath && root.croppedCachePath !== outPath)
      Quickshell.execDetached(["rm", "-f", "--", root.croppedCachePath])

    if (!hasMvg) {
      _launchCropExport(outPath, key, hasEffects, root.sessionToken, {
        fullCrop: fullCrop,
        geom: geom,
        cropW: root.cropW,
        cropH: root.cropH,
        blurRegions: blurRegions,
        mvgPath: "",
        textAnnotations: textAnnots,
        fontPath: root.exportFontPath,
        beautify: root.beautifyEnabled,
        beautifyPreset: root.beautifyPreset
      })
      return
    }

    var mvgPath = root.tempDir + "/strokes-" + String(root.captureSeq)
      + "-r" + String(root.strokeRevision) + ".mvg"
    if (root.lastMvgPath && root.lastMvgPath !== mvgPath)
      Quickshell.execDetached(["rm", "-f", "--", root.lastMvgPath])
    root.lastMvgPath = mvgPath

    mvgFile.pendingGeom = geom
    mvgFile.pendingFullCrop = fullCrop
    mvgFile.pendingOutPath = outPath
    mvgFile.pendingCacheKey = key
    mvgFile.pendingMvgPath = mvgPath
    mvgFile.pendingBlurRegions = blurRegions
    mvgFile.pendingTextAnnots = textAnnots
    mvgFile.token = root.sessionToken
    mvgFile.path = mvgPath
    mvgFile.setText(mvgText)
  }

  function _launchCropExport(outPath, cacheKey, hasDrawings, token, opts) {
    if (cropProc.running) cropProc.running = false
    cropProc.hasDrawings = hasDrawings
    cropProc.targetPath = outPath
    cropProc.cacheKey = cacheKey
    cropProc.token = token
    cropProc.scriptPayload = Model.buildMagickExportScript(root.captureImagePath, outPath, opts)
    cropProc.stdinEnabled = true
    cropProc.command = ["magick", "-script", "-"]
    cropProc.running = true
  }

  function _dispatchReadyPng(pngPath) {
    root.lastReadyPngPath = pngPath
    var action = root.pendingAction
    if (action === "copy") {
      copyProc.token = root.sessionToken
      // Constant script string; path passed solely via positional argv "$1".
      copyProc.command = [
        "bash", "-c",
        'set -e; exec wl-copy --type image/png < "$1" >/dev/null 2>&1',
        "_", pngPath
      ]
      copyProc.running = true
    } else if (action === "save") {
      var dir = root.defaultSaveDir
      if (!dir) {
        _setErrorStatus(strings.t("error.save").arg(Model.sanitizePlainText(dir || "~")))
        return
      }
      var filename = Model.defaultFilename(new Date())
      var stem = filename.replace(/\.png$/i, "")
      saveProc.isSaveAs = false
      saveProc.setDefaultDir = false
      saveProc.targetDir = dir
      saveProc.requestedName = filename
      saveProc.capturedPath = ""
      saveProc.token = root.sessionToken
      saveProc.command = [
        "bash", "-c",
        'set -euo pipefail; mkdir -p -- "$2"; dest="$2/$3.png"; n=2; while [[ -e "$dest" && $n -lt 1000 ]]; do dest="$2/$3-$n.png"; n=$((n+1)); done; tmp=$(mktemp -- "$2/.omarchy-snippet.XXXXXX"); trap \'rm -f -- "$tmp"\' EXIT; cp -- "$1" "$tmp"; chmod 0644 -- "$tmp"; mv -n -- "$tmp" "$dest"; [[ ! -e "$tmp" ]]; printf "%s\\n" "$dest"',
        "_", pngPath, dir, stem
      ]
      saveProc.running = true
    } else if (action === "saveAs") {
      saveProc.isSaveAs = true
      saveProc.setDefaultDir = root.pendingSaveAsSetDefault
      saveProc.targetDir = root.pendingSaveAsDir
      saveProc.requestedName = root.pendingSaveAsName
      saveProc.capturedPath = root.pendingSaveAsPath
      saveProc.token = root.sessionToken
      var saveAsScript = root.pendingSaveAsOverwrite
        ? 'set -euo pipefail; mkdir -p -- "$2"; tmp=$(mktemp -- "$2/.omarchy-snippet.XXXXXX"); trap \'rm -f -- "$tmp"\' EXIT; cp -- "$1" "$tmp"; chmod 0644 -- "$tmp"; mv -f -- "$tmp" "$3"; printf "%s\\n" "$3"'
        : 'set -euo pipefail; mkdir -p -- "$2"; if [[ -e "$3" ]]; then exit 17; fi; tmp=$(mktemp -- "$2/.omarchy-snippet.XXXXXX"); trap \'rm -f -- "$tmp"\' EXIT; cp -- "$1" "$tmp"; chmod 0644 -- "$tmp"; mv -n -- "$tmp" "$3"; if [[ -e "$tmp" ]]; then exit 17; fi; printf "%s\\n" "$3"'
      saveProc.command = [
        "bash", "-c",
        saveAsScript,
        "_", pngPath, root.pendingSaveAsDir, root.pendingSaveAsPath
      ]
      saveProc.running = true
    } else {
      root.busyAction = false
    }
  }

  function _setSuccessStatus(message, kind) {
    root.busyAction = false
    root.pendingAction = ""
    root.statusTone = "success"
    root.statusMessage = Model.sanitizePlainText(message)
    root.justCopied = kind === "copy"
    root.justCopiedOcr = kind === "ocr"
    root.justSaved = kind === "save"
    feedbackTimer.restart()
  }

  function _setErrorStatus(message) {
    root.busyAction = false
    root.pendingAction = ""
    root.statusTone = "error"
    root.statusMessage = Model.sanitizePlainText(message)
    root.justCopied = false
    root.justCopiedOcr = false
    root.justSaved = false
    _notifyError(message)
  }

  function _sendNotification(headline, body) {
    if (!root.notifyOnAction || !root.omarchyPath) return
    Quickshell.execDetached([
      root.omarchyPath + "/bin/omarchy-notification-send",
      "--app-name", Model.neutralizeMarkup(strings.t("notify.appName"), 64),
      "-g", "󰆐",
      "--transient",
      Model.neutralizeMarkup(headline, 120),
      Model.neutralizeMarkup(body, 240)
    ])
  }

  function _notifyError(body) {
    if (!root.omarchyPath) return
    Quickshell.execDetached([
      root.omarchyPath + "/bin/omarchy-notification-send",
      "--app-name", Model.neutralizeMarkup(strings.t("notify.appName"), 64),
      "-g", "󰆐",
      "-u", "critical",
      "--transient",
      Model.neutralizeMarkup(strings.t("notify.errorTitle"), 120),
      Model.neutralizeMarkup(body, 240)
    ])
  }

  function _formatDims(w, h) {
    return strings.t("select.dimensions")
      .arg(Commons.I18n.formatNumber(Math.max(0, Math.round(w))))
      .arg(Commons.I18n.formatNumber(Math.max(0, Math.round(h))))
  }

  // Context menu descriptor list (depends on active phase)
  readonly property var contextEntries: root.phase === "selecting"
    ? [
        { kind: "item", id: "copy",       icon: "󰆏", label: strings.t("context.copy"),       shortcut: "Ctrl+C" },
        { kind: "item", id: "save",       icon: "󰆓", label: strings.t("context.save"),       shortcut: "Ctrl+S" },
        { kind: "item", id: "saveAs",     icon: "󰝰", label: strings.t("context.saveAs"),     shortcut: "Ctrl+Shift+S" },
        { kind: "sep" },
        { kind: "item", id: "done",       icon: "󰄬", label: strings.t("select.done"),        shortcut: "Enter" },
        { kind: "item", id: "newSnip",    icon: "󰐕", label: strings.t("context.newSnip"),    shortcut: "N" },
        { kind: "item", id: "fullscreen", icon: "󰊓", label: strings.t("context.fullscreen"), shortcut: "F" },
        { kind: "sep" },
        { kind: "item", id: "close",      icon: "󰅖", label: strings.t("context.close"),      shortcut: "Esc" }
      ]
    : (function() {
        var items = [
          { kind: "item", id: "copy",       icon: "󰆏", label: strings.t("context.copy"),       shortcut: "Ctrl+C" }
        ]
        if (root.tesseractAvailable) {
          items.push({ kind: "item", id: "ocr", icon: "󱄽", label: strings.t("context.ocr"), shortcut: "O" })
        }
        items.push(
          { kind: "item", id: "save",       icon: "󰆓", label: strings.t("context.save"),       shortcut: "Ctrl+S" },
          { kind: "item", id: "saveAs",     icon: "󰝰", label: strings.t("context.saveAs"),     shortcut: "Ctrl+Shift+S" },
          { kind: "sep" },
          { kind: "item", id: "draw",       icon: "󰏫", label: root.drawMode ? strings.t("context.stopDraw") : strings.t("context.draw"), shortcut: "D" },
          { kind: "item", id: "beautify",   icon: "󰹉", label: root.beautifyEnabled ? strings.t("context.beautifyOff") : strings.t("context.beautifyOn"), shortcut: "G" },
          { kind: "item", id: "recrop",     icon: "󰆞", label: strings.t("context.recrop"),     shortcut: "R" },
          { kind: "item", id: "newSnip",    icon: "󰐕", label: strings.t("context.newSnip"),    shortcut: "N" },
          { kind: "item", id: "fullscreen", icon: "󰊓", label: strings.t("context.fullscreen"), shortcut: "F" },
          { kind: "sep" },
          { kind: "item", id: "close",      icon: "󰅖", label: strings.t("context.close"),      shortcut: "Esc" }
        )
        return items
      })()

  function _moveMenuHighlight(step) {
    var list = root.contextEntries
    if (!list || list.length === 0) return
    var idx = root.menuHighlight
    for (var i = 0; i < list.length; i++) {
      idx = (idx + step + list.length) % list.length
      if (list[idx].kind === "item") {
        root.menuHighlight = idx
        return
      }
    }
  }

  function _triggerContextAction(actionId) {
    closeContextMenu()
    if (actionId === "copy") requestCopy()
    else if (actionId === "ocr") requestOcrCopy()
    else if (actionId === "save") requestQuickSave()
    else if (actionId === "saveAs") openSaveAs(true)
    else if (actionId === "draw") toggleDrawMode()
    else if (actionId === "beautify") toggleBeautify()
    else if (actionId === "recrop") enterRecrop()
    else if (actionId === "done") _enterPreviewFromSelection()
    else if (actionId === "newSnip") startNewCapture("region")
    else if (actionId === "fullscreen") startNewCapture("fullscreen")
    else if (actionId === "close") dismiss()
  }

  // ------------------------------------------------------------------ timers & processes

  Timer {
    id: countdownTimer
    interval: 1000
    repeat: true
    running: false
    onTriggered: {
      if (root.phase !== "countdown") {
        stop()
        return
      }
      if (root.countdownRemaining <= 1) {
        stop()
        root.countdownRemaining = 0
        root._scheduleGrimCapture(110)
      } else {
        root.countdownRemaining -= 1
      }
    }
  }

  Timer {
    id: captureDelayTimer
    interval: 65
    repeat: false
    running: false
    onTriggered: root._ensureTempDirAndCapture()
  }

  Timer {
    id: feedbackTimer
    interval: 1800
    repeat: false
    running: false
    onTriggered: {
      root.justCopied = false
      root.justCopiedOcr = false
      root.justSaved = false
    }
  }

  Timer {
    id: tooSmallTimer
    interval: 1800
    repeat: false
    running: false
    onTriggered: root.tooSmallHint = false
  }

  Timer {
    id: autoCloseTimer
    interval: 220
    repeat: false
    running: false
    onTriggered: root.dismiss()
  }

  // Resolve standard XDG folders once per overlay instance for quick-place chips.
  Process {
    id: xdgProc
    property var collected: []
    command: [
      "bash", "-c",
      'for k in PICTURES DOWNLOAD DOCUMENTS DESKTOP; do xdg-user-dir "$k" 2>/dev/null || echo ""; done'
    ]
    stdout: SplitParser {
      onRead: function(line) {
        xdgProc.collected.push(line)
      }
    }
    onExited: function() {
      var list = xdgProc.collected || []
      root.xdgDirs = {
        pictures: Model.sanitizeDirectoryPath(list[0] || "", root.homeDir),
        downloads: Model.sanitizeDirectoryPath(list[1] || "", root.homeDir),
        documents: Model.sanitizeDirectoryPath(list[2] || "", root.homeDir),
        desktop: Model.sanitizeDirectoryPath(list[3] || "", root.homeDir)
      }
      root.xdgResolved = true
    }
  }

  // Detect optional tesseract (OCR) & a valid TrueType bold font for ImageMagick `-annotate`.
  Process {
    id: envProbeProc
    property var collected: []
    command: [
      "bash", "-c",
      'command -v tesseract >/dev/null 2>&1 && echo "1" || echo "0"; fc-match -f "%{file}\\n" sans:bold 2>/dev/null || echo ""'
    ]
    stdout: SplitParser {
      onRead: function(line) { envProbeProc.collected.push(line) }
    }
    onExited: function() {
      var list = envProbeProc.collected || []
      root.tesseractAvailable = String(list[0] || "").trim() === "1"
      var fp = String(list[1] || "").trim()
      root.exportFontPath = (fp.charAt(0) === "/" && fp.indexOf("..") === -1) ? fp : ""
      root.envProbed = true
    }
  }

  FileView {
    id: historyReadFile
    path: root.historyManifestPath
    watchChanges: false
    printErrors: false
    onLoaded: root.historyEntries = Model.parseHistoryManifest(text(), root.historyDir)
    onLoadFailed: root.historyEntries = []
  }

  Process {
    id: historyWriteProc
    property string payload: ""
    onStarted: {
      if (stdinEnabled) {
        write(payload)
        payload = ""
        stdinEnabled = false
      }
    }
    onExited: {
      payload = ""
      stdinEnabled = false
    }
  }

  // Query active monitor windows from Hyprland for click-to-snap window capture.
  Process {
    id: hyprWinProc
    property int token: 0
    property string targetOutput: ""
    command: [
      "bash", "-c",
      'printf "%s\\n---SNIP-SPLIT---\\n%s\\n" "$(hyprctl clients -j 2>/dev/null || echo "[]")" "$(hyprctl monitors -j 2>/dev/null || echo "[]")"'
    ]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        if (hyprWinProc.token !== root.sessionToken) return
        var parts = String(text || "").split("\n---SNIP-SPLIT---\n")
        if (parts.length !== 2) return
        root.detectedWindows = Model.parseHyprlandWindows(parts[0], parts[1], hyprWinProc.targetOutput)
      }
    }
  }

  Process {
    id: reopenCopyProc
    property string targetPath: ""
    property int token: 0
    onExited: function(code) {
      if (token !== root.sessionToken) return
      if (code !== 0 || !targetPath) {
        root._notifyError(strings.t("error.capture"))
        root.dismiss()
        return
      }
      root.captureImagePath = targetPath
      if (frozenImage.status === Image.Ready) root._onFrozenImageLoaded()
    }
  }

  Process {
    id: ocrCropProc
    property string targetPath: ""
    property int token: 0
    onExited: function(code) {
      if (token !== root.sessionToken) return
      if (code !== 0 || !targetPath) {
        root._setErrorStatus(strings.t("error.ocr"))
        return
      }
      root._runTesseractOn(targetPath)
    }
  }

  Process {
    id: ocrProc
    property int token: 0
    property string extracted: ""
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: ocrProc.extracted = Model.cleanOcrText(text)
    }
    onRunningChanged: if (running) extracted = ""
    onExited: function(code) {
      if (token !== root.sessionToken) return
      if (code !== 0) {
        root._setErrorStatus(strings.t("error.ocr"))
        return
      }
      if (!extracted) {
        root._setErrorStatus(strings.t("error.ocrEmpty"))
        return
      }
      var ocrText = extracted
      extracted = ""
      ocrCopyProc.token = token
      ocrCopyProc.charCount = ocrText.length
      ocrCopyProc.payload = ocrText
      ocrCopyProc.stdinEnabled = true
      ocrCopyProc.command = ["wl-copy", "--type", "text/plain;charset=utf-8"]
      ocrCopyProc.running = true
    }
  }

  Process {
    id: ocrCopyProc
    property int token: 0
    property int charCount: 0
    property string payload: ""
    onStarted: {
      if (stdinEnabled) {
        write(payload)
        payload = ""
        stdinEnabled = false
      }
    }
    onExited: function(code) {
      payload = ""
      stdinEnabled = false
      if (token !== root.sessionToken) return
      if (code !== 0) {
        root._setErrorStatus(strings.t("error.copy"))
        return
      }
      var cStr = Commons.I18n.formatNumber(charCount)
      root._setSuccessStatus(strings.tn("status.ocrCopied", charCount).arg(cStr), "ocr")
      root._sendNotification(
        strings.t("notify.ocrTitle"),
        strings.tn("notify.ocrBody", charCount).arg(cStr)
      )
      if (root.closeAfterCopy) autoCloseTimer.restart()
    }
  }

  Process {
    id: mktempProc
    command: [
      "bash", "-c",
      'set -e; umask 077; if [[ -n "${XDG_RUNTIME_DIR:-}" && -d "$XDG_RUNTIME_DIR" && ! -L "$XDG_RUNTIME_DIR" ]]; then exec mktemp -d -p "$XDG_RUNTIME_DIR" omarchy-snippet.XXXXXX; fi; exec mktemp -d -t omarchy-snippet.XXXXXX'
    ]
    property string createdDir: ""
    stdout: SplitParser {
      onRead: function(line) {
        var dir = Model.sanitizeDirectoryPath(line, root.homeDir)
        if (dir && dir.indexOf("omarchy-snippet.") !== -1) mktempProc.createdDir = dir
      }
    }
    onRunningChanged: if (running) createdDir = ""
    onExited: function(code) {
      if (code === 0 && createdDir) {
        root.tempDir = createdDir
        if (root.phase === "capturing") {
          if (root.reopenSourcePath) root._copyReopenIntoSession()
          else root._runGrim()
        }
        else root._cleanupTempDir()
      } else {
        root._notifyError(strings.t("error.tempDir"))
        root.dismiss()
      }
    }
  }

  Process {
    id: grimProc
    property string targetPath: ""
    property int token: 0
    onExited: function(code) {
      if (token !== root.sessionToken) return
      if (code !== 0 || !targetPath) {
        root._notifyError(strings.t("error.capture"))
        root.dismiss()
        return
      }
      root.captureImagePath = targetPath
      if (frozenImage.status === Image.Ready) {
        root._onFrozenImageLoaded()
      }
    }
  }

  FileView {
    id: mvgFile
    atomicWrites: true
    preload: false
    watchChanges: false
    printErrors: false
    property string pendingGeom: ""
    property bool pendingFullCrop: false
    property string pendingOutPath: ""
    property string pendingCacheKey: ""
    property string pendingMvgPath: ""
    property var pendingBlurRegions: []
    property var pendingTextAnnots: []
    property int token: 0
    onSaved: {
      if (token !== root.sessionToken || !root.busyAction) return
      root._launchCropExport(pendingOutPath, pendingCacheKey, true, token, {
        fullCrop: pendingFullCrop,
        geom: pendingGeom,
        cropW: root.cropW,
        cropH: root.cropH,
        blurRegions: pendingBlurRegions,
        mvgPath: pendingMvgPath,
        textAnnotations: pendingTextAnnots,
        fontPath: root.exportFontPath,
        beautify: root.beautifyEnabled,
        beautifyPreset: root.beautifyPreset
      })
    }
    onSaveFailed: {
      if (token !== root.sessionToken) return
      root._setErrorStatus(strings.t("error.annotate"))
    }
  }

  Process {
    id: cropProc
    property bool hasDrawings: false
    property string targetPath: ""
    property string cacheKey: ""
    property int token: 0
    property string scriptPayload: ""
    onStarted: {
      if (stdinEnabled) {
        write(scriptPayload)
        scriptPayload = ""
        stdinEnabled = false
      }
    }
    onExited: function(code) {
      scriptPayload = ""
      stdinEnabled = false
      if (token !== root.sessionToken) return
      if (code !== 0 || !targetPath) {
        root._setErrorStatus(strings.t(hasDrawings ? "error.annotate" : "error.crop"))
        return
      }
      root.croppedCachePath = targetPath
      root.croppedCacheKey = cacheKey
      root._dispatchReadyPng(targetPath)
    }
  }

  Process {
    id: copyProc
    property int token: 0
    onExited: function(code) {
      if (token !== root.sessionToken) return
      if (code !== 0) {
        root._setErrorStatus(strings.t("error.copy"))
        return
      }
      var wStr = Commons.I18n.formatNumber(root.cropW)
      var hStr = Commons.I18n.formatNumber(root.cropH)
      if (root.phase === "selecting") {
        root._enterPreviewFromSelection()
      }
      root._recordSessionHistory(root.lastReadyPngPath, "copy")
      root._setSuccessStatus(strings.t("status.copied").arg(wStr).arg(hStr), "copy")
      root._sendNotification(
        strings.t("notify.copiedTitle"),
        strings.t("notify.copiedBody").arg(wStr).arg(hStr)
      )
      if (root.closeAfterCopy) autoCloseTimer.restart()
    }
  }

  Process {
    id: saveProc
    property bool isSaveAs: false
    property bool setDefaultDir: false
    property string targetDir: ""
    property string requestedName: ""
    property string capturedPath: ""
    property int token: 0
    stdout: SplitParser {
      onRead: function(line) {
        var clean = Model.sanitizeDirectoryPath(line, root.homeDir)
        if (clean) saveProc.capturedPath = clean
      }
    }
    onExited: function(code) {
      if (token !== root.sessionToken) return
      if (code === 17 && isSaveAs) {
        root.busyAction = false
        root.pendingAction = ""
        root.pendingSaveAsOverwrite = false
        root.saveAsConflictPath = capturedPath
        root.saveAsError = strings.t("saveAs.exists").arg(Model.sanitizePlainText(requestedName, 120))
        filenameField.forceActiveFocus()
        return
      }
      if (code !== 0 || !capturedPath) {
        var shownDir = Model.displayPath(targetDir, root.homeDir)
        var msg = strings.t("error.save").arg(shownDir)
        if (isSaveAs) {
          root.busyAction = false
          root.pendingAction = ""
          root.pendingSaveAsOverwrite = false
          root.saveAsConflictPath = ""
          root.saveAsError = msg
        } else {
          root._setErrorStatus(msg)
        }
        return
      }
      if (isSaveAs && setDefaultDir && targetDir) {
        root.persistDefaultSaveDir(targetDir)
      }
      var name = Model.sanitizePlainText(Model.basename(capturedPath), 120)
      var pretty = Model.displayPath(capturedPath, root.homeDir)
      if (isSaveAs) {
        root.saveAsOpen = false
        root.folderBrowserOpen = false
        root.saveAsError = ""
        root.saveAsConflictPath = ""
        root.pendingSaveAsOverwrite = false
        root.pendingSaveAsSetDefault = false
        Qt.callLater(function() { keyCatcher.forceActiveFocus() })
      }
      if (root.phase === "selecting") {
        root._enterPreviewFromSelection()
      }
      root._recordSessionHistory(root.lastReadyPngPath || capturedPath, "save")
      root._setSuccessStatus(strings.t("status.saved").arg(name), "save")
      root._sendNotification(
        strings.t("notify.savedTitle"),
        strings.t("notify.savedBody").arg(pretty)
      )
      if (root.closeAfterSave) autoCloseTimer.restart()
    }
  }

  // Hidden probe Image loads the captured PNG while the overlay is still hidden.
  Image {
    id: frozenImage
    visible: false
    cache: false
    asynchronous: false
    source: root.captureImageUrl
    onStatusChanged: {
      if (status === Image.Ready && root.phase === "capturing") {
        root._onFrozenImageLoaded()
      } else if (status === Image.Error && root.phase === "capturing") {
        root._notifyError(strings.t("error.capture"))
        root.dismiss()
      }
    }
  }

  // ------------------------------------------------------------------ countdown pill

  PanelWindow {
    id: countdownWindow
    visible: root.phase === "countdown" && !!root.captureScreen
    screen: root.captureScreen
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    WlrLayershell.namespace: "omarchy-snippet-countdown"
    anchors { top: true }
    // qmllint disable unresolved-type
    margins.top: Commons.Style.bar.sizeHorizontal + Commons.Style.gapsOut * 3
    // qmllint enable unresolved-type
    implicitWidth: countdownCard.implicitWidth
    implicitHeight: countdownCard.implicitHeight

    BorderSurface {
      id: countdownCard
      radius: Commons.Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Commons.Border.surfaceSpec(
        "popups", "border", Commons.Color.popups.border, Math.max(1, Commons.Style.space(2)))
      padding: Commons.Style.spacing.md
      implicitWidth: countdownRow.implicitWidth + contentLeftInset + contentRightInset + Commons.Style.spacing.sm
      implicitHeight: countdownRow.implicitHeight + contentTopInset + contentBottomInset

      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true

      Item {
        id: countdownKeys
        focus: true
        Keys.onEscapePressed: root.dismiss()
      }

      Row {
        id: countdownRow
        anchors.centerIn: parent
        spacing: Commons.Style.spacing.lg

        PlainText {
          text: "󰔛"
          color: Commons.Color.accent
          font.family: Commons.Style.font.family
          font.pixelSize: Commons.Style.font.icon
          anchors.verticalCenter: parent.verticalCenter
        }

        PlainText {
          text: strings.tn("countdown.label", Math.max(1, root.countdownRemaining))
            .arg(Commons.I18n.formatNumber(Math.max(1, root.countdownRemaining)))
          color: Commons.Color.popups.text
          font.family: Commons.Style.font.family
          font.pixelSize: Commons.Style.font.body
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }

        Button {
          text: strings.t("countdown.cancel")
          iconText: "󰅖"
          bordered: true
          verticalPadding: Commons.Style.spacing.xs
          horizontalPadding: Commons.Style.spacing.lg
          onClicked: root.dismiss()
        }
      }
    }
  }

  // ------------------------------------------------------------------ fullscreen overlay

  PanelWindow {
    id: overlay
    visible: (root.phase === "selecting" || root.phase === "preview" || root.phase === "chooseFolder")
      && !!root.captureScreen
    screen: root.captureScreen
    color: "transparent"
    anchors { top: true; left: true; bottom: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "omarchy-snippet"

    onVisibleChanged: {
      if (visible) Qt.callLater(function() { keyCatcher.forceActiveFocus() })
    }

    // Frozen monitor snapshot rendered at exact physical coordinates (never mirrored).
    Image {
      id: backdropImage
      visible: root.phase === "selecting" || root.phase === "preview"
      anchors.fill: parent
      cache: false
      asynchronous: false
      smooth: true
      fillMode: Image.Stretch
      source: visible ? root.captureImageUrl : ""
    }

    // Central keyboard handler when inline text fields do not hold focus.
    Item {
      id: keyCatcher
      anchors.fill: parent
      focus: !root.saveAsOpen && !standaloneFolderPicker.newFolderOpen && !annotationBar.inputActive && !root.textInputOpen

      Keys.onPressed: function(event) {
        if (annotationBar.inputActive || root.textInputOpen) return
        if (root.phase === "chooseFolder") {
          if (event.key === Qt.Key_Escape) {
            if (standaloneFolderPicker.newFolderOpen) standaloneFolderPicker.closeNewFolder()
            else root.dismiss()
            event.accepted = true
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.confirmStandaloneFolder()
            event.accepted = true
          }
          return
        }

        if (root.saveAsOpen) return

        var ctrl = (event.modifiers & Qt.ControlModifier) !== 0
        var shift = (event.modifiers & Qt.ShiftModifier) !== 0

        if (root.menuVisible) {
          if (event.key === Qt.Key_Escape) {
            root.closeContextMenu()
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Down) {
            root._moveMenuHighlight(1)
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Up) {
            root._moveMenuHighlight(-1)
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) {
            var entry = root.contextEntries[root.menuHighlight]
            if (entry && entry.kind === "item") root._triggerContextAction(entry.id)
            event.accepted = true
            return
          }
        }

        if (event.key === Qt.Key_Escape) {
          if (root.phase === "selecting" && root.adjustMode && root.cropW > 0 && root.cropH > 0) {
            root._enterPreviewFromSelection()
          } else {
            root.dismiss()
          }
          event.accepted = true
        } else if (root.phase === "selecting") {
          if (root.adjustMode && root.hasSelection) {
            var step = shift ? 10 : 1
            if (event.key === Qt.Key_Left)  { root._nudgeSelection(-step, 0); event.accepted = true; return }
            if (event.key === Qt.Key_Right) { root._nudgeSelection(step, 0);  event.accepted = true; return }
            if (event.key === Qt.Key_Up)    { root._nudgeSelection(0, -step); event.accepted = true; return }
            if (event.key === Qt.Key_Down)  { root._nudgeSelection(0, step);  event.accepted = true; return }
          }
          if (event.key === Qt.Key_F && !ctrl) {
            root._enterFullscreenFromCurrentCapture()
            event.accepted = true
          } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                     && root.hasSelection && Model.isUsableSelection({ width: root.selW, height: root.selH })) {
            root._enterPreviewFromSelection()
            event.accepted = true
          } else if (ctrl && event.key === Qt.Key_C && root.hasSelection) {
            root.requestCopy()
            event.accepted = true
          } else if (ctrl && shift && event.key === Qt.Key_S && root.hasSelection) {
            root.openSaveAs(true)
            event.accepted = true
          } else if (ctrl && event.key === Qt.Key_S && root.hasSelection) {
            root.requestQuickSave()
            event.accepted = true
          } else if (event.key === Qt.Key_N && !shift) {
            root.startNewCapture("region")
            event.accepted = true
          } else if (event.key === Qt.Key_W && !ctrl) {
            root.windowSnapActive = !root.windowSnapActive
            if (root.windowSnapActive && root.detectedWindows.length === 0) root._queryHyprlandWindows()
            if (!root.windowSnapActive) root.hoveredWindow = null
            event.accepted = true
          }
        } else if (root.phase === "preview") {
          if (ctrl && event.key === Qt.Key_C) {
            root.requestCopy()
            event.accepted = true
          } else if (ctrl && shift && event.key === Qt.Key_S) {
            root.openSaveAs(true)
            event.accepted = true
          } else if (ctrl && event.key === Qt.Key_S) {
            root.requestQuickSave()
            event.accepted = true
          } else if (ctrl && shift && event.key === Qt.Key_Z) {
            root.redoStroke()
            event.accepted = true
          } else if (ctrl && event.key === Qt.Key_Z) {
            root.undoStroke()
            event.accepted = true
          } else if (ctrl && event.key === Qt.Key_Y) {
            root.redoStroke()
            event.accepted = true
          } else if (event.key === Qt.Key_D && !ctrl) {
            root.toggleDrawMode()
            event.accepted = true
          } else if (event.key === Qt.Key_O && !ctrl && root.tesseractAvailable) {
            root.requestOcrCopy()
            event.accepted = true
          } else if (event.key === Qt.Key_G && !ctrl) {
            root.toggleBeautify()
            event.accepted = true
          } else if (root.drawMode && !ctrl && event.key === Qt.Key_P) {
            root.setDrawTool("pen"); event.accepted = true
          } else if (root.drawMode && !ctrl && event.key === Qt.Key_A) {
            root.setDrawTool("arrow"); event.accepted = true
          } else if (root.drawMode && !ctrl && event.key === Qt.Key_B) {
            root.setDrawTool("rect"); event.accepted = true
          } else if (root.drawMode && !ctrl && event.key === Qt.Key_H) {
            root.setDrawTool("highlighter"); event.accepted = true
          } else if (root.drawMode && !ctrl && event.key === Qt.Key_X) {
            root.setDrawTool("blur"); event.accepted = true
          } else if (root.drawMode && !ctrl && event.key === Qt.Key_E) {
            root.setDrawTool("step"); event.accepted = true
          } else if (root.drawMode && !ctrl && event.key === Qt.Key_T) {
            root.setDrawTool("text"); event.accepted = true
          } else if (root.drawMode && event.key === Qt.Key_BracketLeft && !ctrl) {
            root.stepBrushSize(-1)
            event.accepted = true
          } else if (root.drawMode && event.key === Qt.Key_BracketRight && !ctrl) {
            root.stepBrushSize(1)
            event.accepted = true
          } else if (event.key === Qt.Key_N && !shift) {
            root.startNewCapture("region")
            event.accepted = true
          } else if (event.key === Qt.Key_F && !ctrl) {
            root.startNewCapture("fullscreen")
            event.accepted = true
          } else if (event.key === Qt.Key_R && !ctrl) {
            root.enterRecrop()
            event.accepted = true
          }
        }
      }
    }

    // -------------------------------------------------------------- REGION SELECTOR

    Item {
      id: selectLayer
      anchors.fill: parent
      visible: root.phase === "selecting"

      readonly property color scrimColor: Qt.rgba(0, 0, 0, 0.45)
      readonly property bool showCutout: root.hasSelection && root.selW > 0 && root.selH > 0
      readonly property bool showGuides: root.pointerInside && !root.isDragging && !root.adjustMode && !showCutout

      // Show existing annotations in place while adjusting crop so users don't
      // accidentally slice off drawn callouts.
      Canvas {
        id: recropStrokeCanvas
        anchors.fill: parent
        visible: root.adjustMode && root.strokes.length > 0 && root.imagePixelW > 0 && root.imagePixelH > 0
        antialiasing: true
        onPaint: {
          var ctx = getContext("2d")
          root._paintStrokes(ctx, width, height, 0, 0, root.imagePixelW, root.imagePixelH, false)
        }
        onVisibleChanged: if (visible) requestPaint()
        onWidthChanged: if (visible) requestPaint()
        onHeightChanged: if (visible) requestPaint()
      }

      // Full scrim when no box has been started yet
      Rectangle {
        anchors.fill: parent
        visible: !selectLayer.showCutout
        color: selectLayer.scrimColor
      }

      // 4-strip scrim leaves the selected region crisp and completely untinted
      Rectangle {
        visible: selectLayer.showCutout
        x: 0; y: 0
        width: parent.width
        height: Math.max(0, root.selY)
        color: selectLayer.scrimColor
      }
      Rectangle {
        visible: selectLayer.showCutout
        x: 0; y: root.selY + root.selH
        width: parent.width
        height: Math.max(0, parent.height - (root.selY + root.selH))
        color: selectLayer.scrimColor
      }
      Rectangle {
        visible: selectLayer.showCutout
        x: 0; y: root.selY
        width: Math.max(0, root.selX)
        height: Math.max(0, root.selH)
        color: selectLayer.scrimColor
      }
      Rectangle {
        visible: selectLayer.showCutout
        x: root.selX + root.selW; y: root.selY
        width: Math.max(0, parent.width - (root.selX + root.selW))
        height: Math.max(0, root.selH)
        color: selectLayer.scrimColor
      }

      // Click-to-snap Hyprland window highlight preview while hovering before dragging
      Rectangle {
        id: snapHighlight
        visible: selectLayer.showGuides && root.windowSnapActive && root.hoveredWindow !== null
        x: root.hoveredWindow ? root.hoveredWindow.x : 0
        y: root.hoveredWindow ? root.hoveredWindow.y : 0
        width: root.hoveredWindow ? root.hoveredWindow.width : 0
        height: root.hoveredWindow ? root.hoveredWindow.height : 0
        color: Commons.Util.alpha(Commons.Color.accent, 0.14)
        border.width: Math.max(2, Commons.Style.space(2))
        border.color: Commons.Color.accent

        Rectangle {
          visible: root.hoveredWindow !== null && root.hoveredWindow.title !== ""
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.margins: Commons.Style.spacing.md
          radius: Commons.Style.cornerRadius
          color: Commons.Util.alpha(Commons.Color.popups.background, 0.92)
          border.width: 1
          border.color: Commons.Color.accent
          width: Math.min(parent.width - Commons.Style.spacing.lg * 2, snapTitleRow.implicitWidth + Commons.Style.spacing.lg * 2)
          height: snapTitleRow.implicitHeight + Commons.Style.spacing.sm * 2

          Row {
            id: snapTitleRow
            anchors.centerIn: parent
            spacing: Commons.Style.spacing.sm
            PlainText {
              text: "󰖯"
              color: Commons.Color.accent
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.caption
              anchors.verticalCenter: parent.verticalCenter
            }
            PlainText {
              text: root.hoveredWindow ? (root.hoveredWindow.title + " · " + root.hoveredWindow.width + "×" + root.hoveredWindow.height) : ""
              color: Commons.Color.popups.text
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.caption
              font.bold: true
              elide: Text.ElideRight
              width: Math.min(implicitWidth, Commons.Style.space(320))
              anchors.verticalCenter: parent.verticalCenter
            }
          }
        }
      }

      // Whisper-quiet crosshair alignment guides before dragging begins
      Rectangle {
        visible: selectLayer.showGuides
        x: 0
        y: Math.round(root.hoverY)
        width: parent.width
        height: 1
        color: Commons.Util.alpha(Commons.Color.foreground, 0.22)
      }
      Rectangle {
        visible: selectLayer.showGuides
        x: Math.round(root.hoverX)
        y: 0
        width: 1
        height: parent.height
        color: Commons.Util.alpha(Commons.Color.foreground, 0.22)
      }

      // Fullscreen drag surface for starting a new region selection
      MouseArea {
        id: dragSurface
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.CrossCursor
        hoverEnabled: true

        onEntered: root.pointerInside = true
        onExited: root.pointerInside = false

        onPressed: function(mouse) {
          root.hoverX = mouse.x
          root.hoverY = mouse.y
          if (root.menuVisible) {
            root.closeContextMenu()
            return
          }
          if (mouse.button === Qt.RightButton) {
            if (root.adjustMode && root.cropW > 0 && root.cropH > 0) {
              root._enterPreviewFromSelection()
            } else {
              root.dismiss()
            }
            return
          }
          root.tooSmallHint = false
          tooSmallTimer.stop()
          root.activeHandle = "new"
          root.isDragging = true
          root.dragAnchorX = mouse.x
          root.dragAnchorY = mouse.y
          root.selX = mouse.x
          root.selY = mouse.y
          root.selW = 0
          root.selH = 0
          root.hasSelection = true
        }

        onPositionChanged: function(mouse) {
          root.hoverX = mouse.x
          root.hoverY = mouse.y
          root.pointerInside = true
          if (!root.isDragging && !root.adjustMode && root.windowSnapActive) {
            root.hoveredWindow = Model.hitTestWindow(root.detectedWindows, mouse.x, mouse.y)
          }
          if (!root.isDragging || root.activeHandle !== "new") return
          var r = Model.normalizeRect(
            root.dragAnchorX, root.dragAnchorY, mouse.x, mouse.y,
            selectLayer.width, selectLayer.height)
          root.selX = r.x
          root.selY = r.y
          root.selW = r.width
          root.selH = r.height
        }

        onReleased: function(mouse) {
          if (!root.isDragging || root.activeHandle !== "new") return
          root.isDragging = false
          root.activeHandle = ""
          var r = Model.normalizeRect(
            root.dragAnchorX, root.dragAnchorY, mouse.x, mouse.y,
            selectLayer.width, selectLayer.height)
          root.selX = r.x
          root.selY = r.y
          root.selW = r.width
          root.selH = r.height
          if (Model.isUsableSelection(r)) {
            root._enterPreviewFromSelection()
          } else if (root.windowSnapActive && root.hoveredWindow) {
            // Single-click inside a highlighted Hyprland window snaps straight to it
            root.selX = root.hoveredWindow.x
            root.selY = root.hoveredWindow.y
            root.selW = root.hoveredWindow.width
            root.selH = root.hoveredWindow.height
            root.hasSelection = true
            root._enterPreviewFromSelection()
          } else {
            root.hasSelection = false
            root.selW = 0
            root.selH = 0
            root.tooSmallHint = true
            tooSmallTimer.restart()
          }
        }
      }

      // Selection border + optional move/resize handles in adjustMode
      Item {
        id: selectionFrame
        visible: selectLayer.showCutout
        x: root.selX
        y: root.selY
        width: root.selW
        height: root.selH

        // Outer hairline for dark/light contrast behind the accent frame
        Rectangle {
          anchors.fill: parent
          anchors.margins: -1
          color: "transparent"
          border.width: 1
          border.color: Qt.rgba(0, 0, 0, 0.55)
        }

        Rectangle {
          anchors.fill: parent
          color: "transparent"
          border.width: Math.max(2, Commons.Style.space(2))
          border.color: Commons.Color.accent
        }

        // Body drag-to-move + right-click context menu when adjusting an existing crop
        MouseArea {
          anchors.fill: parent
          visible: (root.adjustMode && !root.isDragging) || root.activeHandle === "move"
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          cursorShape: root.activeHandle === "move" ? Qt.ClosedHandCursor : Qt.SizeAllCursor

          onPressed: function(mouse) {
            if (mouse.button === Qt.RightButton) {
              var pt = mapToItem(overlay.contentItem, mouse.x, mouse.y)
              root._updatePixelCropFromSelection()
              root.openContextMenu(pt.x, pt.y)
              return
            }
            if (root.menuVisible) {
              root.closeContextMenu()
              return
            }
            var startPt = mapToItem(selectLayer, mouse.x, mouse.y)
            root.activeHandle = "move"
            root.isDragging = true
            root.dragAnchorX = startPt.x
            root.dragAnchorY = startPt.y
            root.dragStartRect = { x: root.selX, y: root.selY, width: root.selW, height: root.selH }
          }

          onPositionChanged: function(mouse) {
            if (!root.isDragging || root.activeHandle !== "move") return
            var cur = mapToItem(selectLayer, mouse.x, mouse.y)
            var next = Model.adjustRect(
              root.dragStartRect, "move",
              cur.x - root.dragAnchorX, cur.y - root.dragAnchorY,
              selectLayer.width, selectLayer.height)
            root.selX = next.x
            root.selY = next.y
            root.selW = next.width
            root.selH = next.height
          }

          onReleased: {
            if (root.activeHandle !== "move") return
            root.isDragging = false
            root.activeHandle = ""
            root._updatePixelCropFromSelection()
          }
        }

        // 8 tactile resize handles (shown during adjustMode)
        Repeater {
          model: root.adjustMode ? [
            { id: "nw", ax: 0.0, ay: 0.0, cursor: Qt.SizeFDiagCursor },
            { id: "n",  ax: 0.5, ay: 0.0, cursor: Qt.SizeVerCursor   },
            { id: "ne", ax: 1.0, ay: 0.0, cursor: Qt.SizeBDiagCursor },
            { id: "e",  ax: 1.0, ay: 0.5, cursor: Qt.SizeHorCursor   },
            { id: "se", ax: 1.0, ay: 1.0, cursor: Qt.SizeFDiagCursor },
            { id: "s",  ax: 0.5, ay: 1.0, cursor: Qt.SizeVerCursor   },
            { id: "sw", ax: 0.0, ay: 1.0, cursor: Qt.SizeBDiagCursor },
            { id: "w",  ax: 0.0, ay: 0.5, cursor: Qt.SizeHorCursor   }
          ] : []

          delegate: Item {
            required property var modelData
            readonly property int hitSize: Commons.Style.space(16)
            readonly property int knobSize: Commons.Style.space(8)
            width: hitSize
            height: hitSize
            x: Math.round(selectionFrame.width * modelData.ax - hitSize / 2)
            y: Math.round(selectionFrame.height * modelData.ay - hitSize / 2)

            Rectangle {
              anchors.centerIn: parent
              width: knobSize
              height: knobSize
              radius: Math.min(Commons.Style.cornerRadius, Math.round(knobSize / 2))
              color: Commons.Color.popups.background
              border.width: Math.max(2, Commons.Style.space(2))
              border.color: Commons.Color.accent
            }

            MouseArea {
              anchors.fill: parent
              cursorShape: modelData.cursor
              onPressed: function(mouse) {
                root.closeContextMenu()
                var pt = mapToItem(selectLayer, mouse.x, mouse.y)
                root.activeHandle = modelData.id
                root.isDragging = true
                root.dragAnchorX = pt.x
                root.dragAnchorY = pt.y
                root.dragStartRect = { x: root.selX, y: root.selY, width: root.selW, height: root.selH }
              }
              onPositionChanged: function(mouse) {
                if (!root.isDragging || root.activeHandle !== modelData.id) return
                var pt = mapToItem(selectLayer, mouse.x, mouse.y)
                var next = Model.adjustRect(
                  root.dragStartRect, modelData.id,
                  pt.x - root.dragAnchorX, pt.y - root.dragAnchorY,
                  selectLayer.width, selectLayer.height)
                root.selX = next.x
                root.selY = next.y
                root.selW = next.width
                root.selH = next.height
              }
              onReleased: {
                if (root.activeHandle !== modelData.id) return
                root.isDragging = false
                root.activeHandle = ""
                root._updatePixelCropFromSelection()
              }
            }
          }
        }
      }

      // Live pixel dimensions pill near selection top-left
      Rectangle {
        id: dimPill
        visible: selectLayer.showCutout && root.selW >= 4 && root.selH >= 4
        readonly property var mappedPx: Model.logicalToPixelRect(
          { x: root.selX, y: root.selY, width: root.selW, height: root.selH },
          selectLayer.width, selectLayer.height, root.imagePixelW, root.imagePixelH)
        readonly property int gap: Commons.Style.space(6)
        width: dimText.implicitWidth + Commons.Style.spacing.lg * 2
        height: dimText.implicitHeight + Commons.Style.spacing.xs * 2
        radius: Commons.Style.cornerRadius
        color: Commons.Color.tooltip.background
        border.width: 1
        border.color: Commons.Util.alpha(Commons.Color.tooltip.border, 0.5)
        x: Math.round(Model.clamp(root.selX, gap, Math.max(gap, selectLayer.width - width - gap)))
        y: (root.selY >= height + gap * 2)
          ? Math.round(root.selY - height - gap)
          : Math.round(Model.clamp(root.selY + gap, gap, Math.max(gap, selectLayer.height - height - gap)))

        PlainText {
          id: dimText
          anchors.centerIn: parent
          text: root._formatDims(dimPill.mappedPx.width, dimPill.mappedPx.height)
          color: Commons.Color.tooltip.text
          font.family: Commons.Style.font.family
          font.pixelSize: Commons.Style.font.caption
          font.bold: true
        }
      }

      // Top-center floating mode pill (hidden while actively dragging)
      Column {
        id: topModeBar
        visible: !root.isDragging
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Commons.Style.bar.sizeHorizontal + Commons.Style.gapsOut * 3
        spacing: Commons.Style.spacing.sm

        LayoutMirroring.enabled: Commons.I18n.rightToLeft
        LayoutMirroring.childrenInherit: true

        BorderSurface {
          anchors.horizontalCenter: parent.horizontalCenter
          radius: Commons.Style.cornerRadius
          color: Commons.Color.popups.background
          borderSpec: Commons.Border.surfaceSpec(
            "popups", "border", Commons.Color.popups.border, Math.max(1, Commons.Style.space(2)))
          padding: Commons.Style.spacing.sm
          implicitWidth: modeButtons.implicitWidth + contentLeftInset + contentRightInset
          implicitHeight: modeButtons.implicitHeight + contentTopInset + contentBottomInset

          MouseArea { anchors.fill: parent; onPressed: function(e) { e.accepted = true } }

          Row {
            id: modeButtons
            anchors.centerIn: parent
            spacing: Commons.Style.spacing.xs

            Button {
              visible: !root.adjustMode
              iconText: "󰩬"
              text: strings.t("select.region")
              selected: !root.windowSnapActive
              verticalPadding: Commons.Style.spacing.xs
              horizontalPadding: Commons.Style.spacing.lg
              onClicked: {
                root.windowSnapActive = false
                root.hoveredWindow = null
              }
            }

            Button {
              visible: !root.adjustMode
              iconText: "󰖯"
              text: strings.t("select.windowSnap")
              selected: root.windowSnapActive
              tooltipText: Model.neutralizeMarkup(strings.t("select.windowSnapTip"))
              verticalPadding: Commons.Style.spacing.xs
              horizontalPadding: Commons.Style.spacing.lg
              onClicked: {
                root.windowSnapActive = !root.windowSnapActive
                if (root.windowSnapActive && root.detectedWindows.length === 0) root._queryHyprlandWindows()
                if (!root.windowSnapActive) root.hoveredWindow = null
              }
            }

            Button {
              visible: !root.adjustMode
              iconText: "󰊓"
              text: strings.t("select.fullscreen")
              verticalPadding: Commons.Style.spacing.xs
              horizontalPadding: Commons.Style.spacing.lg
              onClicked: root._enterFullscreenFromCurrentCapture()
            }

            Button {
              visible: root.adjustMode
              iconText: "󰄬"
              text: strings.t("select.done")
              selected: true
              verticalPadding: Commons.Style.spacing.xs
              horizontalPadding: Commons.Style.spacing.lg
              onClicked: root._enterPreviewFromSelection()
            }

            Button {
              visible: root.adjustMode
              iconText: "󰆏"
              text: strings.t("preview.copy")
              verticalPadding: Commons.Style.spacing.xs
              horizontalPadding: Commons.Style.spacing.lg
              onClicked: root.requestCopy()
            }

            Button {
              visible: root.adjustMode
              iconText: "󰆓"
              text: strings.t("preview.save")
              verticalPadding: Commons.Style.spacing.xs
              horizontalPadding: Commons.Style.spacing.lg
              onClicked: root.requestQuickSave()
            }

            Button {
              visible: root.adjustMode
              iconText: "󰐕"
              text: strings.t("preview.new")
              verticalPadding: Commons.Style.spacing.xs
              horizontalPadding: Commons.Style.spacing.lg
              onClicked: root.startNewCapture("region")
            }

            Button {
              iconText: "󰅖"
              tooltipText: Model.neutralizeMarkup(strings.t("select.cancel"))
              verticalPadding: Commons.Style.spacing.xs
              horizontalPadding: Commons.Style.spacing.md
              onClicked: {
                if (root.adjustMode && root.cropW > 0 && root.cropH > 0)
                  root._enterPreviewFromSelection()
                else
                  root.dismiss()
              }
            }
          }
        }

        Rectangle {
          anchors.horizontalCenter: parent.horizontalCenter
          width: selectHintText.implicitWidth + Commons.Style.spacing.xl * 2
          height: selectHintText.implicitHeight + Commons.Style.spacing.xs * 2
          radius: Commons.Style.cornerRadius
          color: Commons.Util.alpha(Commons.Color.popups.background, 0.90)
          border.width: root.tooSmallHint ? 1 : 0
          border.color: Commons.Color.accent

          PlainText {
            id: selectHintText
            anchors.centerIn: parent
            text: root.adjustMode
              ? strings.t("select.adjustHint")
              : (root.tooSmallHint ? strings.t("select.tooSmallHint") : strings.t("select.hint"))
            color: root.tooSmallHint
              ? Commons.Color.accent
              : Commons.Util.alpha(Commons.Color.popups.text, 0.84)
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.caption
            font.bold: root.tooSmallHint
          }
        }
      }
    }

    // -------------------------------------------------------------- PREVIEW WINDOW

    Item {
      id: previewLayer
      anchors.fill: parent
      visible: root.phase === "preview"

      Rectangle {
        anchors.fill: parent
        color: Commons.Color.menu.scrim
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: {
          if (root.menuVisible) {
            root.closeContextMenu()
          } else if (root.saveAsOpen) {
            root.closeSaveAs()
          } else {
            root.dismiss()
          }
        }
      }

      readonly property real displayScale: Math.max(1, overlay.devicePixelRatio || 1)
      readonly property int chromeExtraW: Commons.Style.spacing.panelPadding * 2 + Commons.Style.space(28)
      readonly property int chromeExtraH: toolbarRow.implicitHeight
        + statusRow.implicitHeight
        + (root.drawMode ? annotationBar.implicitHeight + Commons.Style.spacing.lg : 0)
        + (root.beautifyEnabled ? beautifyBar.implicitHeight + Commons.Style.spacing.lg : 0)
        + (root.saveAsOpen ? saveAsBox.implicitHeight + Commons.Style.spacing.lg : 0)
        + Commons.Style.spacing.panelPadding * 2
        + Commons.Style.spacing.lg * 3
        + Commons.Style.space(28)
      readonly property int minCardW: Math.max(
        Commons.Style.space(root.saveAsOpen ? 760 : 620),
        root.drawMode ? Math.ceil(annotationBar.implicitWidth + Commons.Style.spacing.xxl * 2 + Commons.Style.space(16)) : 0,
        Math.ceil(toolbarLeftRow.implicitWidth + toolbarButtonsRow.implicitWidth + Commons.Style.space(48) + Commons.Style.spacing.xxl * 2))
      readonly property int minCardH: root.folderBrowserOpen
        ? Commons.Style.space(520)
        : (root.saveAsOpen ? Commons.Style.space(360) : (root.drawMode ? Commons.Style.space(340) : Commons.Style.space(280)))
      readonly property var cardSize: Model.computePreviewCardSize(
        Math.round(root.cropW / displayScale), Math.round(root.cropH / displayScale),
        overlay.width, overlay.height,
        chromeExtraW, chromeExtraH,
        minCardW, minCardH)

      BorderSurface {
        id: previewCard
        anchors.centerIn: parent
        width: previewLayer.cardSize.width
        height: previewLayer.cardSize.height
        radius: Commons.Style.cornerRadius
        color: Commons.Color.popups.background
        borderSpec: Commons.Border.surfaceSpec(
          "popups", "border", Commons.Color.popups.border, Math.max(1, Commons.Style.space(2)))
        padding: Commons.Style.spacing.xxl

        LayoutMirroring.enabled: Commons.I18n.rightToLeft
        LayoutMirroring.childrenInherit: true

        property real reveal: root.phase === "preview" ? 1 : 0
        Behavior on reveal {
          NumberAnimation {
            duration: Commons.Style.duration(180)
            easing.type: Easing.Bezier
            easing.bezierCurve: Commons.Style.easeOut
          }
        }
        opacity: reveal
        scale: 0.96 + 0.04 * reveal

        // Absorb clicks on card chrome so they don't dismiss via scrim
        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          onPressed: function(mouse) {
            if (root.menuVisible) root.closeContextMenu()
            mouse.accepted = true
          }
        }

        ColumnLayout {
          anchors.fill: parent
          anchors.topMargin: previewCard.contentTopInset
          anchors.rightMargin: previewCard.contentRightInset
          anchors.bottomMargin: previewCard.contentBottomInset
          anchors.leftMargin: previewCard.contentLeftInset
          spacing: Commons.Style.spacing.lg

          // ---- Top toolbar (Windows Snipping Tool style)
          RowLayout {
            id: toolbarRow
            Layout.fillWidth: true
            spacing: Commons.Style.spacing.md

            Row {
              id: toolbarLeftRow
              spacing: Commons.Style.spacing.md
              Layout.alignment: Qt.AlignVCenter

              PlainText {
                text: "󰆐"
                color: Commons.Color.accent
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.icon
                anchors.verticalCenter: parent.verticalCenter
              }

              PlainText {
                text: strings.t("preview.title")
                color: Commons.Color.popups.text
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.subtitle
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                radius: Commons.Style.cornerRadius
                color: Commons.Util.alpha(Commons.Color.popups.text, 0.08)
                width: cardDimText.implicitWidth + Commons.Style.spacing.md * 2
                height: cardDimText.implicitHeight + Commons.Style.spacing.xxs * 2

                PlainText {
                  id: cardDimText
                  anchors.centerIn: parent
                  text: root._formatDims(root.cropW, root.cropH)
                  color: Commons.Util.alpha(Commons.Color.popups.text, 0.72)
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.caption
                }
              }
            }

            Item { Layout.fillWidth: true }

            Row {
              id: toolbarButtonsRow
              spacing: Commons.Style.spacing.xs
              Layout.alignment: Qt.AlignVCenter

              Button {
                iconText: "󰐕"
                text: strings.t("preview.new")
                tooltipText: Model.neutralizeMarkup(strings.t("preview.newTooltip"))
                verticalPadding: Commons.Style.spacing.xs
                horizontalPadding: Commons.Style.spacing.md
                onClicked: root.startNewCapture("region")
              }

              Button {
                iconText: "󰆞"
                text: strings.t("preview.recrop")
                tooltipText: Model.neutralizeMarkup(strings.t("preview.recropTooltip"))
                verticalPadding: Commons.Style.spacing.xs
                horizontalPadding: Commons.Style.spacing.md
                onClicked: root.enterRecrop()
              }

              Button {
                iconText: "󰏫"
                text: strings.t("preview.draw")
                selected: root.drawMode
                active: !root.drawMode && root.strokes.length > 0
                tooltipText: Model.neutralizeMarkup(root.strokes.length > 0 ? strings.t("preview.drawTooltip") + " — " + strings.tn("draw.strokeCount", root.strokes.length).arg(Commons.I18n.formatNumber(root.strokes.length)) : strings.t("preview.drawTooltip"))
                verticalPadding: Commons.Style.spacing.xs
                horizontalPadding: Commons.Style.spacing.md
                onClicked: root.toggleDrawMode()
              }

              Button {
                iconText: "󰹉"
                text: strings.t("preview.beautify")
                selected: root.beautifyEnabled
                tooltipText: Model.neutralizeMarkup(strings.t("preview.beautifyTooltip"))
                verticalPadding: Commons.Style.spacing.xs
                horizontalPadding: Commons.Style.spacing.md
                onClicked: root.toggleBeautify()
              }

              Button {
                visible: root.tesseractAvailable
                iconText: root.justCopiedOcr ? "󰄬" : "󱄽"
                text: strings.t("preview.ocr")
                tooltipText: Model.neutralizeMarkup(strings.t("preview.ocrTooltip"))
                active: root.justCopiedOcr
                enabled: !root.busyAction
                verticalPadding: Commons.Style.spacing.xs
                horizontalPadding: Commons.Style.spacing.md
                onClicked: root.requestOcrCopy()
              }

              Button {
                iconText: root.justCopied ? "󰄬" : "󰆏"
                text: strings.t("preview.copy")
                tooltipText: Model.neutralizeMarkup(strings.t("preview.copyTooltip"))
                bordered: true
                active: root.justCopied
                enabled: !root.busyAction
                verticalPadding: Commons.Style.spacing.xs
                horizontalPadding: Commons.Style.spacing.md
                onClicked: root.requestCopy()
              }

              Button {
                iconText: root.justSaved ? "󰄬" : "󰆓"
                text: strings.t("preview.save")
                tooltipText: Model.neutralizeMarkup(strings.t("preview.saveTooltip"))
                bordered: true
                active: root.justSaved
                enabled: !root.busyAction
                verticalPadding: Commons.Style.spacing.xs
                horizontalPadding: Commons.Style.spacing.md
                onClicked: root.requestQuickSave()
              }

              Button {
                iconText: "󰝰"
                text: strings.t("preview.saveAs")
                tooltipText: Model.neutralizeMarkup(strings.t("preview.saveAsTooltip"))
                selected: root.saveAsOpen
                enabled: !root.busyAction
                verticalPadding: Commons.Style.spacing.xs
                horizontalPadding: Commons.Style.spacing.md
                onClicked: {
                  if (root.saveAsOpen) root.closeSaveAs()
                  else root.openSaveAs(true)
                }
              }

              Button {
                iconText: "󰅖"
                tooltipText: Model.neutralizeMarkup(strings.t("preview.closeTooltip"))
                verticalPadding: Commons.Style.spacing.xs
                horizontalPadding: Commons.Style.spacing.sm
                onClicked: root.dismiss()
              }
            }
          }

          // ---- Optional inline annotation toolbar (7 tools, colors, thickness, undo/redo/clear)
          AnnotationBar {
            id: annotationBar
            visible: root.drawMode
            Layout.fillWidth: true
            strings: root.i18nStrings
            activeTool: root.drawTool
            brushColor: root.brushColor
            brushSize: root.brushSize
            nextStep: root.nextStepNumber
            canUndo: root.undoHistory.length > 0
            canRedo: root.redoHistory.length > 0
            strokeCount: root.strokes.length
            onToolPicked: function(tid) { root.setDrawTool(tid) }
            onColorPicked: function(hex) { root.setBrushColor(hex) }
            onSizePicked: function(px) { root.setBrushSize(px) }
            onUndoRequested: root.undoStroke()
            onRedoRequested: root.redoStroke()
            onClearRequested: root.clearStrokes()
            onFocusReturned: Qt.callLater(function() { keyCatcher.forceActiveFocus() })
          }

          // ---- Optional inline Beautify backdrop preset strip
          Rectangle {
            id: beautifyBar
            visible: root.beautifyEnabled
            Layout.fillWidth: true
            implicitHeight: visible ? (beautifyRow.implicitHeight + Commons.Style.spacing.sm * 2) : 0
            radius: Commons.Style.cornerRadius
            color: Commons.Util.alpha(Commons.Color.popups.text, 0.04)
            border.width: 1
            border.color: Commons.Util.alpha(Commons.Color.accent, 0.30)

            RowLayout {
              id: beautifyRow
              anchors.fill: parent
              anchors.leftMargin: Commons.Style.spacing.lg
              anchors.rightMargin: Commons.Style.spacing.lg
              spacing: Commons.Style.spacing.md

              PlainText {
                text: "󰹉  " + strings.t("beautify.backdropLabel")
                color: Commons.Util.alpha(Commons.Color.popups.text, 0.78)
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.caption
                font.bold: true
                Layout.alignment: Qt.AlignVCenter
              }

              Row {
                spacing: Commons.Style.spacing.xs
                Layout.alignment: Qt.AlignVCenter
                Repeater {
                  model: Model.BEAUTIFY_PRESETS
                  delegate: Rectangle {
                    required property var modelData
                    readonly property bool picked: root.beautifyPreset === modelData.id
                    height: Commons.Style.space(22)
                    width: presetLblRow.implicitWidth + Commons.Style.space(12)
                    radius: Commons.Style.cornerRadius
                    color: picked
                      ? Commons.Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent)
                      : (bpMouse.containsMouse ? Commons.Style.hoverFill : "transparent")
                    border.width: picked ? 1.5 : 1
                    border.color: picked ? Commons.Color.accent : Commons.Util.alpha(Commons.Color.popups.text, 0.16)

                    Row {
                      id: presetLblRow
                      anchors.centerIn: parent
                      spacing: Commons.Style.space(5)
                      Rectangle {
                        width: Commons.Style.space(11)
                        height: Commons.Style.space(11)
                        radius: 2
                        anchors.verticalCenter: parent.verticalCenter
                        gradient: Gradient {
                          GradientStop { position: 0.0; color: modelData.from }
                          GradientStop { position: 1.0; color: modelData.to }
                        }
                        border.width: 1
                        border.color: Qt.rgba(1, 1, 1, 0.25)
                      }
                      PlainText {
                        text: modelData.label
                        color: Commons.Color.popups.text
                        font.family: Commons.Style.font.family
                        font.pixelSize: Commons.Style.font.caption
                        font.bold: picked
                        anchors.verticalCenter: parent.verticalCenter
                      }
                    }

                    MouseArea {
                      id: bpMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onClicked: root.setBeautifyPreset(modelData.id)
                    }
                  }
                }
              }

              Item { Layout.fillWidth: true }

              PlainText {
                text: strings.t("beautify.hint")
                color: Commons.Util.alpha(Commons.Color.popups.text, 0.56)
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.caption
                Layout.alignment: Qt.AlignVCenter
              }
            }
          }

          // ---- Optional inline Save As drawer with graphical FolderPicker
          Rectangle {
            id: saveAsBox
            visible: root.saveAsOpen
            Layout.fillWidth: true
            implicitHeight: saveAsCol.implicitHeight + Commons.Style.spacing.lg * 2
            radius: Commons.Style.cornerRadius
            color: Commons.Util.alpha(Commons.Color.popups.text, 0.04)
            border.width: 1
            border.color: Commons.Util.alpha(Commons.Color.popups.text, 0.16)

            ColumnLayout {
              id: saveAsCol
              anchors.fill: parent
              anchors.margins: Commons.Style.spacing.lg
              spacing: Commons.Style.spacing.md

              RowLayout {
                Layout.fillWidth: true
                spacing: Commons.Style.spacing.md

                ColumnLayout {
                  Layout.fillWidth: true
                  Layout.preferredWidth: 5
                  Layout.minimumWidth: Commons.Style.space(220)
                  Layout.alignment: Qt.AlignBottom
                  spacing: Commons.Style.spacing.xs

                  PlainText {
                    text: strings.t("saveAs.filenameLabel")
                    color: Commons.Util.alpha(Commons.Color.popups.text, 0.72)
                    font.family: Commons.Style.font.family
                    font.pixelSize: Commons.Style.font.caption
                  }

                  TextField {
                    id: filenameField
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(implicitHeight, browseBtn.implicitHeight)
                    foreground: Commons.Color.popups.text
                    placeholderText: strings.t("saveAs.filenamePlaceholder")
                    verticalPadding: Commons.Style.spacing.sm
                    onTextEdited: {
                      root.saveAsError = ""
                      root.saveAsConflictPath = ""
                    }
                    onAccepted: root.submitSaveAs(false)
                    Keys.onEscapePressed: root.closeSaveAs()
                  }
                }

                ColumnLayout {
                  Layout.fillWidth: true
                  Layout.preferredWidth: 6
                  Layout.minimumWidth: Commons.Style.space(180)
                  Layout.alignment: Qt.AlignBottom
                  spacing: Commons.Style.spacing.xs

                  PlainText {
                    text: strings.t("saveAs.folderLabel")
                    color: Commons.Util.alpha(Commons.Color.popups.text, 0.72)
                    font.family: Commons.Style.font.family
                    font.pixelSize: Commons.Style.font.caption
                  }

                  RowLayout {
                    Layout.fillWidth: true
                    spacing: Commons.Style.spacing.xs

                    TextField {
                      id: folderField
                      Layout.fillWidth: true
                      Layout.preferredHeight: Math.max(implicitHeight, browseBtn.implicitHeight)
                      foreground: Commons.Color.popups.text
                      placeholderText: strings.t("saveAs.folderPlaceholder")
                      verticalPadding: Commons.Style.spacing.sm
                      onTextEdited: {
                        root.saveAsError = ""
                        root.saveAsConflictPath = ""
                        if (root._syncingFolderField) return
                        var typed = Model.sanitizeDirectoryPath(text, root.homeDir)
                        if (typed) saveAsFolderPicker.currentPath = typed
                      }
                      onAccepted: root.submitSaveAs(false)
                      Keys.onEscapePressed: root.closeSaveAs()
                    }

                    Button {
                      id: browseBtn
                      iconText: "󰉖"
                      text: strings.t("saveAs.browse")
                      selected: root.folderBrowserOpen
                      bordered: !root.folderBrowserOpen
                      tooltipText: Model.neutralizeMarkup(strings.t("saveAs.browseTooltip"))
                      onClicked: {
                        var typed = Model.sanitizeDirectoryPath(folderField.text, root.homeDir)
                        if (typed) saveAsFolderPicker.currentPath = typed
                        root.folderBrowserOpen = !root.folderBrowserOpen
                      }
                    }
                  }
                }

                Row {
                  Layout.alignment: Qt.AlignBottom
                  spacing: Commons.Style.spacing.xs

                  Button {
                    iconText: "󰆓"
                    text: strings.t("saveAs.confirm")
                    bordered: true
                    selected: true
                    enabled: !root.busyAction
                    onClicked: root.submitSaveAs(false)
                  }

                  Button {
                    text: strings.t("saveAs.cancel")
                    onClicked: root.closeSaveAs()
                  }
                }
              }

              // Expandable graphical folder browser
              PanelSeparator {
                visible: root.folderBrowserOpen
                Layout.fillWidth: true
                foreground: Commons.Color.popups.text
              }

              FolderPicker {
                id: saveAsFolderPicker
                visible: root.folderBrowserOpen
                Layout.fillWidth: true
                strings: root.i18nStrings
                homeDir: root.homeDir
                defaultSaveDir: root.defaultSaveDir
                xdgDirs: root.xdgDirs
                listHeight: Math.min(Commons.Style.space(184), Math.max(Commons.Style.space(120), Math.round(overlay.height * 0.22)))
                onPathPicked: function(absPath) {
                  root.saveAsError = ""
                  root.saveAsConflictPath = ""
                  root._syncingFolderField = true
                  folderField.text = Model.displayPath(absPath, root.homeDir)
                  root._syncingFolderField = false
                }
              }

              // Compact "Use as default folder" toggle when a custom path is active or browsing
              RowLayout {
                visible: root.folderBrowserOpen
                  || (Model.sanitizeDirectoryPath(folderField.text, root.homeDir) !== ""
                      && Model.sanitizeDirectoryPath(folderField.text, root.homeDir) !== root.defaultSaveDir)
                Layout.fillWidth: true
                spacing: Commons.Style.spacing.md

                Item {
                  Layout.fillWidth: true
                  implicitHeight: defaultToggleRow.implicitHeight

                  Row {
                    id: defaultToggleRow
                    spacing: Commons.Style.spacing.md
                    anchors.verticalCenter: parent.verticalCenter

                    ToggleSwitch {
                      checked: root.saveAsSetDefault
                      foreground: Commons.Color.popups.text
                      accent: Commons.Color.accent
                      interactive: false
                      anchors.verticalCenter: parent.verticalCenter
                    }

                    PlainText {
                      text: strings.t("saveAs.setDefault")
                      color: Commons.Util.alpha(Commons.Color.popups.text, 0.78)
                      font.family: Commons.Style.font.family
                      font.pixelSize: Commons.Style.font.caption
                      anchors.verticalCenter: parent.verticalCenter
                    }
                  }

                  MouseArea {
                    anchors.fill: defaultToggleRow
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.saveAsSetDefault = !root.saveAsSetDefault
                  }
                }
              }

              // Inline validation error or overwrite confirmation bar
              RowLayout {
                visible: root.saveAsError !== ""
                Layout.fillWidth: true
                spacing: Commons.Style.spacing.md

                PlainText {
                  text: "󰗖"
                  color: Commons.Color.urgent
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.bodySmall
                  Layout.alignment: Qt.AlignVCenter
                }

                PlainText {
                  Layout.fillWidth: true
                  Layout.alignment: Qt.AlignVCenter
                  text: root.saveAsError
                  color: Commons.Color.urgent
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.caption
                  wrapMode: Text.WordWrap
                }

                Button {
                  visible: root.saveAsConflictPath !== ""
                  iconText: "󰆓"
                  text: strings.t("saveAs.replace")
                  foreground: Commons.Color.urgent
                  accent: Commons.Color.urgent
                  bordered: true
                  enabled: !root.busyAction
                  verticalPadding: Commons.Style.spacing.xxs
                  horizontalPadding: Commons.Style.spacing.lg
                  onClicked: root.submitSaveAs(true)
                }
              }
            }
          }

          // ---- Framed screenshot canvas (draw with left-drag in Draw mode; right-click anywhere to copy / save)
          Rectangle {
            id: canvasWell
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: Commons.Style.space(120)
            radius: Commons.Style.cornerRadius
            color: Commons.Util.alpha(Commons.Color.popups.text, 0.04)
            border.width: 1
            border.color: root.drawMode
              ? Commons.Util.alpha(Commons.Color.accent, 0.45)
              : Commons.Util.alpha(Commons.Color.popups.text, 0.14)
            clip: true

            // Keep spatial screenshot and drawing coordinates unmirrored in RTL locales.
            LayoutMirroring.enabled: false
            LayoutMirroring.childrenInherit: true

            // Outer matte MouseArea keeps right-click Copy/Save working around the image frame.
            MouseArea {
              anchors.fill: parent
              acceptedButtons: Qt.LeftButton | Qt.RightButton
              cursorShape: Qt.ArrowCursor
              onPressed: function(mouse) {
                if (mouse.button === Qt.RightButton) {
                  var pt = mapToItem(overlay.contentItem, mouse.x, mouse.y)
                  root.openContextMenu(pt.x, pt.y)
                } else if (root.menuVisible) {
                  root.closeContextMenu()
                } else if (annotationBar.customColorOpen) {
                  annotationBar.closeCustomColor()
                }
              }
            }

            // Live Beautify gradient backdrop preview behind the screenshot
            Rectangle {
              id: beautifyBackdrop
              visible: root.beautifyEnabled && previewImage.paintedWidth > 0 && previewImage.paintedHeight > 0
              readonly property var presetObj: Model.findBeautifyPreset(root.beautifyPreset)
              readonly property real padPx: Math.max(14, Math.min(36, Math.min(previewImage.paintedWidth, previewImage.paintedHeight) * 0.08))
              x: Math.max(4, strokeCanvas.x - padPx)
              y: Math.max(4, strokeCanvas.y - padPx)
              width: Math.min(parent.width - 8, strokeCanvas.width + padPx * 2)
              height: Math.min(parent.height - 8, strokeCanvas.height + padPx * 2)
              radius: Math.max(6, Commons.Style.cornerRadius)
              gradient: Gradient {
                GradientStop { position: 0.0; color: beautifyBackdrop.presetObj.from }
                GradientStop { position: 1.0; color: beautifyBackdrop.presetObj.to }
              }
              border.width: 1
              border.color: Qt.rgba(1, 1, 1, 0.14)

              // Soft drop shadow rectangle under the framed shot
              Rectangle {
                x: (strokeCanvas.x - beautifyBackdrop.x) + 2
                y: (strokeCanvas.y - beautifyBackdrop.y) + 8
                width: strokeCanvas.width - 4
                height: strokeCanvas.height
                radius: 8
                color: Qt.rgba(0, 0, 0, 0.42)
              }
            }

            Image {
              id: previewImage
              anchors.fill: parent
              anchors.margins: root.beautifyEnabled ? Commons.Style.space(34) : Commons.Style.spacing.lg
              cache: false
              asynchronous: false
              smooth: true
              mipmap: true
              fillMode: Image.PreserveAspectFit
              source: root.phase === "preview" ? root.captureImageUrl : ""
              sourceClipRect: (root.cropW > 0 && root.cropH > 0)
                ? Qt.rect(root.cropX, root.cropY, root.cropW, root.cropH)
                : Qt.rect(0, 0, 0, 0)
            }

            // Live vector stroke overlay pinned exactly to the painted image rect
            Canvas {
              id: strokeCanvas
              visible: previewImage.paintedWidth > 0 && previewImage.paintedHeight > 0
              x: previewImage.x + (previewImage.width - previewImage.paintedWidth) / 2
              y: previewImage.y + (previewImage.height - previewImage.paintedHeight) / 2
              width: Math.max(0, previewImage.paintedWidth)
              height: Math.max(0, previewImage.paintedHeight)
              antialiasing: true
              clip: true

              onPaint: {
                var ctx = getContext("2d")
                root._paintStrokes(ctx, width, height, root.cropX, root.cropY, root.cropW, root.cropH, true)
              }
              onWidthChanged: if (visible) requestPaint()
              onHeightChanged: if (visible) requestPaint()

              MouseArea {
                id: drawMouse
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                hoverEnabled: true
                cursorShape: root.drawMode ? Qt.CrossCursor : Qt.ArrowCursor

                onEntered: root.drawCursorInside = true
                onExited: root.drawCursorInside = false

                onPressed: function(mouse) {
                  root.drawCursorX = mouse.x
                  root.drawCursorY = mouse.y
                  if (mouse.button === Qt.RightButton) {
                    if (root.activeStroke) {
                      root.activeStroke = null
                      root._repaintStrokeCanvases()
                    }
                    var pt = mapToItem(overlay.contentItem, mouse.x, mouse.y)
                    root.openContextMenu(pt.x, pt.y)
                    return
                  }
                  if (root.menuVisible) {
                    root.closeContextMenu()
                    return
                  }
                  if (annotationBar.customColorOpen) {
                    annotationBar.closeCustomColor()
                  }
                  if (!root.drawMode) return
                  var shift = (mouse.modifiers & Qt.ShiftModifier) !== 0
                  root.beginStroke(mouse.x, mouse.y, shift)
                }

                onPositionChanged: function(mouse) {
                  root.drawCursorX = mouse.x
                  root.drawCursorY = mouse.y
                  root.drawCursorInside = true
                  if (!root.drawMode || !root.activeStroke) return
                  var shift = (mouse.modifiers & Qt.ShiftModifier) !== 0
                  root.extendStroke(mouse.x, mouse.y, shift)
                }

                onReleased: function(mouse) {
                  if (mouse.button === Qt.LeftButton && root.activeStroke) {
                    root.finishStroke()
                  }
                }

                onCanceled: {
                  if (root.activeStroke) {
                    root.activeStroke = null
                    root._repaintStrokeCanvases()
                  }
                }
              }

              // Live scaled brush size preview ring under the pointer in Draw mode
              Rectangle {
                visible: root.drawMode && (root.drawTool === "pen" || root.drawTool === "highlighter") && root.drawCursorInside && !root.menuVisible && !root.textInputOpen && root.cropW > 0
                readonly property real toolMul: root.drawTool === "highlighter" ? 3.2 : 1.0
                readonly property real visualDiam: Math.max(
                  6,
                  Math.round(root.brushSize * toolMul * previewLayer.displayScale * (strokeCanvas.width / Math.max(1, root.cropW))))
                width: visualDiam
                height: visualDiam
                radius: width / 2
                x: Math.round(root.drawCursorX - width / 2)
                y: Math.round(root.drawCursorY - height / 2)
                color: Commons.Util.alpha(Qt.color(root.brushColor), root.drawTool === "highlighter" ? 0.24 : 0.28)
                border.width: 1
                border.color: root.brushColor

                Rectangle {
                  anchors.fill: parent
                  anchors.margins: -1
                  radius: width / 2
                  color: "transparent"
                  border.width: 1
                  border.color: Qt.rgba(0, 0, 0, 0.45)
                }
              }

              // Inline floating text input for Text annotation tool (Enter commits, Esc cancels)
              Rectangle {
                visible: root.textInputOpen
                x: root.textInputLocalX
                y: root.textInputLocalY
                width: Math.min(Math.max(Commons.Style.space(180), inlineTextField.implicitWidth + Commons.Style.space(22)), Math.max(Commons.Style.space(120), strokeCanvas.width - x - 4))
                height: inlineTextField.implicitHeight + Commons.Style.space(4)
                radius: Commons.Style.cornerRadius
                color: Commons.Util.alpha(Commons.Color.popups.background, 0.94)
                border.width: 1.5
                border.color: root.brushColor

                TextField {
                  id: inlineTextField
                  anchors.fill: parent
                  anchors.margins: 2
                  foreground: Commons.Color.popups.text
                  placeholderText: strings.t("tool.textPlaceholder")
                  maximumLength: Model.MAX_TEXT_LENGTH
                  font.pixelSize: Commons.Style.font.bodySmall
                  font.bold: true
                  verticalPadding: Commons.Style.spacing.xxs
                  onAccepted: root.commitTextInput()
                  Keys.onEscapePressed: root.closeTextInput()
                }
              }
            }

            // Crisp hairline around the painted image so dark shots stay separated
            Rectangle {
              visible: previewImage.paintedWidth > 0 && previewImage.paintedHeight > 0
              x: previewImage.x + (previewImage.width - previewImage.paintedWidth) / 2 - 1
              y: previewImage.y + (previewImage.height - previewImage.paintedHeight) / 2 - 1
              width: previewImage.paintedWidth + 2
              height: previewImage.paintedHeight + 2
              color: "transparent"
              border.width: 1
              border.color: Commons.Util.alpha(Commons.Color.popups.text, 0.24)
            }
          }

          // ---- Bottom status bar (with clickable save folder pill)
          RowLayout {
            id: statusRow
            Layout.fillWidth: true
            spacing: Commons.Style.spacing.sm

            PlainText {
              text: root.busyAction ? "󰑐"
                : (root.statusTone === "success" ? "󰄬"
                : (root.statusTone === "error" ? "󰅖" : "󰥶"))
              color: root.statusTone === "success" ? Commons.Color.accent
                : (root.statusTone === "error" ? Commons.Color.urgent
                : Commons.Util.alpha(Commons.Color.popups.text, 0.56))
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.bodySmall
              Layout.alignment: Qt.AlignVCenter
            }

            PlainText {
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignVCenter
              text: root.busyAction ? strings.t("preview.working")
                : (root.statusMessage !== "" ? root.statusMessage
                : (root.drawMode ? strings.t("preview.drawHint") : strings.t("preview.hint")))
              color: root.statusTone === "success" ? Commons.Color.accent
                : (root.statusTone === "error" ? Commons.Color.urgent
                : Commons.Util.alpha(Commons.Color.popups.text, 0.64))
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.caption
              font.bold: root.statusTone === "success" || root.statusTone === "error"
              elide: Text.ElideRight
            }

            Button {
              id: saveDirButton
              Layout.alignment: Qt.AlignVCenter
              Layout.maximumWidth: Commons.Style.space(260)
              iconText: "󰉖"
              text: Model.displayPath(root.defaultSaveDir, root.homeDir)
              fontSize: Commons.Style.font.caption
              iconSize: Commons.Style.font.caption
              foreground: Commons.Util.alpha(Commons.Color.popups.text, 0.62)
              verticalPadding: Commons.Style.spacing.xxs
              horizontalPadding: Commons.Style.spacing.sm
              tooltipText: Model.neutralizeMarkup(strings.t("preview.saveDirTooltip"))
              onClicked: root.openSaveAs(true)
            }
          }
        }
      }
    }

    // -------------------------------------------------------------- STANDALONE FOLDER CHOOSER

    Item {
      id: chooseFolderLayer
      anchors.fill: parent
      visible: root.phase === "chooseFolder"

      Rectangle {
        anchors.fill: parent
        color: Commons.Color.menu.scrim
      }

      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: root.dismiss()
      }

      BorderSurface {
        id: chooserCard
        anchors.centerIn: parent
        width: Math.min(Commons.Style.space(580), Math.max(Commons.Style.space(340), overlay.width - Commons.Style.gapsOut * 6))
        height: Math.min(chooserCol.implicitHeight + contentTopInset + contentBottomInset, overlay.height - Commons.Style.gapsOut * 6)
        radius: Commons.Style.cornerRadius
        color: Commons.Color.popups.background
        borderSpec: Commons.Border.surfaceSpec(
          "popups", "border", Commons.Color.popups.border, Math.max(1, Commons.Style.space(2)))
        padding: Commons.Style.spacing.panelPadding

        LayoutMirroring.enabled: Commons.I18n.rightToLeft
        LayoutMirroring.childrenInherit: true

        property real chooserReveal: root.phase === "chooseFolder" ? 1 : 0
        Behavior on chooserReveal {
          NumberAnimation {
            duration: Commons.Style.duration(180)
            easing.type: Easing.Bezier
            easing.bezierCurve: Commons.Style.easeOut
          }
        }
        opacity: chooserReveal
        scale: 0.96 + 0.04 * chooserReveal

        MouseArea {
          anchors.fill: parent
          acceptedButtons: Qt.LeftButton | Qt.RightButton
          onPressed: function(e) { e.accepted = true }
        }

        ColumnLayout {
          id: chooserCol
          anchors.fill: parent
          anchors.topMargin: chooserCard.contentTopInset
          anchors.rightMargin: chooserCard.contentRightInset
          anchors.bottomMargin: chooserCard.contentBottomInset
          anchors.leftMargin: chooserCard.contentLeftInset
          spacing: Commons.Style.spacing.lg

          RowLayout {
            Layout.fillWidth: true
            spacing: Commons.Style.spacing.md

            PlainText {
              text: "󰉖"
              color: Commons.Color.accent
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.iconLarge
              Layout.alignment: Qt.AlignVCenter
            }

            Column {
              Layout.fillWidth: true
              spacing: Commons.Style.spacing.xxs

              PlainText {
                text: strings.t("folderPicker.title")
                color: Commons.Color.popups.text
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.title
                font.bold: true
              }

              PlainText {
                text: strings.t("folderPicker.subtitle")
                color: Commons.Util.alpha(Commons.Color.popups.text, 0.58)
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.caption
              }
            }

            Button {
              iconText: "󰅖"
              tooltipText: Model.neutralizeMarkup(strings.t("preview.closeTooltip"))
              verticalPadding: Commons.Style.spacing.xs
              horizontalPadding: Commons.Style.spacing.md
              onClicked: root.dismiss()
            }
          }

          PanelSeparator {
            Layout.fillWidth: true
            foreground: Commons.Color.popups.text
          }

          FolderPicker {
            id: standaloneFolderPicker
            Layout.fillWidth: true
            strings: root.i18nStrings
            homeDir: root.homeDir
            defaultSaveDir: root.defaultSaveDir
            xdgDirs: root.xdgDirs
            currentPath: root.chooserPath
            listHeight: Math.min(Commons.Style.space(260), Math.max(Commons.Style.space(150), Math.round(overlay.height * 0.34)))
            onPathPicked: function(absPath) { root.chooserPath = absPath }
          }

          PanelSeparator {
            Layout.fillWidth: true
            foreground: Commons.Color.popups.text
          }

          RowLayout {
            Layout.fillWidth: true
            spacing: Commons.Style.spacing.md

            PlainText {
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignVCenter
              text: Model.displayPath(root.chooserPath, root.homeDir)
              color: Commons.Util.alpha(Commons.Color.popups.text, 0.64)
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.caption
              elide: Text.ElideMiddle
            }

            Row {
              spacing: Commons.Style.spacing.xs

              Button {
                visible: root.configuredSaveDir !== ""
                text: strings.t("folderPicker.resetDefault")
                onClicked: root.resetStandaloneFolder()
              }

              Button {
                text: strings.t("folderPicker.cancel")
                onClicked: root.dismiss()
              }

              Button {
                iconText: "󰄬"
                text: strings.t("folderPicker.useFolder")
                bordered: true
                selected: true
                onClicked: root.confirmStandaloneFolder()
              }
            }
          }
        }
      }
    }

    // -------------------------------------------------------------- RIGHT-CLICK CONTEXT MENU

    BorderSurface {
      id: contextMenu
      z: 100
      visible: root.menuVisible || menuReveal > 0
      enabled: root.menuVisible
      radius: Commons.Style.cornerRadius
      color: Commons.Color.popups.background
      borderSpec: Commons.Border.surfaceSpec(
        "popups", "border", Commons.Color.popups.border, Math.max(1, Commons.Style.space(2)))
      padding: Commons.Style.spacing.xs

      readonly property int menuW: Math.max(Commons.Style.space(224), Math.round(contextCol.measuredWidth + contentLeftInset + contentRightInset))
      readonly property int menuH: Math.round(contextCol.implicitHeight + contentTopInset + contentBottomInset)
      readonly property var clampedPos: Model.clampMenuPosition(
        root.menuClickX, root.menuClickY, menuW, menuH,
        overlay.width, overlay.height, Commons.Style.gapsOut * 2)

      x: clampedPos.x
      y: clampedPos.y
      width: menuW
      height: menuH

      LayoutMirroring.enabled: Commons.I18n.rightToLeft
      LayoutMirroring.childrenInherit: true

      property real menuReveal: root.menuVisible ? 1 : 0
      Behavior on menuReveal {
        id: menuAnim
        NumberAnimation {
          duration: Commons.Style.duration(menuAnim.targetValue > 0 ? 120 : 90)
          easing.type: Easing.OutCubic
        }
      }
      opacity: menuReveal
      scale: 0.96 + 0.04 * menuReveal
      transformOrigin: Item.TopLeft

      Column {
        id: contextCol
        anchors.fill: parent
        anchors.topMargin: contextMenu.contentTopInset
        anchors.rightMargin: contextMenu.contentRightInset
        anchors.bottomMargin: contextMenu.contentBottomInset
        anchors.leftMargin: contextMenu.contentLeftInset
        spacing: Commons.Style.spacing.xxs

        property real measuredWidth: Commons.Style.space(210)
        function recomputeWidth() {
          var widest = Commons.Style.space(210)
          for (var i = 0; i < contextRepeater.count; i++) {
            var it = contextRepeater.itemAt(i)
            if (it && it.naturalWidth > widest) widest = it.naturalWidth
          }
          measuredWidth = Math.min(Commons.Style.space(380), Math.ceil(widest))
        }

        Repeater {
          id: contextRepeater
          model: root.contextEntries
          onCountChanged: Qt.callLater(contextCol.recomputeWidth)

          delegate: Item {
            required property var modelData
            required property int index
            readonly property real naturalWidth: modelData.kind === "item"
              ? entryIcon.width + entryLabel.implicitWidth + entryShortcut.implicitWidth
                + Commons.Style.spacing.controlPaddingX * 2
                + Commons.Style.spacing.md * 2
                + Commons.Style.space(18)
              : 0
            onNaturalWidthChanged: Qt.callLater(contextCol.recomputeWidth)

            width: contextCol.width
            height: modelData.kind === "sep"
              ? Commons.Style.spacing.md
              : Commons.Style.spacing.popupRowHeight

            PanelSeparator {
              visible: modelData.kind === "sep"
              anchors.verticalCenter: parent.verticalCenter
              width: parent.width
              foreground: Commons.Color.popups.text
            }

            Rectangle {
              visible: modelData.kind === "item"
              anchors.fill: parent
              radius: Commons.Style.cornerRadius
              color: (itemMouse.containsMouse || root.menuHighlight === index)
                ? Commons.Style.hoverFill
                : "transparent"

              RowLayout {
                id: entryLayout
                anchors.fill: parent
                anchors.leftMargin: Commons.Style.spacing.controlPaddingX
                anchors.rightMargin: Commons.Style.spacing.controlPaddingX
                spacing: Commons.Style.spacing.md

                PlainText {
                  id: entryIcon
                  text: modelData.icon || ""
                  color: Commons.Color.accent
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.body
                  Layout.preferredWidth: Commons.Style.space(16)
                  horizontalAlignment: Text.AlignHCenter
                }

                PlainText {
                  id: entryLabel
                  text: modelData.label || ""
                  color: Commons.Color.popups.text
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.body
                  Layout.fillWidth: true
                  elide: Text.ElideRight
                }

                PlainText {
                  id: entryShortcut
                  text: modelData.shortcut || ""
                  color: Commons.Util.alpha(Commons.Color.popups.text, 0.48)
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.caption
                }
              }

              MouseArea {
                id: itemMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onEntered: root.menuHighlight = index
                onClicked: root._triggerContextAction(modelData.id)
              }
            }
          }
        }
      }
    }
  }
}
