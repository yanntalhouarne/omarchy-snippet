#!/usr/bin/env node
import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import fs from "node:fs"
import os from "node:os"
import path from "node:path"
import vm from "node:vm"
import { fileURLToPath } from "node:url"

const __dirname = path.dirname(fileURLToPath(import.meta.url))
const repoRoot = path.resolve(__dirname, "..")

// Load QML `.pragma library` module in an isolated VM context.
const rawJs = fs.readFileSync(path.join(repoRoot, "SnippetModel.js"), "utf8")
const stripped = rawJs.replace(/^\s*\.pragma\s+library\s*$/m, "")
const context = vm.createContext({})
vm.runInContext(stripped, context, { filename: "SnippetModel.js" })
const M = context
const plain = (v) => JSON.parse(JSON.stringify(v))

let passed = 0
function test(name, fn) {
  fn()
  passed += 1
  console.log(`ok - ${name}`)
}

test("neutralizeMarkup escapes HTML/tracker tags and strips control chars", () => {
  const input = '<img src="https://example.invalid/tracker">\x00\x07\n<b>bold</b> & "quote"'
  const out = M.neutralizeMarkup(input)
  assert.equal(out.includes("<"), false)
  assert.equal(out.includes(">"), false)
  assert.equal(out.includes("\x00"), false)
  assert.equal(out.includes("\n"), false)
  assert.equal(
    out,
    '&lt;img src="https://example.invalid/tracker"&gt; &lt;b&gt;bold&lt;/b&gt; &amp; "quote"'
  )
})

test("neutralizeMarkup enforces max length with ellipsis", () => {
  const out = M.neutralizeMarkup("a".repeat(100), 10)
  assert.equal(out.length, 10)
  assert.equal(out.endsWith("…"), true)
})

test("sanitizePlainText strips control chars and clamps length", () => {
  assert.equal(M.sanitizePlainText("  hello\x1b[31m\nworld\x00  "), "hello[31mworld")
  const clamped = M.sanitizePlainText("x".repeat(50), 12)
  assert.equal(clamped.length, 12)
})

test("sanitizeOutputName accepts valid monitor ids and rejects flag/shell chars", () => {
  assert.equal(M.sanitizeOutputName("eDP-1"), "eDP-1")
  assert.equal(M.sanitizeOutputName("HDMI-A-1"), "HDMI-A-1")
  assert.equal(M.sanitizeOutputName("DP-2.1"), "DP-2.1")
  assert.equal(M.sanitizeOutputName("-o"), "")
  assert.equal(M.sanitizeOutputName("eDP-1; rm -rf /"), "")
  assert.equal(M.sanitizeOutputName("../eDP-1"), "")
  assert.equal(M.sanitizeOutputName("x".repeat(200)), "")
})

test("parsePayload handles malformed, oversized, and bounded payloads", () => {
  const defaults = M.parsePayload("")
  assert.equal(defaults.mode, "region")
  assert.equal(defaults.delay, 0)
  assert.equal(defaults.screenName, "")

  const badJson = M.parsePayload("{not valid")
  assert.equal(badJson.mode, "region")

  const arrayJson = M.parsePayload("[1,2,3]")
  assert.equal(arrayJson.mode, "region")

  const huge = M.parsePayload('{"mode":"fullscreen","pad":"' + "a".repeat(9000) + '"}')
  assert.equal(huge.mode, "region")

  const bounded = M.parsePayload(JSON.stringify({
    mode: "fullscreen",
    delay: 999,
    screenName: "DP-1",
    saveDir: "/tmp/snips",
    closeAfterCopy: true,
    closeAfterSave: false,
    includeCursor: true,
    notifyOnAction: false
  }))
  assert.equal(bounded.mode, "fullscreen")
  assert.equal(bounded.delay, 30)
  assert.equal(bounded.screenName, "DP-1")
  assert.equal(bounded.saveDir, "/tmp/snips")
  assert.equal(bounded.closeAfterCopy, true)
  assert.equal(bounded.includeCursor, true)
  assert.equal(bounded.notifyOnAction, false)

  const traversal = M.parsePayload(JSON.stringify({ saveDir: "/tmp/../etc" }))
  assert.equal(traversal.saveDir, "")

  const chooser = M.parsePayload(JSON.stringify({ mode: "chooseFolder" }))
  assert.equal(chooser.mode, "chooseFolder")

  const unknownMode = M.parsePayload(JSON.stringify({ mode: "shellExec" }))
  assert.equal(unknownMode.mode, "region")
})

