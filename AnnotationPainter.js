.pragma library
.import "SnippetModel.js" as Model

// Shared QML Canvas 2D renderer for all Snippet v1.2.0 annotation tools:
// pen, arrow, rect, highlighter, blur (mosaic preview), step badge, and text.
// Mirrors the exact geometry exported losslessly by Model.buildMagickExportArgs.
function paintAll(ctx, canvasW, canvasH, originX, originY, viewW, viewH, strokes, activeStroke, fontFamily) {
  ctx.clearRect(0, 0, canvasW, canvasH)
  if (canvasW <= 0 || canvasH <= 0 || viewW <= 0 || viewH <= 0) return

  var sx = canvasW / viewW
  var sy = canvasH / viewH
  var sw = (sx + sy) / 2
  var family = fontFamily || "sans-serif"

  function drawOne(st) {
    if (!st || !st.points || st.points.length === 0) return
    var tool = Model.sanitizeDrawTool(st.tool || "pen")
    var pts = st.points
    var color = Model.sanitizeHexColor(st.color, Model.DEFAULT_BRUSH_COLOR)
    var lineW = Math.max(1, (Number(st.width) || 2) * sw)
    var x0 = (pts[0].x - originX) * sx
    var y0 = (pts[0].y - originY) * sy

    ctx.save()
    ctx.lineCap = "round"
    ctx.lineJoin = "round"
    ctx.globalAlpha = 1.0

    if (tool === "blur") {
      if (pts.length >= 2) {
        var bp = pts[pts.length - 1]
        var bx1 = Math.min(x0, (bp.x - originX) * sx)
        var by1 = Math.min(y0, (bp.y - originY) * sy)
        var bw = Math.abs((bp.x - originX) * sx - x0)
        var bh = Math.abs((bp.y - originY) * sy - y0)
        if (bw >= 2 && bh >= 2) {
          var cell = Math.max(6, Math.min(20, Math.round((Number(st.width) || 8) * sw * 1.6)))
          ctx.beginPath()
          ctx.rect(bx1, by1, bw, bh)
          ctx.clip()
          var shades = [
            "rgba(24, 28, 36, 0.90)",
            "rgba(42, 48, 60, 0.90)",
            "rgba(64, 72, 88, 0.88)",
            "rgba(32, 37, 47, 0.92)"
          ]
          var cols = Math.ceil(bw / cell)
          var rows = Math.ceil(bh / cell)
          for (var r = 0; r < rows; r++) {
            for (var c = 0; c < cols; c++) {
              var hash = Math.abs((r * 31 + c * 17 + (r ^ c) * 7)) % shades.length
              ctx.fillStyle = shades[hash]
              ctx.fillRect(bx1 + c * cell, by1 + r * cell, cell + 0.5, cell + 0.5)
            }
          }
          ctx.restore()
          ctx.save()
          ctx.strokeStyle = "rgba(255, 255, 255, 0.35)"
          ctx.lineWidth = 1
          ctx.strokeRect(bx1 + 0.5, by1 + 0.5, Math.max(0, bw - 1), Math.max(0, bh - 1))
        }
      }
      ctx.restore()
      return
    }

    if (tool === "step") {
      var rawR = Model.clamp(Math.max(14, (Number(st.width) || 4) * 2.6), 12, 56)
      var sr = Math.max(8, rawR * sw)
      var textCol = Model.pickBadgeTextColor(color)
      ctx.beginPath()
      ctx.fillStyle = color
      ctx.arc(x0, y0, sr, 0, Math.PI * 2)
      ctx.fill()
      ctx.strokeStyle = textCol === "#111827" ? "rgba(17,24,39,0.88)" : "rgba(255,255,255,0.92)"
      ctx.lineWidth = Math.max(1.5, sr * 0.12)
      ctx.stroke()

      var numStr = String(Math.max(1, Math.min(99, Math.floor(Number(st.stepNumber) || 1))))
      ctx.fillStyle = textCol
      ctx.font = "bold " + Math.max(9, Math.round(sr * 1.12)) + "px \"" + family + "\""
      ctx.textAlign = "center"
      ctx.textBaseline = "middle"
      ctx.fillText(numStr, x0, y0 + sr * 0.04)
      ctx.restore()
      return
    }

    if (tool === "text") {
      var txt = Model.sanitizeAnnotationText(st.text)
      if (txt) {
        var rawPx = Model.clamp(Math.max(16, (Number(st.width) || 4) * 3.4), 14, 96)
        var px = Math.max(10, Math.round(rawPx * sw))
        var halo = Model.pickBadgeTextColor(color) === "#111827" ? "#0b0d12" : "#f8fafc"
        ctx.font = "bold " + px + "px \"" + family + "\""
        ctx.textAlign = "left"
        ctx.textBaseline = "top"
        ctx.lineWidth = Math.max(2, px * 0.16)
        ctx.strokeStyle = halo
        ctx.strokeText(txt, x0, y0)
        ctx.fillStyle = color
        ctx.fillText(txt, x0, y0)
      }
      ctx.restore()
      return
    }

    if (tool === "rect") {
      if (pts.length >= 2) {
        var rp = pts[pts.length - 1]
        var rx1 = Math.min(x0, (rp.x - originX) * sx)
        var ry1 = Math.min(y0, (rp.y - originY) * sy)
        var rw = Math.abs((rp.x - originX) * sx - x0)
        var rh = Math.abs((rp.y - originY) * sy - y0)
        var cr = Math.min(8 * sw, Math.min(rw, rh) * 0.15)
        ctx.beginPath()
        ctx.moveTo(rx1 + cr, ry1)
        ctx.lineTo(rx1 + rw - cr, ry1)
        ctx.quadraticCurveTo(rx1 + rw, ry1, rx1 + rw, ry1 + cr)
        ctx.lineTo(rx1 + rw, ry1 + rh - cr)
        ctx.quadraticCurveTo(rx1 + rw, ry1 + rh, rx1 + rw - cr, ry1 + rh)
        ctx.lineTo(rx1 + cr, ry1 + rh)
        ctx.quadraticCurveTo(rx1, ry1 + rh, rx1, ry1 + rh - cr)
        ctx.lineTo(rx1, ry1 + cr)
        ctx.quadraticCurveTo(rx1, ry1, rx1 + cr, ry1)
        ctx.closePath()
        ctx.strokeStyle = color
        ctx.lineWidth = lineW
        ctx.stroke()
      }
      ctx.restore()
      return
    }

    if (tool === "arrow") {
      if (pts.length >= 2) {
        var ap = pts[pts.length - 1]
        var ax1 = (ap.x - originX) * sx
        var ay1 = (ap.y - originY) * sy
        var head = Model.computeArrowHead(x0, y0, ax1, ay1, lineW)
        if (head) {
          ctx.beginPath()
          ctx.strokeStyle = color
          ctx.lineWidth = lineW
          ctx.moveTo(x0, y0)
          ctx.lineTo(head.shaftEndX, head.shaftEndY)
          ctx.stroke()

          ctx.beginPath()
          ctx.fillStyle = color
          ctx.moveTo(head.tipX, head.tipY)
          ctx.lineTo(head.leftX, head.leftY)
          ctx.lineTo(head.rightX, head.rightY)
          ctx.closePath()
          ctx.fill()
        }
      }
      ctx.restore()
      return
    }

    // "pen" or "highlighter"
    var effW = tool === "highlighter" ? Math.max(4, lineW * 3.2) : lineW
    ctx.globalAlpha = tool === "highlighter" ? Model.HIGHLIGHTER_OPACITY : 1.0
    ctx.beginPath()
    if (pts.length === 1) {
      ctx.fillStyle = color
      ctx.arc(x0, y0, Math.max(0.75, effW / 2), 0, Math.PI * 2)
      ctx.fill()
      ctx.restore()
      return
    }
    ctx.strokeStyle = color
    ctx.lineWidth = effW
    ctx.moveTo(x0, y0)
    if (pts.length === 2 || st.straight === true) {
      var last = pts[pts.length - 1]
      ctx.lineTo((last.x - originX) * sx, (last.y - originY) * sy)
    } else {
      for (var k = 1; k < pts.length - 1; k++) {
        var cx = (pts[k].x - originX) * sx
        var cy = (pts[k].y - originY) * sy
        var nx = (pts[k + 1].x - originX) * sx
        var ny = (pts[k + 1].y - originY) * sy
        ctx.quadraticCurveTo(cx, cy, (cx + nx) / 2, (cy + ny) / 2)
      }
      var end = pts[pts.length - 1]
      ctx.lineTo((end.x - originX) * sx, (end.y - originY) * sy)
    }
    ctx.stroke()
    ctx.restore()
  }

  if (Array.isArray(strokes)) {
    // Draw pixelate/blur redactions first so callout arrows/boxes sit above them
    for (var b = 0; b < strokes.length; b++) {
      if (strokes[b] && strokes[b].tool === "blur") drawOne(strokes[b])
    }
    for (var i = 0; i < strokes.length; i++) {
      if (strokes[i] && strokes[i].tool !== "blur") drawOne(strokes[i])
    }
  }
  if (activeStroke) drawOne(activeStroke)
}
