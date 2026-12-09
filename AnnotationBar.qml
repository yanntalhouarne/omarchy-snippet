import QtQuick
import QtQuick.Layouts
import qs.Commons as Commons
import qs.Ui
import "SnippetModel.js" as Model

// Compact, two-row Omarchy-themed annotation toolbar displayed above the preview
// canvas when Annotate/Draw mode is active:
//   Row 1: 7 tools (Pen, Arrow, Rect, Highlight, Redact/Blur, Step badge, Text) + Undo / Redo / Clear
//   Row 2: 8 curated high-contrast swatches + custom #RRGGBB hex toggle + size presets & slider
Rectangle {
  id: bar

  required property var strings
  property string activeTool: Model.DEFAULT_DRAW_TOOL
  property string brushColor: Model.DEFAULT_BRUSH_COLOR
  property int brushSize: Model.DEFAULT_BRUSH_SIZE
  property int nextStep: 1
  property bool canUndo: false
  property bool canRedo: false
  property int strokeCount: 0
  property bool customColorOpen: false

  readonly property bool inputActive: customColorOpen && hexField.activeFocus
  readonly property bool isCustomColor: Model.DRAW_SWATCHES.indexOf(bar.brushColor.toLowerCase()) === -1

  signal toolPicked(string toolId)
  signal colorPicked(string hexColor)
  signal sizePicked(int sizePx)
  signal undoRequested()
  signal redoRequested()
  signal clearRequested()
  signal focusReturned()

  radius: Commons.Style.cornerRadius
  color: Commons.Util.alpha(Commons.Color.popups.text, 0.04)
  border.width: 1
  border.color: Commons.Util.alpha(Commons.Color.popups.text, 0.16)
  implicitHeight: contentCol.implicitHeight + Commons.Style.spacing.md * 2
  implicitWidth: Math.max(toolRow.implicitWidth, styleRow.implicitWidth) + Commons.Style.spacing.lg * 2

  function closeCustomColor() {
    if (!bar.customColorOpen) return
    bar.customColorOpen = false
    bar.focusReturned()
  }

  function openCustomColor() {
    hexField.text = bar.brushColor
    bar.customColorOpen = true
    Qt.callLater(function() {
      hexField.forceActiveFocus()
      hexField.selectAll()
    })
  }

  function applyCustomColor() {
    if (!Model.isValidHexColorInput(hexField.text)) return
    bar.colorPicked(Model.sanitizeHexColor(hexField.text, bar.brushColor))
    closeCustomColor()
  }

  function _contrastRing(hex) {
    var c = Qt.color(hex)
    var lum = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b
    return lum < 0.25 ? Qt.rgba(1, 1, 1, 0.42) : Qt.rgba(0, 0, 0, 0.35)
  }

  readonly property var toolDefs: [
    { id: "pen",         icon: "󰏫", labelKey: "tool.pen",         tipKey: "tool.penTip" },
    { id: "arrow",       icon: "󰁜", labelKey: "tool.arrow",       tipKey: "tool.arrowTip" },
    { id: "rect",        icon: "󰗆", labelKey: "tool.rect",        tipKey: "tool.rectTip" },
    { id: "highlighter", icon: "󰸱", labelKey: "tool.highlighter", tipKey: "tool.highlighterTip" },
    { id: "blur",        icon: "󰂵", labelKey: "tool.blur",        tipKey: "tool.blurTip" },
    { id: "step",        icon: "󰲠", labelKey: "tool.step",        tipKey: "tool.stepTip" },
    { id: "text",        icon: "󰊄", labelKey: "tool.text",        tipKey: "tool.textTip" }
  ]

  ColumnLayout {
    id: contentCol
    anchors.fill: parent
    anchors.leftMargin: Commons.Style.spacing.lg
    anchors.rightMargin: Commons.Style.spacing.lg
    anchors.topMargin: Commons.Style.spacing.md
    anchors.bottomMargin: Commons.Style.spacing.md
    spacing: Commons.Style.spacing.sm

    // ---- Row 1: Annotation tools + Undo / Redo / Clear
    RowLayout {
      id: toolRow
      Layout.fillWidth: true
      spacing: Commons.Style.spacing.xs

      Repeater {
        model: bar.toolDefs

        delegate: Button {
          required property var modelData
          readonly property bool isPicked: bar.activeTool === modelData.id
          iconText: modelData.icon
          text: modelData.id === "step" && isPicked
            ? bar.strings.t(modelData.labelKey) + " #" + Commons.I18n.formatNumber(bar.nextStep)
            : bar.strings.t(modelData.labelKey)
          fontSize: Commons.Style.font.caption
          iconSize: Commons.Style.font.bodySmall
          selected: isPicked
          bordered: isPicked
          tooltipText: Model.neutralizeMarkup(bar.strings.t(modelData.tipKey))
          verticalPadding: Commons.Style.spacing.xxs
          horizontalPadding: Commons.Style.spacing.md
          onClicked: bar.toolPicked(modelData.id)
        }
      }

      Item { Layout.fillWidth: true }

      Rectangle {
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: 1
        Layout.preferredHeight: Commons.Style.space(18)
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.14)
      }

      Row {
        spacing: Commons.Style.spacing.xs
        Layout.alignment: Qt.AlignVCenter

        Button {
          iconText: "󰕌"
          iconSize: Commons.Style.font.body
          enabled: bar.canUndo
          opacity: enabled ? 1 : 0.42
          tooltipText: Model.neutralizeMarkup(bar.strings.t("draw.undoTooltip"))
          verticalPadding: Commons.Style.spacing.xxs
          horizontalPadding: Commons.Style.spacing.sm
          onClicked: bar.undoRequested()
        }

        Button {
          iconText: "󰑎"
          iconSize: Commons.Style.font.body
          enabled: bar.canRedo
          opacity: enabled ? 1 : 0.42
          tooltipText: Model.neutralizeMarkup(bar.strings.t("draw.redoTooltip"))
          verticalPadding: Commons.Style.spacing.xxs
          horizontalPadding: Commons.Style.spacing.sm
          onClicked: bar.redoRequested()
        }

        Button {
          iconText: "󰧧"
          text: bar.strings.t("draw.clear")
          fontSize: Commons.Style.font.caption
          iconSize: Commons.Style.font.bodySmall
          enabled: bar.strokeCount > 0
          opacity: enabled ? 1 : 0.42
          tooltipText: Model.neutralizeMarkup(bar.strings.t("draw.clearTooltip"))
          verticalPadding: Commons.Style.spacing.xxs
          horizontalPadding: Commons.Style.spacing.md
          onClicked: bar.clearRequested()
        }
      }
    }

    // Subtle hairline between tool row and color/size row
    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: 1
      color: Commons.Util.alpha(Commons.Color.popups.text, 0.08)
    }

    // ---- Row 2: Color swatches + custom hex + size presets & slider
    RowLayout {
      id: styleRow
      Layout.fillWidth: true
      spacing: Commons.Style.spacing.lg

      Row {
        spacing: Commons.Style.spacing.xs
        Layout.alignment: Qt.AlignVCenter
        opacity: bar.activeTool === "blur" ? 0.38 : 1.0
        enabled: bar.activeTool !== "blur"

        PlainText {
          text: bar.strings.t("draw.colorLabel")
          color: Commons.Util.alpha(Commons.Color.popups.text, 0.62)
          font.family: Commons.Style.font.family
          font.pixelSize: Commons.Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
          rightPadding: Commons.Style.spacing.xs
        }

        Repeater {
          model: Model.DRAW_SWATCHES

          delegate: Item {
            id: swatchItem
            required property string modelData
            readonly property bool selected: bar.brushColor.toLowerCase() === modelData.toLowerCase()
            readonly property int boxSize: Commons.Style.space(20)
            width: boxSize
            height: boxSize
            anchors.verticalCenter: parent.verticalCenter

            Rectangle {
              anchors.fill: parent
              radius: Math.min(Commons.Style.cornerRadius, Math.round(width / 2))
              color: "transparent"
              border.width: swatchItem.selected ? 2 : (swatchMouse.containsMouse ? 1 : 0)
              border.color: swatchItem.selected
                ? Commons.Color.accent
                : Commons.Util.alpha(Commons.Color.popups.text, 0.48)
            }

            Rectangle {
              anchors.fill: parent
              anchors.margins: swatchItem.selected ? Commons.Style.space(3) : Commons.Style.space(2)
              radius: Math.min(Math.max(0, Commons.Style.cornerRadius - 1), Math.round(width / 2))
              color: swatchItem.modelData
              border.width: 1
              border.color: bar._contrastRing(swatchItem.modelData)
            }

            MouseArea {
              id: swatchMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: {
                bar.colorPicked(swatchItem.modelData)
                if (bar.customColorOpen) bar.closeCustomColor()
              }
            }
          }
        }

        Button {
          anchors.verticalCenter: parent.verticalCenter
          iconText: "󰸌"
          iconSize: Commons.Style.font.bodySmall
          selected: bar.customColorOpen || bar.isCustomColor
          bordered: !selected
          tooltipText: Model.neutralizeMarkup(bar.strings.t("draw.customColorTooltip"))
          verticalPadding: Commons.Style.spacing.xxs
          horizontalPadding: Commons.Style.spacing.xs
          onClicked: {
            if (bar.customColorOpen) bar.closeCustomColor()
            else bar.openCustomColor()
          }
        }
      }

      Rectangle {
        Layout.alignment: Qt.AlignVCenter
        Layout.preferredWidth: 1
        Layout.preferredHeight: Commons.Style.space(16)
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.14)
      }

      Row {
        spacing: Commons.Style.spacing.xs
        Layout.alignment: Qt.AlignVCenter

        PlainText {
          text: bar.activeTool === "blur" ? bar.strings.t("draw.blockLabel") : bar.strings.t("draw.sizeLabel")
          color: Commons.Util.alpha(Commons.Color.popups.text, 0.62)
          font.family: Commons.Style.font.family
          font.pixelSize: Commons.Style.font.caption
          anchors.verticalCenter: parent.verticalCenter
          rightPadding: Commons.Style.spacing.xs
        }

        Repeater {
          model: Model.DRAW_SIZE_PRESETS

          delegate: Rectangle {
            id: presetBtn
            required property int modelData
            readonly property bool selected: bar.brushSize === modelData
            readonly property int dotDiameter: Math.max(5, Math.min(Commons.Style.space(14), Math.round(Commons.Style.space(3 + Math.sqrt(modelData) * 2.4))))
            width: Commons.Style.space(20)
            height: Commons.Style.space(20)
            anchors.verticalCenter: parent.verticalCenter
            radius: Commons.Style.cornerRadius
            color: selected
              ? Commons.Style.selectedFillFor(Commons.Color.popups.text, Commons.Color.accent)
              : (presetMouse.containsMouse ? Commons.Style.hoverFill : "transparent")
            border.width: selected ? 1 : (presetMouse.containsMouse ? 1 : 0)
            border.color: selected
              ? Commons.Color.accent
              : Commons.Util.alpha(Commons.Color.popups.text, 0.25)

            Rectangle {
              anchors.centerIn: parent
              width: presetBtn.dotDiameter
              height: presetBtn.dotDiameter
              radius: bar.activeTool === "blur" ? 2 : width / 2
              color: bar.activeTool === "blur" ? Commons.Color.popups.text : bar.brushColor
              border.width: 1
              border.color: bar._contrastRing(bar.activeTool === "blur" ? String(Commons.Color.popups.text) : bar.brushColor)
            }

            MouseArea {
              id: presetMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: bar.sizePicked(presetBtn.modelData)
            }
          }
        }

        PanelSlider {
          id: sizeSlider
          anchors.verticalCenter: parent.verticalCenter
          implicitWidth: Commons.Style.space(92)
          minimum: Model.MIN_BRUSH_SIZE
          maximum: Model.MAX_BRUSH_SIZE
          step: 1
          integer: true
          value: bar.brushSize
          trackColor: Commons.Util.alpha(Commons.Color.popups.text, 0.18)
          fillColor: Commons.Color.accent
          knobColor: Commons.Color.popups.text
          knobSize: Math.max(12, Commons.Style.space(12))
          onMoved: function(v) { bar.sizePicked(Model.clampBrushSize(v)) }
          onReleased: function(v) { bar.sizePicked(Model.clampBrushSize(v)) }
        }

        PlainText {
          anchors.verticalCenter: parent.verticalCenter
          width: Commons.Style.space(34)
          horizontalAlignment: Text.AlignRight
          text: bar.strings.t("draw.sizePx").arg(Commons.I18n.formatNumber(bar.brushSize))
          color: Commons.Util.alpha(Commons.Color.popups.text, 0.78)
          font.family: Commons.Style.font.family
          font.pixelSize: Commons.Style.font.caption
        }
      }

      Item { Layout.fillWidth: true }

      PlainText {
        visible: bar.strokeCount > 0
        Layout.alignment: Qt.AlignVCenter
        text: bar.strings.tn("draw.strokeCount", bar.strokeCount).arg(Commons.I18n.formatNumber(bar.strokeCount))
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.54)
        font.family: Commons.Style.font.family
        font.pixelSize: Commons.Style.font.caption
      }
    }

    // ---- Optional inline custom #RRGGBB hex input row
    RowLayout {
      visible: bar.customColorOpen
      Layout.fillWidth: true
      spacing: Commons.Style.spacing.sm

      Rectangle {
        Layout.preferredWidth: Commons.Style.space(20)
        Layout.preferredHeight: Commons.Style.space(20)
        radius: Math.min(Commons.Style.cornerRadius, Math.round(Commons.Style.space(20) / 2))
        color: Model.isValidHexColorInput(hexField.text)
          ? Model.sanitizeHexColor(hexField.text, bar.brushColor)
          : bar.brushColor
        border.width: 1
        border.color: bar._contrastRing(color)
        Layout.alignment: Qt.AlignVCenter
      }

      TextField {
        id: hexField
        Layout.preferredWidth: Commons.Style.space(128)
        foreground: Commons.Color.popups.text
        placeholderText: bar.strings.t("draw.customColorPlaceholder")
        maximumLength: 7
        font.pixelSize: Commons.Style.font.caption
        verticalPadding: Commons.Style.spacing.xs
        onAccepted: bar.applyCustomColor()
        Keys.onEscapePressed: bar.closeCustomColor()
      }

      Button {
        iconText: "󰄬"
        text: bar.strings.t("draw.applyColor")
        fontSize: Commons.Style.font.caption
        iconSize: Commons.Style.font.bodySmall
        bordered: true
        selected: true
        enabled: Model.isValidHexColorInput(hexField.text)
        verticalPadding: Commons.Style.spacing.xxs
        horizontalPadding: Commons.Style.spacing.md
        onClicked: bar.applyCustomColor()
      }

      Button {
        iconText: "󰅖"
        verticalPadding: Commons.Style.spacing.xxs
        horizontalPadding: Commons.Style.spacing.xs
        onClicked: bar.closeCustomColor()
      }

      Item { Layout.fillWidth: true }
    }
  }
}