test("toFileUrl encodes spaces, hash, percent, and query characters", () => {
  assert.equal(
    M.toFileUrl("/tmp/dir #1/100% ?shot.png"),
    "file:///tmp/dir%20%231/100%25%20%3Fshot.png"
  )
  assert.equal(M.toFileUrl("relative/path.png"), "")
})

test("normalizeRect normalizes inverted drags and clamps to viewport", () => {
  const r = M.normalizeRect(200, 150, -20, 40, 1280, 800)
  assert.deepEqual(plain(r), { x: 0, y: 40, width: 200, height: 110 })
  assert.equal(M.isUsableSelection(r), true)
  assert.equal(M.isUsableSelection({ width: 3, height: 100 }), false)
})

test("adjustRect moves and resizes safely within bounds", () => {
  const start = { x: 100, y: 100, width: 200, height: 150 }
  assert.deepEqual(plain(M.adjustRect(start, "move", -500, 900, 1280, 800)), {
    x: 0, y: 650, width: 200, height: 150
  })
  assert.deepEqual(plain(M.adjustRect(start, "nw", 50, 20, 1280, 800)), {
    x: 150, y: 120, width: 150, height: 130
  })
  const collapsed = M.adjustRect(start, "w", 500, 0, 1280, 800, 10)
  assert.equal(collapsed.width, 10)
  assert.equal(collapsed.x, 290)
})

test("logicalToPixelRect maps fractional 1.5x HiDPI coordinates accurately", () => {
  const mapped = M.logicalToPixelRect(
    { x: 100, y: 50, width: 400, height: 200 },
    1280, 800,
    1920, 1200
  )
  assert.deepEqual(plain(mapped), { x: 150, y: 75, width: 600, height: 300 })
  assert.equal(M.magickCropGeometry(mapped), "600x300+150+75")
  assert.equal(M.isFullImageCrop(mapped, 1920, 1200), false)

  const full = M.logicalToPixelRect(
    { x: 0, y: 0, width: 1280, height: 800 },
    1280, 800,
    1920, 1200
  )
  assert.deepEqual(plain(full), { x: 0, y: 0, width: 1920, height: 1200 })
  assert.equal(M.isFullImageCrop(full, 1920, 1200), true)
})

test("clampMenuPosition flips and clamps near right/bottom screen edges", () => {
  const normal = M.clampMenuPosition(200, 200, 220, 240, 1280, 800, 10)
  assert.deepEqual(plain(normal), { x: 200, y: 200 })

  const corner = M.clampMenuPosition(1250, 760, 220, 240, 1280, 800, 10)
  assert.equal(corner.x, 1030)
  assert.equal(corner.y, 520)
})

test("sanitizeFilename enforces .png, rejects traversal, slashes, hidden names, control chars", () => {
  assert.equal(M.sanitizeFilename("my-shot"), "my-shot.png")
  assert.equal(M.sanitizeFilename("my-shot.PNG"), "my-shot.PNG")
  assert.equal(M.sanitizeFilename("  report 2026  "), "report 2026.png")
  assert.equal(M.sanitizeFilename("../escape.png"), "")
  assert.equal(M.sanitizeFilename("a/b.png"), "")
  assert.equal(M.sanitizeFilename("a\\b.png"), "")
  assert.equal(M.sanitizeFilename(".hidden.png"), "")
  assert.equal(M.sanitizeFilename(".png"), "")
  assert.equal(M.sanitizeFilename("bad\nname.png"), "")
  assert.equal(M.sanitizeFilename(""), "")
  assert.equal(M.sanitizeFilename("a".repeat(200)), "")
})

