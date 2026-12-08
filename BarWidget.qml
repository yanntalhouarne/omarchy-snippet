import QtQuick
import Quickshell
import qs.Commons as Commons
import qs.Ui
import "SnippetModel.js" as Model

// Bar entry for Snippet: a scissors icon button placed on the top-right bar
// by default. Left-click starts an instant region snip; middle-click captures
// the focused monitor; right-click opens a compact capture-mode popup card.
BarWidget {
  id: root
  moduleName: "io.github.yanntalhouarne.omarchy-snippet"

  readonly property string pluginId: "io.github.yanntalhouarne.omarchy-snippet"
  property bool popupOpen: false
  // Exposed so `omarchy agent look plugin --set snipActive=true` can preview
  // the active/capturing highlight without triggering a real screenshot.
  property bool snipActive: false
  property string _pendingMode: "region"
  property int _pendingDelay: 0

  readonly property string screenName: {
    var win = root.QsWindow.window
    return win && win.screen ? Model.sanitizeOutputName(win.screen.name) : ""
  }

  readonly property bool _overlayOpen: {
    if (!root.bar || !root.bar.shell || typeof root.bar.shell.isPluginOpen !== "function")
      return false
    return root.bar.shell.isPluginOpen(root.pluginId) === true
  }

  // Track horizontal/vertical bar sizing automatically via BarIconButton.
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  onUnderFullscreenChanged: {
    if (underFullscreen && popupOpen) close()
  }

  function close() {
    popupOpen = false
  }

  function _buildPayload(mode, delaySec) {
    var payload = {
      mode: mode === "fullscreen" ? "fullscreen" : "region",
      delay: Math.max(0, Math.round(Number(delaySec) || 0)),
      screenName: root.screenName,
      saveDir: String(root.setting("saveDir", "") || ""),
      closeAfterCopy: root.setting("closeAfterCopy", false) === true,
      closeAfterSave: root.setting("closeAfterSave", false) === true,
      includeCursor: root.setting("includeCursor", false) === true,
      notifyOnAction: root.setting("notifyOnAction", true) !== false
    }
    return JSON.stringify(payload)
  }

  function startSnip(mode, delaySec, waitForPopupFade) {
    if (root.bar && typeof root.bar.hideTooltip === "function")
      root.bar.hideTooltip(button)
    var wasPopupOpen = root.popupOpen
    root.popupOpen = false
    root._pendingMode = mode === "fullscreen" ? "fullscreen" : "region"
    root._pendingDelay = Math.max(0, Math.round(Number(delaySec) || 0))
    // Wait briefly so the bar tooltip or closing PopupCard unmaps before grim
    // freezes the screen. Only runs during the handoff; zero timers when idle.
    launchTimer.interval = (waitForPopupFade || wasPopupOpen)
      ? Math.max(60, Commons.Style.duration(150) + 40)
      : 55
    launchTimer.restart()
  }

  function _summonNow() {
    var payload = _buildPayload(root._pendingMode, root._pendingDelay)
    if (root.bar && root.bar.shell && typeof root.bar.shell.summon === "function") {
      root.bar.shell.summon(root.pluginId, payload)
    }
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  Timer {
    id: launchTimer
    interval: 55
    repeat: false
    running: false
    onTriggered: root._summonNow()
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // Material Design `md-content_cut` (U+F0190)
    text: "󰆐"
    active: root.popupOpen || root.snipActive || root._overlayOpen
    tooltipText: Model.neutralizeMarkup(strings.t("widget.tooltip"))

    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.popupOpen = !root.popupOpen
      } else if (mouseButton === Qt.MiddleButton) {
        root.startSnip("fullscreen", 0, false)
      } else {
        if (root._overlayOpen && root.bar && root.bar.shell && typeof root.bar.shell.hide === "function") {
          root.bar.shell.hide(root.pluginId)
        } else {
          root.startSnip("region", 0, false)
        }
      }
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    padding: Commons.Style.spacing.lg
    contentWidth: popup.fittedContentWidth(Math.max(Commons.Style.space(216), menuColumn.desiredWidth + Commons.Style.spacing.lg * 2 + Commons.Style.space(8)))
    contentHeight: popup.fittedContentHeight(menuColumn.implicitHeight)

    Column {
      id: menuColumn
      width: parent.width
      spacing: Commons.Style.spacing.xxs

      readonly property real desiredWidth: Math.max(
        headerRow.implicitWidth,
        regionRow.contentWidth,
        fullscreenRow.contentWidth,
        delay3Row.contentWidth,
        delay5Row.contentWidth,
        hintLabel.implicitWidth + Commons.Style.spacing.controlPaddingX * 2
      )

      Row {
        id: headerRow
        spacing: Commons.Style.spacing.md
        leftPadding: Commons.Style.spacing.controlPaddingX
        rightPadding: Commons.Style.spacing.controlPaddingX
        topPadding: Commons.Style.spacing.xxs
        bottomPadding: Commons.Style.spacing.xs

        PlainText {
          text: "󰆐"
          color: Commons.Color.accent
          font.family: Commons.Style.font.family
          font.pixelSize: Commons.Style.font.icon
          anchors.verticalCenter: parent.verticalCenter
        }

        PlainText {
          text: strings.t("menu.title")
          color: Commons.Color.popups.text
          font.family: Commons.Style.font.family
          font.pixelSize: Commons.Style.font.subtitle
          font.bold: true
          anchors.verticalCenter: parent.verticalCenter
        }
      }

      Rectangle {
        width: parent.width
        height: Commons.Style.spacing.hairline
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.12)
      }

      Item { width: 1; height: Commons.Style.spacing.xxs }

      PopupMenuRow {
        id: regionRow
        text: "󰩬  " + strings.t("menu.region")
        onTriggered: root.startSnip("region", 0, true)
      }

      PopupMenuRow {
        id: fullscreenRow
        text: "󰊓  " + strings.t("menu.fullscreen")
        onTriggered: root.startSnip("fullscreen", 0, true)
      }

      PopupMenuRow {
        id: delay3Row
        text: "󰔝  " + strings.t("menu.delay3")
        onTriggered: root.startSnip("region", 3, true)
      }

      PopupMenuRow {
        id: delay5Row
        text: "󰔛  " + strings.t("menu.delay5")
        onTriggered: root.startSnip("region", 5, true)
      }

      Item { width: 1; height: Commons.Style.spacing.xxs }

      Rectangle {
        width: parent.width
        height: Commons.Style.spacing.hairline
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.10)
      }

      PlainText {
        id: hintLabel
        width: parent.width
        leftPadding: Commons.Style.spacing.controlPaddingX
        rightPadding: Commons.Style.spacing.controlPaddingX
        topPadding: Commons.Style.spacing.sm
        bottomPadding: Commons.Style.spacing.xxs
        text: strings.t("menu.hint")
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.58)
        font.family: Commons.Style.font.family
        font.pixelSize: Commons.Style.font.caption
        elide: Text.ElideRight
      }
    }
  }
}
