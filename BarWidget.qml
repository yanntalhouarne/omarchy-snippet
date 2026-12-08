import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons as Commons
import qs.Ui
import "SnippetModel.js" as Model

// Bar entry for Snippet: a scissors icon placed on the top-right bar by
// default. Left-click starts an instant region snip; middle-click captures
// the focused monitor; right-click opens capture modes, live options, and
// a graphical default save folder chooser.
BarWidget {
  id: root
  moduleName: "io.github.yanntalhouarne.omarchy-snippet"

  readonly property string pluginId: "io.github.yanntalhouarne.omarchy-snippet"
  readonly property string homeDir: String(Quickshell.env("HOME") || "")
  readonly property string envScreenshotDir: String(Quickshell.env("OMARCHY_SCREENSHOT_DIR") || "")

  property bool popupOpen: false
  // Exposed so `omarchy agent look plugin --set snipActive=true` can preview
  // the active/capturing highlight without triggering a real screenshot.
  property bool snipActive: false
  property string _pendingMode: "region"
  property int _pendingDelay: 0

  readonly property string configuredSaveDir: String(root.setting("saveDir", "") || "")
  readonly property bool closeAfterCopy: root.setting("closeAfterCopy", false) === true
  readonly property bool closeAfterSave: root.setting("closeAfterSave", false) === true
  readonly property bool includeCursor: root.setting("includeCursor", false) === true
  readonly property bool notifyOnAction: root.setting("notifyOnAction", true) !== false

  readonly property string shownSaveDir: {
    var resolved = Model.resolveDefaultSaveDir(configuredSaveDir, envScreenshotDir, "", homeDir)
    return Model.displayPath(resolved || "~/Pictures/Screenshots", homeDir)
  }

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

  function _updateSetting(key, value) {
    if (!root.bar || !root.bar.shell || typeof root.bar.shell.updateEntryInline !== "function")
      return
    var patch = ({})
    patch[key] = value
    var next = Model.mergeInlineSettings(root.settings, patch)
    root.bar.shell.updateEntryInline(root.moduleName, next)
  }

  function _buildPayload(mode, delaySec) {
    var normalized = "region"
    if (mode === "fullscreen") normalized = "fullscreen"
    else if (mode === "chooseFolder") normalized = "chooseFolder"
    var payload = {
      mode: normalized,
      delay: Math.max(0, Math.round(Number(delaySec) || 0)),
      screenName: root.screenName,
      saveDir: root.configuredSaveDir,
      closeAfterCopy: root.closeAfterCopy,
      closeAfterSave: root.closeAfterSave,
      includeCursor: root.includeCursor,
      notifyOnAction: root.notifyOnAction
    }
    return JSON.stringify(payload)
  }

  function startSnip(mode, delaySec, waitForPopupFade) {
    if (root.bar && typeof root.bar.hideTooltip === "function")
      root.bar.hideTooltip(button)
    var wasPopupOpen = root.popupOpen
    root.popupOpen = false
    root._pendingMode = mode
    root._pendingDelay = Math.max(0, Math.round(Number(delaySec) || 0))
    if (mode === "chooseFolder") {
      // No screen capture needed — open immediately after closing the popup.
      launchTimer.interval = 20
    } else {
      // Wait briefly so the bar tooltip or closing PopupCard unmaps before grim
      // freezes the screen. Only runs during the handoff; zero timers when idle.
      launchTimer.interval = (waitForPopupFade || wasPopupOpen)
        ? Math.max(60, Commons.Style.duration(150) + 40)
        : 55
    }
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
    contentWidth: popup.fittedContentWidth(
      Math.max(Commons.Style.space(264), menuColumn.desiredWidth + Commons.Style.spacing.lg * 2 + Commons.Style.space(12)))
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
        closeCopyOpt.naturalWidth,
        closeSaveOpt.naturalWidth,
        cursorOpt.naturalWidth,
        notifyOpt.naturalWidth
      )

      // ---- Header
      Row {
        id: headerRow
        spacing: Commons.Style.spacing.md
        leftPadding: Commons.Style.spacing.controlPaddingX
        rightPadding: Commons.Style.spacing.controlPaddingX
        topPadding: Commons.Style.spacing.xxs
        bottomPadding: Commons.Style.spacing.sm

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

      PanelSeparator { foreground: Commons.Color.popups.text }

      // ---- Capture modes
      PanelSectionHeader {
        text: strings.t("menu.captureSection")
        foreground: Commons.Color.popups.text
        leftPadding: Commons.Style.spacing.controlPaddingX
        topPadding: Commons.Style.spacing.md
        bottomPadding: Commons.Style.spacing.xxs
      }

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

      Item { width: 1; height: Commons.Style.spacing.xs }
      PanelSeparator { foreground: Commons.Color.popups.text }

      // ---- Live toggle options (persisted to shell.json inline entry)
      PanelSectionHeader {
        text: strings.t("menu.optionsSection")
        foreground: Commons.Color.popups.text
        leftPadding: Commons.Style.spacing.controlPaddingX
        topPadding: Commons.Style.spacing.md
        bottomPadding: Commons.Style.spacing.xxs
      }

      component OptionRow: Rectangle {
        id: opt
        property string label: ""
        property bool checked: false
        signal toggled()

        readonly property real naturalWidth: optLabel.implicitWidth + optSwitch.implicitWidth
          + Commons.Style.spacing.controlPaddingX * 2 + Commons.Style.spacing.xl

        width: menuColumn.width
        height: Commons.Style.spacing.popupRowHeight
        radius: Commons.Style.cornerRadius
        color: optMouse.containsMouse ? Commons.Style.hoverFill : "transparent"

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: Commons.Style.spacing.controlPaddingX
          anchors.rightMargin: Commons.Style.spacing.controlPaddingX
          spacing: Commons.Style.spacing.md

          PlainText {
            id: optLabel
            text: opt.label
            color: Commons.Color.popups.text
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.body
            elide: Text.ElideRight
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
          }

          ToggleSwitch {
            id: optSwitch
            checked: opt.checked
            foreground: Commons.Color.popups.text
            accent: Commons.Color.accent
            interactive: false
            Layout.alignment: Qt.AlignVCenter
          }
        }

        MouseArea {
          id: optMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: opt.toggled()
        }
      }

      OptionRow {
        id: closeCopyOpt
        label: strings.t("menu.closeAfterCopy")
        checked: root.closeAfterCopy
        onToggled: root._updateSetting("closeAfterCopy", !root.closeAfterCopy)
      }

      OptionRow {
        id: closeSaveOpt
        label: strings.t("menu.closeAfterSave")
        checked: root.closeAfterSave
        onToggled: root._updateSetting("closeAfterSave", !root.closeAfterSave)
      }

      OptionRow {
        id: cursorOpt
        label: strings.t("menu.includeCursor")
        checked: root.includeCursor
        onToggled: root._updateSetting("includeCursor", !root.includeCursor)
      }

      OptionRow {
        id: notifyOpt
        label: strings.t("menu.notifications")
        checked: root.notifyOnAction
        onToggled: root._updateSetting("notifyOnAction", !root.notifyOnAction)
      }

      Item { width: 1; height: Commons.Style.spacing.xs }
      PanelSeparator { foreground: Commons.Color.popups.text }

      // ---- Clickable default save folder launcher
      PanelSectionHeader {
        text: strings.t("menu.saveFolderSection")
        foreground: Commons.Color.popups.text
        leftPadding: Commons.Style.spacing.controlPaddingX
        topPadding: Commons.Style.spacing.md
        bottomPadding: Commons.Style.spacing.xxs
      }

      Rectangle {
        width: parent.width
        height: Commons.Style.spacing.popupRowHeight
        radius: Commons.Style.cornerRadius
        color: folderRowMouse.containsMouse ? Commons.Style.hoverFill : "transparent"

        RowLayout {
          anchors.fill: parent
          anchors.leftMargin: Commons.Style.spacing.controlPaddingX
          anchors.rightMargin: Commons.Style.spacing.controlPaddingX
          spacing: Commons.Style.spacing.md

          PlainText {
            text: "󰉖"
            color: Commons.Color.accent
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.body
            Layout.alignment: Qt.AlignVCenter
          }

          PlainText {
            text: root.shownSaveDir
            color: Commons.Color.popups.text
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.bodySmall
            elide: Text.ElideMiddle
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
          }

          PlainText {
            text: Commons.I18n.rightToLeft ? "‹" : "›"
            color: Commons.Util.alpha(Commons.Color.popups.text, folderRowMouse.containsMouse ? 0.8 : 0.4)
            font.family: Commons.Style.font.family
            font.pixelSize: Commons.Style.font.body
            Layout.alignment: Qt.AlignVCenter
          }
        }

        MouseArea {
          id: folderRowMouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.startSnip("chooseFolder", 0, false)
        }
      }

      Item { width: 1; height: Commons.Style.spacing.xs }
      PanelSeparator { foreground: Commons.Color.popups.text; strength: 0.08 }

      PlainText {
        id: hintLabel
        width: parent.width
        leftPadding: Commons.Style.spacing.controlPaddingX
        rightPadding: Commons.Style.spacing.controlPaddingX
        topPadding: Commons.Style.spacing.sm
        bottomPadding: Commons.Style.spacing.xxs
        text: strings.t("menu.hint")
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.56)
        font.family: Commons.Style.font.family
        font.pixelSize: Commons.Style.font.caption
        wrapMode: Text.WordWrap
      }
    }
  }
}