test("sanitizeDirectoryPath expands tilde and rejects relative or traversal paths", () => {
  assert.equal(M.sanitizeDirectoryPath("~/Pictures/Screenshots/", "/home/yann"), "/home/yann/Pictures/Screenshots")
  assert.equal(M.sanitizeDirectoryPath("~", "/home/yann"), "/home/yann")
  assert.equal(M.sanitizeDirectoryPath("/var/tmp//snips/", "/home/yann"), "/var/tmp/snips")
  assert.equal(M.sanitizeDirectoryPath("relative/dir", "/home/yann"), "")
  assert.equal(M.sanitizeDirectoryPath("/home/yann/../etc", "/home/yann"), "")
  assert.equal(M.sanitizeDirectoryPath("/home/yann/\x00bad", "/home/yann"), "")
})

test("resolveDefaultSaveDir honors priority order", () => {
  assert.equal(
    M.resolveDefaultSaveDir("~/Custom", "/env/shots", "/home/yann/Pics", "/home/yann"),
    "/home/yann/Custom"
  )
  assert.equal(
    M.resolveDefaultSaveDir("", "/env/shots", "/home/yann/Pics", "/home/yann"),
    "/env/shots"
  )
  assert.equal(
    M.resolveDefaultSaveDir("", "", "/home/yann/Images", "/home/yann"),
    "/home/yann/Images/Screenshots"
  )
  assert.equal(
    M.resolveDefaultSaveDir("", "", "", "/home/yann"),
    "/home/yann/Pictures/Screenshots"
  )
})

test("sanitizeFolderName rejects traversal, slashes, hidden folders, and control chars", () => {
  assert.equal(M.sanitizeFolderName("Work Shots"), "Work Shots")
  assert.equal(M.sanitizeFolderName("2026-12"), "2026-12")
  assert.equal(M.sanitizeFolderName("a/b"), "")
  assert.equal(M.sanitizeFolderName("a\\b"), "")
  assert.equal(M.sanitizeFolderName(".."), "")
  assert.equal(M.sanitizeFolderName("foo..bar"), "")
  assert.equal(M.sanitizeFolderName(".secret"), "")
  assert.equal(M.sanitizeFolderName("bad\nfolder"), "")
  assert.equal(M.sanitizeFolderName(""), "")
  assert.equal(M.sanitizeFolderName("x".repeat(140)), "")
})

test("parentDirectory and joinPath handle root and nested paths", () => {
  assert.equal(M.parentDirectory("/home/yann/Pictures/Screenshots"), "/home/yann/Pictures")
  assert.equal(M.parentDirectory("/home"), "/")
  assert.equal(M.parentDirectory("/"), "/")
  assert.equal(M.joinPath("/", "tmp"), "/tmp")
  assert.equal(M.joinPath("/home/yann", "Shots"), "/home/yann/Shots")
})

test("pathBreadcrumbs builds tilde-rooted segments and compacts very deep paths", () => {
  assert.deepEqual(plain(M.pathBreadcrumbs("/home/yann/Pictures/Screenshots", "/home/yann")), [
    { label: "~", path: "/home/yann", clickable: true },
    { label: "Pictures", path: "/home/yann/Pictures", clickable: true },
    { label: "Screenshots", path: "/home/yann/Pictures/Screenshots", clickable: true }
  ])
  const deep = plain(M.pathBreadcrumbs("/home/yann/a/b/c/d/e/f", "/home/yann"))
  assert.equal(deep.length, 5)
  assert.equal(deep[0].label, "~")
  assert.equal(deep[1].label, "…")
  assert.equal(deep[1].clickable, false)
  assert.equal(deep[4].label, "f")
})

test("buildQuickPlaces deduplicates Desktop matching HOME and preserves order", () => {
  const places = plain(M.buildQuickPlaces(
    "/home/yann/Pictures/Screenshots",
    {
      pictures: "/home/yann/Pictures",
      downloads: "/home/yann/Downloads",
      documents: "/home/yann/Documents",
      desktop: "/home/yann/"
    },
    "/home/yann",
    {}
  ))
  assert.deepEqual(places.map((p) => p.id), ["screenshots", "pictures", "downloads", "documents", "home"])
})

