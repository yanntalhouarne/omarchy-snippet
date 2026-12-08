#!/usr/bin/env node
import assert from "node:assert/strict"
import fs from "node:fs"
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
})

test("i18n audit: every strings.t / strings.tn key exists in i18n/en.json", () => {
  const catalog = JSON.parse(fs.readFileSync(path.join(repoRoot, "i18n/en.json"), "utf8"))
  const qmlFiles = ["BarWidget.qml", "SnippetOverlay.qml", "FolderPicker.qml", "AnnotationBar.qml"]
  for (const file of qmlFiles) {
    const content = fs.readFileSync(path.join(repoRoot, file), "utf8")
    for (const match of content.matchAll(/strings\.tn?\(\s*"([^"]+)"/g)) {
      const key = match[1]
      assert.equal(Object.prototype.hasOwnProperty.call(catalog, key), true, `Missing i18n key '${key}' in ${file}`)
    }
  }
})

console.log(`\nAll ${passed} tests passed.`)
