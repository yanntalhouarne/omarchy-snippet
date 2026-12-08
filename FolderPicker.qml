import QtQuick
import QtQuick.Layouts
import Qt.labs.folderlistmodel
import Quickshell.Io
import qs.Commons as Commons
import qs.Ui
import "SnippetModel.js" as Model

// Native, Omarchy-themed inline folder browser powered by Qt's FolderListModel.
// Runs directly inside omarchy-shell so it never conflicts with layer-shell
// exclusive keyboard grabs or unstyled external portal dialogs.
ColumnLayout {
  id: picker

  required property var strings
  property string homeDir: ""
  property string defaultSaveDir: ""
  property var xdgDirs: ({})
  property string currentPath: ""
  property int listHeight: Commons.Style.space(168)
  property bool showHidden: false
  property bool dirExists: true
  property bool newFolderOpen: false
  property string newFolderError: ""
  property bool creatingFolder: false
  property string filterQuery: ""
  readonly property string normalizedFilter: filterQuery.trim().toLowerCase()
  readonly property int visibleMatchCount: {
    var total = folderModel.count
    var q = normalizedFilter
    if (!q) return total
    var hits = 0
    for (var i = 0; i < total; i++) {
      var name = String(folderModel.get(i, "fileName") || "").toLowerCase()
      if (name.indexOf(q) !== -1) hits += 1
    }
    return hits
  }

  signal pathPicked(string absolutePath)

  readonly property string chevronGlyph: Commons.I18n.rightToLeft ? "‹" : "›"
  readonly property var quickPlaces: Model.buildQuickPlaces(
    picker.defaultSaveDir,
    picker.xdgDirs,
    picker.homeDir,
    {
      screenshots: picker.strings ? picker.strings.t("folderPicker.placeScreenshots") : "Screenshots",
      pictures: picker.strings ? picker.strings.t("folderPicker.placePictures") : "Pictures",
      downloads: picker.strings ? picker.strings.t("folderPicker.placeDownloads") : "Downloads",
      documents: picker.strings ? picker.strings.t("folderPicker.placeDocuments") : "Documents",
      desktop: picker.strings ? picker.strings.t("folderPicker.placeDesktop") : "Desktop",
      home: picker.strings ? picker.strings.t("folderPicker.placeHome") : "Home"
    }
  )
  readonly property var breadcrumbs: Model.pathBreadcrumbs(picker.currentPath, picker.homeDir)
  readonly property bool canGoUp: picker.currentPath !== "" && picker.currentPath !== "/"

  spacing: Commons.Style.spacing.md

  function navigateTo(rawPath) {
    var clean = Model.sanitizeDirectoryPath(rawPath, picker.homeDir)
    if (!clean) return
    picker.newFolderOpen = false
    picker.newFolderError = ""
    picker.filterQuery = ""
    filterField.text = ""
    if (picker.currentPath !== clean) {
      picker.currentPath = clean
    } else {
      _refreshExists()
    }
    picker.pathPicked(clean)
  }

  function openNewFolder() {
    picker.newFolderError = ""
    newFolderField.text = ""
    picker.newFolderOpen = true
    Qt.callLater(function() { newFolderField.forceActiveFocus() })
  }

  function closeNewFolder() {
    picker.newFolderOpen = false
    picker.newFolderError = ""
  }

  function submitNewFolder() {
    if (picker.creatingFolder) return
    var cleanName = Model.sanitizeFolderName(newFolderField.text)
    if (!cleanName) {
      picker.newFolderError = picker.strings.t("folderPicker.invalidNewFolder")
      newFolderField.forceActiveFocus()
      return
    }
    var base = Model.sanitizeDirectoryPath(picker.currentPath, picker.homeDir)
    if (!base) {
      picker.newFolderError = picker.strings.t("folderPicker.createFailed")
      return
    }
    var target = Model.joinPath(base, cleanName)
    if (!target) {
      picker.newFolderError = picker.strings.t("folderPicker.createFailed")
      return
    }
    picker.newFolderError = ""
    picker.creatingFolder = true
    mkdirProc.targetPath = target
    mkdirProc.enterOnSuccess = true
    mkdirProc.command = ["mkdir", "-p", "--", target]
    mkdirProc.running = true
  }

  function createCurrentFolder() {
    if (picker.creatingFolder) return
    var base = Model.sanitizeDirectoryPath(picker.currentPath, picker.homeDir)
    if (!base) return
    picker.newFolderError = ""
    picker.creatingFolder = true
    mkdirProc.targetPath = base
    mkdirProc.enterOnSuccess = false
    mkdirProc.command = ["mkdir", "-p", "--", base]
    mkdirProc.running = true
  }

  function _refreshExists() {
    var clean = Model.sanitizeDirectoryPath(picker.currentPath, picker.homeDir)
    if (!clean) {
      picker.dirExists = false
      return
    }
    if (existsProc.running) existsProc.running = false
    existsProc.checkedPath = clean
    existsProc.command = ["test", "-d", clean]
    existsProc.running = true
  }

  onCurrentPathChanged: {
    folderList.contentY = 0
    _refreshExists()
  }

  Component.onCompleted: _refreshExists()
  Component.onDestruction: {
    if (existsProc.running) existsProc.running = false
    if (mkdirProc.running) mkdirProc.running = false
  }

  Process {
    id: existsProc
    property string checkedPath: ""
    onExited: function(code) {
      if (checkedPath !== picker.currentPath) return
      picker.dirExists = (code === 0)
    }
  }

  Process {
    id: mkdirProc
    property string targetPath: ""
    property bool enterOnSuccess: false
    onExited: function(code) {
      picker.creatingFolder = false
      if (code !== 0) {
        picker.newFolderError = picker.strings.t("folderPicker.createFailed")
        return
      }
      picker.newFolderOpen = false
      picker.newFolderError = ""
      if (enterOnSuccess && targetPath) {
        picker.navigateTo(targetPath)
      } else {
        picker.dirExists = true
        // Force FolderListModel reload after creating a previously missing folder
        var url = Model.toFileUrl(picker.currentPath)
        folderModel.folder = ""
        folderModel.folder = url
      }
    }
  }

  FolderListModel {
    id: folderModel
    folder: picker.visible && picker.currentPath && picker.dirExists ? Model.toFileUrl(picker.currentPath) : ""
    showDirs: true
    showFiles: false
    showDotAndDotDot: false
    showHidden: picker.showHidden
    sortField: FolderListModel.Name
    sortCaseSensitive: false
  }

  // ---- One-click quick destination chips
  Flow {
    Layout.fillWidth: true
    spacing: Commons.Style.spacing.xs

    Repeater {
      model: picker.quickPlaces

      delegate: Button {
        required property var modelData
        iconText: modelData.icon
        text: modelData.label
        fontSize: Commons.Style.font.caption
        iconSize: Commons.Style.font.bodySmall
        selected: picker.currentPath === modelData.path
        bordered: picker.currentPath !== modelData.path
        verticalPadding: Commons.Style.spacing.xxs
        horizontalPadding: Commons.Style.spacing.md
        tooltipText: Model.neutralizeMarkup(Model.displayPath(modelData.path, picker.homeDir))
        onClicked: picker.navigateTo(modelData.path)
      }
    }
  }

  // ---- Up button + clickable breadcrumbs + hidden toggle + New folder
  RowLayout {
    Layout.fillWidth: true
    spacing: Commons.Style.spacing.xs

    Button {
      iconText: "󰁝"
      enabled: picker.canGoUp
      bordered: true
      tooltipText: Model.neutralizeMarkup(picker.strings.t("folderPicker.upTooltip"))
      verticalPadding: Commons.Style.spacing.xs
      horizontalPadding: Commons.Style.spacing.md
      onClicked: picker.navigateTo(Model.parentDirectory(picker.currentPath))
    }

    Rectangle {
      Layout.fillWidth: true
      Layout.preferredHeight: Math.max(Commons.Style.space(26), crumbRow.implicitHeight + Commons.Style.spacing.xxs * 2)
      radius: Commons.Style.cornerRadius
      color: Commons.Util.alpha(Commons.Color.popups.text, 0.04)
      border.width: 1
      border.color: Commons.Util.alpha(Commons.Color.popups.text, 0.14)
      clip: true

      Flickable {
        id: crumbFlick
        anchors.fill: parent
        anchors.leftMargin: Commons.Style.spacing.sm
        anchors.rightMargin: Commons.Style.spacing.sm
        contentWidth: crumbRow.implicitWidth
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        onContentWidthChanged: {
          if (contentWidth > width) contentX = contentWidth - width
          else contentX = 0
        }

        Row {
          id: crumbRow
          anchors.verticalCenter: parent.verticalCenter
          spacing: Commons.Style.spacing.xxs

          Repeater {
            model: picker.breadcrumbs

            delegate: Row {
              id: crumbItem
              required property var modelData
              required property int index
              readonly property bool isLast: index === picker.breadcrumbs.length - 1
              spacing: Commons.Style.spacing.xxs
              anchors.verticalCenter: parent.verticalCenter

              PlainText {
                visible: crumbItem.index > 0
                text: picker.chevronGlyph
                color: Commons.Util.alpha(Commons.Color.popups.text, 0.36)
                font.family: Commons.Style.font.family
                font.pixelSize: Commons.Style.font.caption
                anchors.verticalCenter: parent.verticalCenter
              }

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                radius: Commons.Style.cornerRadius
                width: crumbText.implicitWidth + Commons.Style.spacing.sm * 2
                height: crumbText.implicitHeight + Commons.Style.spacing.xxs * 2
                color: crumbItem.modelData.clickable && !crumbItem.isLast && crumbMouse.containsMouse
                  ? Commons.Style.hoverFill
                  : "transparent"

                PlainText {
                  id: crumbText
                  anchors.centerIn: parent
                  text: crumbItem.modelData.label
                  color: crumbItem.isLast
                    ? Commons.Color.popups.text
                    : Commons.Util.alpha(Commons.Color.popups.text, crumbItem.modelData.clickable ? 0.72 : 0.45)
                  font.family: Commons.Style.font.family
                  font.pixelSize: Commons.Style.font.caption
                  font.bold: crumbItem.isLast
                }

                MouseArea {
                  id: crumbMouse
                  anchors.fill: parent
                  enabled: crumbItem.modelData.clickable && !crumbItem.isLast
                  hoverEnabled: true
                  cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                  onClicked: picker.navigateTo(crumbItem.modelData.path)
                }
              }
            }
          }
        }
      }
    }

    Button {
      iconText: picker.showHidden ? "󰛐" : "󰛑"
      selected: picker.showHidden
      bordered: !picker.showHidden
      tooltipText: Model.neutralizeMarkup(picker.strings.t("folderPicker.hiddenTooltip"))
      verticalPadding: Commons.Style.spacing.xs
      horizontalPadding: Commons.Style.spacing.md
      onClicked: picker.showHidden = !picker.showHidden
    }

    Button {
      iconText: "󰮝"
      text: picker.strings.t("folderPicker.newFolder")
      fontSize: Commons.Style.font.caption
      iconSize: Commons.Style.font.bodySmall
      selected: picker.newFolderOpen
      bordered: !picker.newFolderOpen
      tooltipText: Model.neutralizeMarkup(picker.strings.t("folderPicker.newFolderTooltip"))
      verticalPadding: Commons.Style.spacing.xs
      horizontalPadding: Commons.Style.spacing.md
      onClicked: {
        if (picker.newFolderOpen) picker.closeNewFolder()
        else picker.openNewFolder()
      }
    }
  }

  // ---- Optional inline New Folder bar
  RowLayout {
    visible: picker.newFolderOpen
    Layout.fillWidth: true
    spacing: Commons.Style.spacing.xs

    TextField {
      id: newFolderField
      Layout.fillWidth: true
      foreground: Commons.Color.popups.text
      placeholderText: picker.strings.t("folderPicker.newFolderPlaceholder")
      verticalPadding: Commons.Style.spacing.xs
      onAccepted: picker.submitNewFolder()
      Keys.onEscapePressed: picker.closeNewFolder()
    }

    Button {
      iconText: "󰄬"
      text: picker.strings.t("folderPicker.create")
      bordered: true
      selected: true
      enabled: !picker.creatingFolder
      verticalPadding: Commons.Style.spacing.xs
      horizontalPadding: Commons.Style.spacing.md
      onClicked: picker.submitNewFolder()
    }

    Button {
      text: picker.strings.t("folderPicker.cancel")
      verticalPadding: Commons.Style.spacing.xs
      horizontalPadding: Commons.Style.spacing.md
      onClicked: picker.closeNewFolder()
    }
  }

  PlainText {
    visible: picker.newFolderError !== ""
    Layout.fillWidth: true
    text: picker.newFolderError
    color: Commons.Color.urgent
    font.family: Commons.Style.font.family
    font.pixelSize: Commons.Style.font.caption
    wrapMode: Text.WordWrap
  }

  // ---- Inline folder search / filter input (shown when current folder has entries)
  RowLayout {
    visible: picker.dirExists && (folderModel.count > 0 || picker.filterQuery !== "")
    Layout.fillWidth: true
    spacing: Commons.Style.spacing.xs

    TextField {
      id: filterField
      Layout.fillWidth: true
      foreground: Commons.Color.popups.text
      placeholderText: picker.strings.t("folderPicker.filterPlaceholder")
      font.pixelSize: Commons.Style.font.caption
      verticalPadding: Commons.Style.spacing.xs
      onTextChanged: picker.filterQuery = text
      Keys.onEscapePressed: function(event) {
        if (text !== "") {
          text = ""
          picker.filterQuery = ""
          event.accepted = true
        } else {
          event.accepted = false
        }
      }
      onAccepted: {
        var q = picker.normalizedFilter
        if (!q) return
        for (var i = 0; i < folderModel.count; i++) {
          var name = String(folderModel.get(i, "fileName") || "").toLowerCase()
          if (name.indexOf(q) !== -1) {
            var fp = String(folderModel.get(i, "filePath") || "")
            if (fp) picker.navigateTo(fp)
            return
          }
        }
      }
    }

    Button {
      visible: picker.filterQuery !== ""
      iconText: "󰅖"
      tooltipText: Model.neutralizeMarkup(picker.strings.t("folderPicker.filterClearTooltip"))
      verticalPadding: Commons.Style.spacing.xxs
      horizontalPadding: Commons.Style.spacing.sm
      onClicked: {
        filterField.text = ""
        picker.filterQuery = ""
      }
    }
  }

  // ---- Scrollable clickable subfolder list
  Rectangle {
    Layout.fillWidth: true
    Layout.preferredHeight: picker.listHeight
    radius: Commons.Style.cornerRadius
    color: Commons.Util.alpha(Commons.Color.popups.text, 0.03)
    border.width: 1
    border.color: Commons.Util.alpha(Commons.Color.popups.text, 0.14)
    clip: true

    ListView {
      id: folderList
      anchors.fill: parent
      anchors.margins: Commons.Style.spacing.xs
      visible: picker.dirExists && picker.visibleMatchCount > 0
      model: folderModel
      spacing: 0
      boundsBehavior: Flickable.StopAtBounds
      clip: true

      WheelScroll {
        flickable: folderList
        stepHeight: Commons.Style.spacing.popupRowHeight
      }

      delegate: Item {
        id: dirWrap
        required property string fileName
        required property string filePath
        readonly property bool matches: picker.normalizedFilter === ""
          || fileName.toLowerCase().indexOf(picker.normalizedFilter) !== -1

        visible: matches
        width: folderList.width
        height: matches ? Commons.Style.spacing.popupRowHeight + Commons.Style.spacing.xxs : 0

        Rectangle {
          id: dirRow
          width: parent.width
          height: Commons.Style.spacing.popupRowHeight
          radius: Commons.Style.cornerRadius
          color: dirMouse.containsMouse ? Commons.Style.hoverFill : "transparent"

          RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Commons.Style.spacing.controlPaddingX
            anchors.rightMargin: Commons.Style.spacing.controlPaddingX
            spacing: Commons.Style.spacing.md

            PlainText {
              text: "󰉋"
              color: Commons.Color.accent
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.body
              Layout.alignment: Qt.AlignVCenter
            }

            PlainText {
              text: Model.sanitizePlainText(dirWrap.fileName, 140)
              color: Commons.Color.popups.text
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.body
              elide: Text.ElideRight
              Layout.fillWidth: true
              Layout.alignment: Qt.AlignVCenter
            }

            PlainText {
              text: picker.chevronGlyph
              color: Commons.Util.alpha(Commons.Color.popups.text, dirMouse.containsMouse ? 0.72 : 0.30)
              font.family: Commons.Style.font.family
              font.pixelSize: Commons.Style.font.body
              Layout.alignment: Qt.AlignVCenter
            }
          }

          MouseArea {
            id: dirMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: picker.navigateTo(dirWrap.filePath)
          }
        }
      }
    }

    // No filter matches state
    PlainText {
      visible: picker.dirExists && folderModel.count > 0 && picker.visibleMatchCount === 0
      anchors.centerIn: parent
      width: Math.min(parent.width - Commons.Style.spacing.huge * 2, Commons.Style.space(360))
      horizontalAlignment: Text.AlignHCenter
      wrapMode: Text.WordWrap
      text: picker.strings.t("folderPicker.noMatches").arg(Model.sanitizePlainText(picker.filterQuery, 60))
      color: Commons.Util.alpha(Commons.Color.popups.text, 0.56)
      font.family: Commons.Style.font.family
      font.pixelSize: Commons.Style.font.caption
    }

    // Subtle scroll indicator thumb when list overflows
    Rectangle {
      visible: folderList.visible && folderList.contentHeight > folderList.height + 2
      anchors.right: parent.right
      anchors.rightMargin: Commons.Style.space(2)
      width: Commons.Style.space(3)
      radius: Math.min(Commons.Style.cornerRadius, width / 2)
      color: Commons.Util.alpha(Commons.Color.popups.text, 0.24)
      y: Commons.Style.spacing.xs + (folderList.height - height) * (folderList.contentY / Math.max(1, folderList.contentHeight - folderList.height))
      height: Math.max(Commons.Style.space(18), folderList.height * (folderList.height / Math.max(1, folderList.contentHeight)))
    }

    // Empty folder state
    Column {
      visible: picker.dirExists && folderModel.count === 0 && folderModel.status === FolderListModel.Ready
      anchors.centerIn: parent
      width: Math.min(parent.width - Commons.Style.spacing.huge * 2, Commons.Style.space(360))
      spacing: Commons.Style.spacing.xs

      PlainText {
        anchors.horizontalCenter: parent.horizontalCenter
        text: "󰉖"
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.36)
        font.family: Commons.Style.font.family
        font.pixelSize: Commons.Style.font.iconLarge
      }

      PlainText {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: picker.strings.t("folderPicker.empty")
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.54)
        font.family: Commons.Style.font.family
        font.pixelSize: Commons.Style.font.caption
      }
    }

    // Missing folder state (e.g. brand-new ~/Pictures/Screenshots before first save)
    Column {
      visible: !picker.dirExists
      anchors.centerIn: parent
      width: Math.min(parent.width - Commons.Style.spacing.huge * 2, Commons.Style.space(380))
      spacing: Commons.Style.spacing.md

      PlainText {
        width: parent.width
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        text: picker.strings.t("folderPicker.missing")
        color: Commons.Util.alpha(Commons.Color.popups.text, 0.64)
        font.family: Commons.Style.font.family
        font.pixelSize: Commons.Style.font.caption
      }

      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: Commons.Style.spacing.xs

        Button {
          iconText: "󰮝"
          text: picker.strings.t("folderPicker.createNow")
          bordered: true
          enabled: !picker.creatingFolder
          fontSize: Commons.Style.font.caption
          iconSize: Commons.Style.font.bodySmall
          verticalPadding: Commons.Style.spacing.xxs
          horizontalPadding: Commons.Style.spacing.md
          onClicked: picker.createCurrentFolder()
        }

        Button {
          visible: picker.canGoUp
          iconText: "󰁝"
          text: picker.strings.t("folderPicker.goParent")
          bordered: true
          fontSize: Commons.Style.font.caption
          iconSize: Commons.Style.font.bodySmall
          verticalPadding: Commons.Style.spacing.xxs
          horizontalPadding: Commons.Style.spacing.md
          onClicked: picker.navigateTo(Model.parentDirectory(picker.currentPath))
        }
      }
    }
  }
}