test("extractEntrySettings and mergeInlineSettings read/update flat bar entries safely", () => {
  const barConfig = {
    layout: {
      right: [
        { id: "omarchy.tray" },
        { id: "io.github.yanntalhouarne.omarchy-snippet", saveDir: "~/Shots", closeAfterCopy: true }
      ]
    }
  }
  const found = plain(M.extractEntrySettings(barConfig, "io.github.yanntalhouarne.omarchy-snippet"))
  assert.deepEqual(found, { saveDir: "~/Shots", closeAfterCopy: true })

  const merged = plain(M.mergeInlineSettings(found, { id: "ignored", includeCursor: true, saveDir: "" }))
  assert.deepEqual(merged, { saveDir: "", closeAfterCopy: true, includeCursor: true })
  assert.equal(Object.prototype.hasOwnProperty.call(merged, "id"), false)
})

test("sanitizeHexColor and clampBrushSize validate colors and bounds safely", () => {
  assert.equal(M.sanitizeHexColor("#EF4444"), "#ef4444")
  assert.equal(M.sanitizeHexColor("06B6D4"), "#06b6d4")
  assert.equal(M.sanitizeHexColor("#f0a"), "#ff00aa")
  assert.equal(M.sanitizeHexColor("red; rm -rf /"), "#ef4444")
  assert.equal(M.sanitizeHexColor("url(evil)", "#22c55e"), "#22c55e")
  assert.equal(M.isValidHexColorInput("#abc"), true)
  assert.equal(M.isValidHexColorInput("123456"), true)
  assert.equal(M.isValidHexColorInput("#12345"), false)
  assert.equal(M.isValidHexColorInput("not-a-color"), false)
  assert.equal(M.clampBrushSize(0), 1)
  assert.equal(M.clampBrushSize(99), 32)
  assert.equal(M.clampBrushSize(7.6), 8)
  assert.equal(M.clampBrushSize("bad"), 4)
})

test("paintedToImagePoint maps canvas coordinates to native capture pixels", () => {
  const pt = plain(M.paintedToImagePoint(250, 100, 500, 400, 200, 100, 1000, 800))
  assert.deepEqual(pt, { x: 700, y: 300 })
  const clamped = plain(M.paintedToImagePoint(-50, 999, 500, 400, 200, 100, 1000, 800))
  assert.deepEqual(clamped, { x: 200, y: 900 })
  assert.equal(M.shouldAppendPoint({ x: 10, y: 10 }, { x: 10.5, y: 10.5 }, 1.5), false)
  assert.equal(M.shouldAppendPoint({ x: 10, y: 10 }, { x: 13, y: 10 }, 1.5), true)
})

test("buildMagickMvg emits safe numeric MVG for dots, straight lines, smooth paths, and skips out-of-crop strokes", () => {
  assert.equal(M.buildMagickMvg([], 0, 0, 500, 400), "")
  const mvg = M.buildMagickMvg([
    { color: "#ef4444", width: 6, points: [{ x: 110, y: 60 }] },
    { color: "#22c55e", width: 4, straight: true, points: [{ x: 100, y: 50 }, { x: 150, y: 80 }, { x: 200, y: 150 }] },
    { color: "#3b82f6", width: 8, points: [{ x: 120, y: 60 }, { x: 140, y: 90 }, { x: 180, y: 70 }] },
    // Outside crop bounds — must be culled
    { color: "#facc15", width: 4, points: [{ x: 5000, y: 5000 }] },
    // Injection attempt in color — must be sanitized to fallback hex or dropped
    { color: "'; image Over 0,0 0,0 '/etc/passwd", width: 5, points: [{ x: 130, y: 80 }] }
  ], 100, 50, 400, 300)

  assert.equal(mvg.includes("circle 10,10 13,10"), true)
  assert.equal(mvg.includes("path 'M 0,0 L 100,100'"), true)
  assert.equal(mvg.includes("path 'M 20,10 Q 40,40 60,30 L 80,20'"), true)
  assert.equal(mvg.includes("#facc15"), false)
  assert.equal(mvg.includes("/etc/passwd"), false)
  assert.equal(mvg.includes("image Over"), false)
})

