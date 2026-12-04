import QtQuick
import QtQml.Models
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

Panel {
  id: root
  moduleName: "antti.wallpaper-manager"
  manageIpc: false

  property var anchorItem: null
  property var hostWidget: null

  property string pictureDir: settings && settings.pictureDir ? settings.pictureDir : "~/Pictures"
  property var wallpaperModel: ListModel {}
  property string currentWallpaper: ""
  property bool scanning: false
  property int cursorIndex: 0

  property string homeDir: Quickshell.env("HOME")
  property string omarchyDir: omarchyPath || "/usr/share/omarchy"

  function open() {
    root.controller.show()
    scanWallpapers()
    // Ensure the panel grabs keyboard focus so arrow keys navigate the grid
    Qt.callLater(function() {
      if (keyCatcher) keyCatcher.forceActiveFocus()
    })
  }
  function close() { root.controller.hide() }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.hostWidget || root, direction)
    return false
  }

  function expandHome(p) { return p.charAt(0) === "~" ? homeDir + p.substring(1) : p }

  // Number of columns the grid shows, for arrow-key navigation
  function columnCount() {
    return Math.max(1, Math.floor(wallpaperGrid.width / Style.space(180)))
  }

  function moveCursor(dx, dy) {
    if (wallpaperModel.count === 0) return
    var cols = columnCount()
    var idx = cursorIndex
    if (dy !== 0) idx += dy * cols
    if (dx !== 0) idx += dx
    idx = Math.max(0, Math.min(wallpaperModel.count - 1, idx))
    cursorIndex = idx
    wallpaperGrid.positionViewAtIndex(idx, GridView.Contain)
  }

  function applyCursor() {
    if (wallpaperModel.count === 0) return
    setWallpaper(wallpaperModel.get(cursorIndex).path)
  }

  function scanWallpapers() {
    if (scanning) return
    scanning = true
    wallpaperModel.clear()
    scanCurrent.running = true
    scanner.running = true
  }

  function sourceOf(p) {
    if (p.indexOf(omarchyDir + "/themes/") === 0) return "Theme"
    if (p.indexOf(homeDir + "/.config/omarchy/themes/") === 0) return "Theme"
    if (p.indexOf(homeDir + "/.config/omarchy/backgrounds/") === 0) return "Extras"
    return "Pictures"
  }

  function setWallpaper(path) {
    if (!path || path === "") return
    Quickshell.execDetached({
      command: ["/usr/bin/omarchy-theme-bg-set", path]
    })
    close()
  }

  Process {
    id: scanCurrent
    command: ["readlink", "-f", homeDir + "/.local/state/omarchy/current/background"]
    stdout: StdioCollector { onStreamFinished: { currentWallpaper = text.trim() } }
    onExited: function(c, s) { if (c !== 0) currentWallpaper = "" }
  }

  Process {
    id: scanner
    command: ["/usr/bin/sh", Qt.resolvedUrl("scripts/scan-wallpapers.sh").toString().substring(7), homeDir, omarchyDir, expandHome(pictureDir)]
    stdout: StdioCollector {
      onStreamFinished: {
        var lines = text.trim().split("\n")
        for (var i = 0; i < lines.length; i++) {
          var p = lines[i].trim()
          if (!p) continue
          wallpaperModel.append({ path: p, source: root.sourceOf(p), isCurrent: p === currentWallpaper })
        }
      }
    }
    onExited: {
      if (currentWallpaper !== "" && wallpaperModel.count > 0) {
        for (var i = 0; i < wallpaperModel.count; i++) {
          if (wallpaperModel.get(i).path === currentWallpaper) {
            wallpaperModel.setProperty(i, "isCurrent", true)
            cursorIndex = i
            wallpaperGrid.positionViewAtIndex(i, GridView.Contain)
            break
          }
        }
      }
      scanning = false
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    focusTarget: keyCatcher
    contentWidth: Style.space(1200)
    contentHeight: Style.space(520)

    PanelKeyCatcher {
      id: keyCatcher; anchors.fill: parent
      onCloseRequested: root.close()
      onTabRequested: function(d) { root.switchPanel(d) }
      onMoveRequested: function(dx, dy) { root.moveCursor(dx, dy) }
      onActivateRequested: root.applyCursor()
      onReturnRequested: root.applyCursor()

      Column {
        id: content; width: parent.width; spacing: Style.space(4); padding: Style.space(8)

        Item {
          width: parent.width; height: Style.space(22)
          Text { anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter; text: "Wallpapers"; color: root.barForeground; font.pixelSize: Style.font.subtitle; font.bold: true }
          Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: scanning ? "\u231B Scanning..." : wallpaperModel.count + " wallpapers"; color: root.barForeground; font.pixelSize: Style.font.caption; opacity: 0.6 }
        }

        Rectangle { width: parent.width; height: 1; color: root.barForeground; opacity: 0.15 }

        Item {
          id: scanArea; width: parent.width; height: Style.space(460)
          clip: true

          Rectangle {
            anchors.fill: parent; visible: scanning && wallpaperModel.count === 0; color: "transparent"
            Text { anchors.centerIn: parent; text: "Scanning for wallpapers..."; color: root.barForeground; font.pixelSize: Style.font.body; opacity: 0.5 }
          }

          GridView {
            id: wallpaperGrid; anchors.fill: parent
            cellWidth: Style.space(180); cellHeight: Style.space(152)
            model: wallpaperModel; delegate: delegate; interactive: true; boundsBehavior: Flickable.StopAtBounds
          }
        }
      }
    }
  }

  Component {
    id: delegate
    Item {
      width: Style.space(180); height: Style.space(152)

      property bool isCursor: index === root.cursorIndex

      Rectangle {
        anchors.fill: parent; anchors.margins: Style.space(2); radius: Style.space(4); color: "transparent"
        border.width: (isCurrent || isCursor) ? 2 : 1
        border.color: isCurrent ? (root.barAccent || root.barForeground)
          : isCursor ? root.barForeground
          : Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.15)

        // Cursor highlight overlay
        Rectangle {
          anchors.fill: parent; radius: Style.space(4)
          color: Qt.rgba(root.barForeground.r, root.barForeground.g, root.barForeground.b, 0.12)
          visible: isCursor && !isCurrent
        }

        Column {
          anchors.fill: parent; anchors.margins: Style.space(2); spacing: Style.space(2)
          Rectangle {
            width: parent.width; height: parent.height - Style.space(14); radius: Style.space(2)
            color: Qt.rgba(0, 0, 0, 0.3); clip: true
            Image { anchors.fill: parent; source: "file://" + path; sourceSize.width: 320; sourceSize.height: 240; fillMode: Image.PreserveAspectCrop; asynchronous: true }
          }
          Text {
            width: parent.width; height: Style.space(12)
            text: { var n = path.split("/").pop(); return n.length > 14 ? n.substring(0, 12) + "\u2026" : n }
            color: isCursor ? (root.barAccent || root.barForeground) : root.barForeground
            font.pixelSize: Style.font.caption; elide: Text.ElideRight; font.bold: isCursor
          }
        }

        MouseArea {
          anchors.fill: parent
          onClicked: {
            root.cursorIndex = index
            root.setWallpaper(path)
          }
        }
      }
    }
  }
}