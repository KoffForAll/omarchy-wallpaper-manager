import QtQuick
import qs.Commons
import qs.Commons as Commons

GridView {
  id: root

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  required property var library
  signal previewRequested()
  property string previewText: "\u25B6"

  objectName: "wallpaperGrid"

  property int columnCount: Math.max(1, Math.floor(width / Style.space(170)))
  cellWidth: Math.max(1, Math.floor(width / columnCount))
  cellHeight: Style.space(124)

  clip: true
  boundsBehavior: Flickable.StopAtBounds
  reuseItems: true
  cacheBuffer: Style.space(150)
  maximumFlickVelocity: 5200
  flickDeceleration: 2700

  model: root.library && root.library.filtered ? root.library.filtered : []
  delegate: tileComponent

  readonly property bool busy: !!(root.library && (root.library.applying || root.library.stateBusy))

  readonly property var selectedRecord: {
    var items = root.library && root.library.filtered ? root.library.filtered : []
    var idx = root.currentIndex
    if (!items || idx < 0 || idx >= items.length) return null
    return items[idx]
  }

  function move(dx, dy) {
    var items = root.library && root.library.filtered ? root.library.filtered : []
    var total = items ? items.length : 0
    if (total <= 0) return
    var cols = Math.max(1, columnCount)
    var idx = root.currentIndex
    if (idx < 0 || idx >= total) idx = 0
    if (dy !== 0) idx += dy * cols
    if (dx !== 0) idx += dx
    idx = Math.max(0, Math.min(total - 1, idx))
    root.currentIndex = idx
    root.positionViewAtIndex(idx, GridView.Contain)
  }

  function resetSelection() {
    var items = root.library && root.library.filtered ? root.library.filtered : []
    if (!items || items.length === 0) {
      root.currentIndex = 0
      return
    }
    var current = root.library && root.library.currentPath ? root.library.currentPath : ""
    var idx = -1
    if (current !== "") {
      for (var i = 0; i < items.length; i++) {
        var rec = items[i]
        if (rec && rec.path === current) {
          idx = i
          break
        }
      }
    }
    if (idx < 0) idx = 0
    root.currentIndex = idx
    Qt.callLater(function() {
      if (root.count > idx) root.positionViewAtIndex(idx, GridView.Contain)
    })
  }

  function isFavoritePath(path) {
    if (!path || !root.library) return false
    var favs = root.library.favorites
    if (!favs) return false
    for (var i = 0; i < favs.length; i++) {
      var fav = favs[i]
      if (fav === path || (fav && fav.path === path)) return true
    }
    return false
  }

  function fileUrl(path) {
    if (!path) return ""
    var p = String(path)
    if (p.indexOf("file://") === 0) return p
    var parts = p.split("/")
    for (var i = 0; i < parts.length; i++) parts[i] = encodeURIComponent(parts[i])
    return "file://" + parts.join("/")
  }

  function withAlpha(color, alpha) {
    return Qt.rgba(color.r, color.g, color.b, alpha)
  }

  function notifyThumbPriority() {
    if (!root.library || typeof root.library.prioritizeThumbs !== "function") return
    if (!(root.height > 0) || !(root.cellHeight > 0)) return
    var first = Math.floor(Math.max(0, root.contentY - root.originY) / root.cellHeight) * root.columnCount
    var start = Math.max(0, first - root.columnCount * 2)
    var end = first + (Math.ceil(root.height / root.cellHeight) + 4) * root.columnCount
    root.library.prioritizeThumbs(start, end)
  }

  Timer {
    id: thumbPriorityDelay
    interval: 90
    repeat: false
    onTriggered: root.notifyThumbPriority()
  }

  onContentYChanged: thumbPriorityDelay.restart()
  onHeightChanged: thumbPriorityDelay.restart()
  onCountChanged: thumbPriorityDelay.restart()

  function scrollWheel(pixelY, angleY) {
    var delta = 0
    if (pixelY !== 0) {
      delta = pixelY * 2.0
    } else if (angleY !== 0) {
      delta = angleY / 120 * root.cellHeight * 4
    } else {
      return false
    }
    root.cancelFlick()
    var minY = root.originY
    var maxY = root.originY + Math.max(0, root.contentHeight - root.height)
    root.contentY = Math.max(minY, Math.min(maxY, root.contentY - delta))
    return true
  }

  WheelHandler {
    target: null
    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
    onWheel: function(event) {
      if (root.scrollWheel(event.pixelDelta.y, event.angleDelta.y))
        event.accepted = true
    }
  }

  Component {
    id: tileComponent

    Item {
      id: tile
      width: root.cellWidth
      height: root.cellHeight

      required property int index
      required property var modelData
      property bool pooled: false

      readonly property var record: modelData
      readonly property string path: record && record.path ? String(record.path) : ""
      readonly property string displayName: {
        if (record && record.name) return String(record.name)
        var p = path
        var slash = p.lastIndexOf("/")
        return slash >= 0 ? p.substring(slash + 1) : p
      }
      readonly property string sourceLabel: {
        if (!record) return ""
        if (record.theme) return String(record.theme)
        if (record.group === "Theme") return strings.t("themes")
        if (record.group === "Extras") return strings.t("extras")
        if (record.group === "Pictures") return strings.t("pictures")
        return record.group ? String(record.group) : ""
      }
      readonly property bool isVideo: {
        if (record && (record.type === "video" || record.kind === "video")) return true
        var dot = path.lastIndexOf(".")
        if (dot < 0) return false
        var ext = path.substring(dot + 1).toLowerCase()
        return ext === "mp4" || ext === "webm" || ext === "mkv" || ext === "mov"
          || ext === "avi" || ext === "m4v" || ext === "ogv" || ext === "flv" || ext === "wmv"
      }
      readonly property string posterPath: {
        if (!root.library || !root.library.posters || !path) return ""
        var posters = root.library.posters
        var p = posters[path]
        return p ? String(p) : ""
      }
      readonly property bool isCurrent: {
        if (!record) return false
        var current = root.library && root.library.currentPath ? root.library.currentPath : ""
        return current === path || record.isCurrent === true
      }
      readonly property bool isFavorite: root.isFavoritePath(path)
      readonly property bool isSelected: tile.index === root.currentIndex

      objectName: "wallpaperTile"

      GridView.onPooled: tile.pooled = true
      GridView.onReused: tile.pooled = false

      // Main click surface sits beneath the card and its explicit controls.
      MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: function(mouse) {
          if (root.busy || !tile.path) return
          root.currentIndex = tile.index
          if (mouse.button === Qt.RightButton) root.previewRequested()
          else if (root.library && typeof root.library.apply === "function")
            root.library.apply(tile.path)
        }
      }

      Rectangle {
        id: card
        anchors.fill: parent
        anchors.margins: Style.space(3)
        radius: Style.space(6)
        color: Commons.Color.popups.background
        border.width: tile.isCurrent ? 2 : 1
        border.color: tile.isCurrent ? Commons.Color.accent : root.withAlpha(Commons.Color.popups.text, 0.18)

        Item {
          id: content
          anchors.fill: parent
          anchors.margins: Style.space(4)

          Rectangle {
            id: preview
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: Math.max(Style.space(36), parent.height - info.height - Style.space(3))
            radius: Style.space(3)
            color: root.withAlpha(Commons.Color.popups.text, 0.06)
            clip: true

            Image {
              id: previewImage
              anchors.fill: parent
              asynchronous: true
              cache: true
              sourceSize.width: 240
              sourceSize.height: 150
              fillMode: Image.PreserveAspectCrop
              visible: String(source) !== ""
              source: {
                if (tile.pooled || !tile.visible || !tile.path) return ""
                if (tile.isVideo) return tile.posterPath
                return root.library.thumbnails && root.library.thumbnails[tile.path] ? root.library.thumbnails[tile.path] : (tile.record && tile.record.url ? String(tile.record.url) : "")
              }
            }

            Text {
              anchors.centerIn: parent
              width: Math.max(1, parent.width - Style.space(8))
              visible: !tile.pooled && (String(previewImage.source) === "" || previewImage.status === Image.Error)
              text: tile.isVideo ? strings.t("noPoster") : strings.t("noPreview")
              color: root.withAlpha(Commons.Color.popups.text, 0.65)
              font.pixelSize: Style.font.caption
              textFormat: Text.PlainText
              elide: Text.ElideRight
              wrapMode: Text.NoWrap
              maximumLineCount: 1
              horizontalAlignment: Text.AlignHCenter
            }

            Rectangle {
              id: videoBadge
              visible: tile.isVideo
              anchors.left: parent.left
              anchors.bottom: parent.bottom
              anchors.margins: Style.space(4)
              height: Style.space(18)
              width: Math.min(preview.width - Style.space(8), badgeText.implicitWidth + Style.space(10))
              radius: Style.space(3)
              color: root.withAlpha(Commons.Color.popups.background, 0.82)

              Text {
                id: badgeText
                anchors.centerIn: parent
                width: Math.max(1, parent.width - Style.space(4))
                text: strings.t("videoLabel")
                color: Commons.Color.popups.text
                font.pixelSize: Style.font.caption
                textFormat: Text.PlainText
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                maximumLineCount: 1
                horizontalAlignment: Text.AlignHCenter
              }
            }

            Rectangle {
              id: previewButton
              visible: tile.isVideo
              anchors.right: parent.right
              anchors.bottom: parent.bottom
              anchors.margins: Style.space(4)
              height: Style.space(18)
              width: Math.max(Style.space(24), previewButtonText.implicitWidth + Style.space(12))
              radius: Style.space(3)
              color: root.withAlpha(Commons.Color.popups.background, 0.86)
              border.width: 1
              border.color: root.withAlpha(Commons.Color.accent, 0.75)
              opacity: root.busy ? 0.5 : 1

              Text {
                id: previewButtonText
                anchors.centerIn: parent
                width: Math.max(1, parent.width - Style.space(6))
                text: root.previewText
                color: Commons.Color.accent
                font.pixelSize: Style.font.caption
                textFormat: Text.PlainText
                elide: Text.ElideRight
                wrapMode: Text.NoWrap
                maximumLineCount: 1
                horizontalAlignment: Text.AlignHCenter
              }

              MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton
                onClicked: function(mouse) {
                  mouse.accepted = true
                  if (root.busy || !tile.path) return
                  if (root.library && typeof root.library.preview === "function")
                    root.library.preview(tile.path)
                }
              }
            }
          }

          Column {
            id: info
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: 0
            height: nameText.height + (sourceText.visible ? sourceText.height + spacing : 0)

            Text {
              id: nameText
              width: info.width
              height: implicitHeight
              text: tile.displayName
              color: Commons.Color.popups.text
              font.pixelSize: Style.font.caption
              font.bold: tile.isSelected || tile.isCurrent
              textFormat: Text.PlainText
              elide: Text.ElideRight
              wrapMode: Text.NoWrap
              maximumLineCount: 1
            }

            Text {
              id: sourceText
              width: info.width
              height: implicitHeight
              visible: text.length > 0
              text: tile.sourceLabel
              color: root.withAlpha(Commons.Color.popups.text, 0.62)
              font.pixelSize: Style.font.caption
              textFormat: Text.PlainText
              elide: Text.ElideRight
              wrapMode: Text.NoWrap
              maximumLineCount: 1
            }
          }
        }

        // Distinct keyboard cursor ring.
        Rectangle {
          anchors.fill: parent
          anchors.margins: Style.space(2)
          radius: Style.space(5)
          color: root.withAlpha(Commons.Color.popups.text, 0.06)
          border.width: 2
          border.color: Commons.Color.popups.text
          visible: tile.isSelected
        }

        // Applied marker strip (accent), separate from the cursor ring.
        Rectangle {
          anchors.top: parent.top
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.margins: Style.space(5)
          height: Style.space(2)
          radius: Style.space(1)
          color: Commons.Color.accent
          visible: tile.isCurrent
        }

        // Favorite star target.
        Rectangle {
          id: starButton
          anchors.top: parent.top
          anchors.right: parent.right
          anchors.margins: Style.space(4)
          width: Style.space(22)
          height: Style.space(22)
          radius: width / 2
          color: root.withAlpha(Commons.Color.popups.background, 0.82)
          border.width: 1
          border.color: tile.isFavorite ? Commons.Color.accent : root.withAlpha(Commons.Color.popups.text, 0.28)
          opacity: root.busy ? 0.5 : 1

          Text {
            anchors.centerIn: parent
            width: Math.max(1, parent.width - Style.space(4))
            text: tile.isFavorite ? "\u2605" : "\u2606"
            color: tile.isFavorite ? Commons.Color.accent : Commons.Color.popups.text
            font.pixelSize: Style.font.body
            textFormat: Text.PlainText
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            maximumLineCount: 1
            horizontalAlignment: Text.AlignHCenter
          }

          MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton
            onClicked: function(mouse) {
              mouse.accepted = true
              if (root.busy || !tile.path) return
              if (root.library && typeof root.library.toggleFavorite === "function")
                root.library.toggleFavorite(tile.path)
            }
          }
        }
      }
    }
  }
}