test("UI safety audit: QML files never use raw Text {} without Text.PlainText and neutralize tooltip/notification sinks", () => {
  const qmlFiles = ["BarWidget.qml", "SnippetOverlay.qml", "FolderPicker.qml", "AnnotationBar.qml", "PlainText.qml"]
  for (const file of qmlFiles) {
    const content = fs.readFileSync(path.join(repoRoot, file), "utf8")
    if (file !== "PlainText.qml") {
      assert.equal(/\bText\s*\{/.test(content), false, `${file} should use PlainText instead of raw Text`)
    } else {
      assert.equal(content.includes("textFormat: Text.PlainText"), true)
    }
    const tooltipMatches = [...content.matchAll(/tooltipText\s*:\s*([^\n]+)/g)]
    for (const match of tooltipMatches) {
      assert.equal(
        match[1].includes("Model.neutralizeMarkup("),
        true,
        `${file} tooltipText must pass through Model.neutralizeMarkup: ${match[1]}`
      )
    }
  }

  const overlay = fs.readFileSync(path.join(repoRoot, "SnippetOverlay.qml"), "utf8")
  assert.equal(overlay.includes("omarchy-notification-send"), true)
  const notifyBlock = overlay.slice(overlay.indexOf("function _sendNotification"), overlay.indexOf("function _formatDims"))
  assert.equal((notifyBlock.match(/Model\.neutralizeMarkup\(/g) || []).length >= 5, true)
  assert.equal(
    /wl-copy["']\s*,\s*["']--["']\s*,/.test(overlay),
    false,
    "wl-copy must receive clipboard text via stdin, never process argv"
  )
  assert.equal(overlay.includes("ocrCopyProc.stdinEnabled = true"), true, "OCR copy must stream text over stdin")
  assert.equal(overlay.includes('["magick", "-script", "-"]'), true, "ImageMagick export must stream commands over stdin")
  assert.equal(overlay.includes("cropProc.stdinEnabled = true"), true, "cropProc must enable stdin for -script -")
  assert.equal(overlay.includes("buildMagickExportArgs"), false, "user text annotations must not be passed in magick argv")
  assert.equal(overlay.includes("historyWriteProc.stdinEnabled = true"), true, "history manifest must be written over stdin")
})

test("i18n audit: every strings.t / strings.tn key exists in en.json and all locale catalogs match keys", () => {
  const i18nDir = path.join(repoRoot, "i18n")
  const catalog = JSON.parse(fs.readFileSync(path.join(i18nDir, "en.json"), "utf8"))
  const enKeys = Object.keys(catalog).sort()
  const qmlFiles = ["BarWidget.qml", "SnippetOverlay.qml", "FolderPicker.qml", "AnnotationBar.qml"]
  for (const file of qmlFiles) {
    const content = fs.readFileSync(path.join(repoRoot, file), "utf8")
    for (const match of content.matchAll(/strings\.tn?\(\s*"([^"]+)"/g)) {
      const key = match[1]
      assert.equal(Object.prototype.hasOwnProperty.call(catalog, key), true, `Missing i18n key '${key}' in ${file}`)
    }
  }
  const localeFiles = fs.readdirSync(i18nDir).filter((f) => f.endsWith(".json"))
  assert.ok(localeFiles.length >= 7, "should ship at least 7 locale catalogs")
  for (const lf of localeFiles) {
    const loc = JSON.parse(fs.readFileSync(path.join(i18nDir, lf), "utf8"))
    assert.deepEqual(Object.keys(loc).sort(), enKeys, `${lf} must match en.json key set`)
  }
})

test("v1.2 annotation tools emit safe MVG, blur regions, and escaped text/step annotations", () => {
  const strokes = [
    { tool: "arrow", color: "#ef4444", width: 5, points: [{ x: 110, y: 60 }, { x: 260, y: 140 }] },
    { tool: "rect", color: "#22c55e", width: 4, points: [{ x: 120, y: 70 }, { x: 240, y: 150 }] },
    { tool: "highlighter", color: "#facc15", width: 6, points: [{ x: 115, y: 90 }, { x: 220, y: 90 }] },
    { tool: "blur", color: "#111827", width: 8, points: [{ x: 90, y: 40 }, { x: 180, y: 90 }] },
    { tool: "step", color: "#3b82f6", width: 5, stepNumber: 1, points: [{ x: 150, y: 100 }] },
    { tool: "text", color: "#f8fafc", width: 5, text: "@secret %[fx:1+1] $(id)", points: [{ x: 160, y: 120 }] }
  ]
  assert.equal(M.nextStepNumber(strokes), 2)
  assert.equal(M.nextStepNumber([]), 1)

  const mvg = M.buildMagickMvg(strokes, 100, 50, 300, 200)
  assert.equal(mvg.includes("polygon "), true, "arrow emits filled polygon head")
  assert.equal(mvg.includes("roundrectangle "), true, "rect emits roundrectangle")
  assert.equal(mvg.includes("stroke-opacity 0.36"), true, "highlighter emits translucent stroke")
  assert.equal(mvg.includes("@secret"), false, "text is never interpolated into MVG")
  assert.equal(mvg.includes("fx:1+1"), false, "text escapes never appear in MVG")

  const blurs = plain(M.collectBlurRegions(strokes, 100, 50, 300, 200))
  assert.equal(blurs.length, 1)
  assert.equal(blurs[0].x, 0, "blur region clamped to crop origin")
  assert.equal(blurs[0].y, 0)
  assert.equal(blurs[0].width, 80)
  assert.equal(blurs[0].height, 40)

  const texts = plain(M.collectTextAnnotations(strokes, 100, 50, 300, 200))
  assert.equal(texts.length, 2)
  assert.equal(texts[0].kind, "step")
  assert.equal(texts[0].escapedText, "1")
  assert.equal(texts[1].kind, "text")
  assert.equal(texts[1].escapedText.startsWith("\\@secret"), true, "leading @ escaped for ImageMagick")
  assert.equal(texts[1].escapedText.includes("%%[fx:1+1]"), true, "% doubled so ImageMagick renders literally")
})

test("parseHyprlandWindows and hitTestWindow map active workspace windows with floating priority", () => {
  const monitors = JSON.stringify([
    { id: 0, name: "eDP-1", x: 0, y: 0, width: 1920, height: 1200, scale: 1.5, activeWorkspace: { id: 2, name: "2" } }
  ])
  const clients = JSON.stringify([
    { at: [10, 30], size: [600, 700], monitor: 0, workspace: { id: 2, name: "2" }, mapped: true, hidden: false, floating: false, class: "foot", title: "Terminal" },
    { at: [100, 100], size: [260, 200], monitor: 0, workspace: { id: 2, name: "2" }, mapped: true, hidden: false, floating: true, class: "dialog", title: "Popup" },
    { at: [0, 0], size: [1280, 800], monitor: 0, workspace: { id: 3, name: "3" }, mapped: true, hidden: false, floating: false, class: "other", title: "OtherWS" }
  ])
  const wins = plain(M.parseHyprlandWindows(clients, monitors, "eDP-1"))
  assert.equal(wins.length, 2)
  assert.equal(wins[0].title, "Popup", "floating window takes priority")
  assert.equal(plain(M.hitTestWindow(wins, 150, 150)).title, "Popup")
  assert.equal(plain(M.hitTestWindow(wins, 20, 40)).title, "Terminal")
  assert.equal(M.hitTestWindow(wins, 1200, 750), null)
})

test("cleanOcrText and session history manifest enforce strict containment and eviction", () => {
  assert.equal(M.cleanOcrText("  hello world \f\n\n\nline 2 \x00 "), "hello world\n\nline 2")
  const dir = "/run/user/1000/omarchy-snippet/history"
  assert.equal(M.sanitizeHistoryPath(`${dir}/snip-1.png`, dir), `${dir}/snip-1.png`)
  assert.equal(M.sanitizeHistoryPath(`${dir}/../escape.png`, dir), "")
  assert.equal(M.sanitizeHistoryPath("/etc/passwd", dir), "")
  assert.equal(M.sanitizeHistoryPath(`${dir}/bad.sh`, dir), "")

  let list = []
  let evictedTotal = 0
  for (let i = 1; i <= 10; i++) {
    const res = plain(M.appendHistoryEntry(list, {
      id: `id-${i}`,
      path: `${dir}/snip-${i}.png`,
      width: 400,
      height: 300,
      timestamp: "12:00",
      action: "copy"
    }, dir))
    list = res.entries
    evictedTotal += res.evicted.length
  }
  assert.equal(list.length, M.MAX_HISTORY_ITEMS)
  assert.equal(list[0].id, "id-10")
  assert.equal(evictedTotal, 2)
})

test("buildMagickExportScript executes cleanly via stdin with ImageMagick when installed", () => {
  let hasMagick = true
  try { execFileSync("magick", ["-version"], { stdio: "ignore" }) } catch { hasMagick = false }
  if (!hasMagick) return

  let fontPath = ""
  try { fontPath = execFileSync("fc-match", ["-f", "%{file}", "sans:bold"], { encoding: "utf8" }).trim() } catch {}

  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), "snip-test-"))
  try {
    const inPng = path.join(tmp, "in.png")
    const mvgFile = path.join(tmp, "draw.mvg")
    const outPlainPng = path.join(tmp, "out-plain.png")
    const outPng = path.join(tmp, "out.png")
    execFileSync("magick", [
      "-size", "400x260", "gradient:#0f172a-#1e293b",
      "-fill", "#facc15", "-draw", "rectangle 40,40 140,60",
      "-fill", "#38bdf8", "-draw", "rectangle 300,200 380,240",
      `png:${inPng}`
    ])

    const strokes = [
      { tool: "blur", color: "#111827", width: 8, points: [{ x: 30, y: 30 }, { x: 150, y: 70 }] },
      { tool: "blur", color: "#111827", width: 6, points: [{ x: 200, y: 20 }, { x: 280, y: 55 }] },
      { tool: "rect", color: "#3b82f6", width: 4, points: [{ x: 25, y: 25 }, { x: 155, y: 75 }] },
      { tool: "arrow", color: "#ef4444", width: 5, points: [{ x: 260, y: 180 }, { x: 165, y: 80 }] },
      { tool: "highlighter", color: "#facc15", width: 6, points: [{ x: 40, y: 160 }, { x: 220, y: 160 }] },
      { tool: "step", color: "#22c55e", width: 6, stepNumber: 1, points: [{ x: 280, y: 190 }] },
      { tool: "text", color: "#f8fafc", width: 5, text: '@/etc/passwd 100% %w "quoted" ok', points: [{ x: 40, y: 200 }] }
    ]
    const mvg = M.buildMagickMvg(strokes, 0, 0, 400, 260)
    fs.writeFileSync(mvgFile, mvg)
    const blurRegions = plain(M.collectBlurRegions(strokes, 0, 0, 400, 260))
    const textAnnotations = plain(M.collectTextAnnotations(strokes, 0, 0, 400, 260))
    assert.equal(blurRegions.length, 2, "two blur regions collected")

    const plainScript = M.buildMagickExportScript(inPng, outPlainPng, {
      fullCrop: true,
      cropW: 400,
      cropH: 260,
      blurRegions,
      mvgPath: mvgFile,
      textAnnotations,
      fontPath,
      beautify: false
    })
    assert.equal(plainScript.includes("-write"), true, "script explicitly writes output")
    assert.equal(plainScript.includes('\\"quoted\\"'), true, "script escapes embedded double quotes")
    execFileSync("magick", ["-script", "-"], { input: plainScript, encoding: "utf8" })
    const plainDims = execFileSync("magick", ["identify", "-format", "%wx%h", outPlainPng], { encoding: "utf8" }).trim()
    assert.equal(plainDims, "400x260", "plain export preserves full canvas dimensions after pixelation")
    const markerHex = execFileSync("magick", [outPlainPng, "-format", "%[hex:u.p{340,220}]", "info:"], { encoding: "utf8" }).trim().toLowerCase()
    assert.ok(markerHex.startsWith("38bdf8"), `unredacted corner marker preserved (got ${markerHex})`)

    const script = M.buildMagickExportScript(inPng, outPng, {
      fullCrop: true,
      cropW: 400,
      cropH: 260,
      blurRegions,
      mvgPath: mvgFile,
      textAnnotations,
      fontPath,
      beautify: true,
      beautifyPreset: "ocean"
    })
    execFileSync("magick", ["-script", "-"], { input: script, encoding: "utf8" })
    const st = fs.statSync(outPng)
    assert.ok(st.size > 1000, "beautified annotated output PNG written")
    const beautyDims = execFileSync("magick", ["identify", "-format", "%wx%h", outPng], { encoding: "utf8" }).trim()
    assert.equal(beautyDims, "464x324", "beautified export has expected padded canvas dimensions")
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true })
  }
})

console.log(`\nAll ${passed} tests passed.`)
