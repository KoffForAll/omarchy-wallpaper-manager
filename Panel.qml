import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Panel {
  id: root
  readonly property string languagePreference: String(setting("language", "auto"))
  objectName: "wallpaperPanel"
  moduleName: "antti.wallpaper-manager"
  manageIpc: false
  property var anchorItem: null
  property var hostWidget: null
  property string pictureDir: String(setting("pictureDir", "~/Pictures"))
  property var previewRecord: null
  readonly property bool previewOpen: previewRecord !== null
  readonly property color foreground: Commons.Color.popups.text
  readonly property color accent: Commons.Color.accent

  LanguageStrings { id: strings; preference: root.languagePreference; directory: Qt.resolvedUrl("i18n") }

  LibraryModel {
    id: library
    pictureDir: root.pictureDir
    thumbActive: root.opened
    onApplied: root.close()
  }

  function open() {
    controller.show()
    library.scan(false)
    Qt.callLater(function() { if (root.opened) keys.forceActiveFocus() })
  }

  function close() { closePreview(); controller.hide() }

  function switchPanel(direction) {
    if (bar && typeof bar.switchPanelFrom === "function") return bar.switchPanelFrom(hostWidget || root, direction)
    return false
  }

  function useSelection() {
    const w = previewRecord || grid.selectedRecord
    if (w) library.apply(w.path)
  }

  function favoriteSelection() {
    const w = previewRecord || grid.selectedRecord
    if (w) library.toggleFavorite(w.path)
  }

  function closePreview() { previewRecord=null; library.requestedLarge="" }
  function previewSelection() {
    if(previewOpen) { closePreview(); return }
    const w=grid.selectedRecord
    if(!w) return
    previewRecord=w
    if(w.kind==="video") library.preview(w.path)
    else library.requestLarge(w.path)
    keys.forceActiveFocus()
  }

  function groupOptions() {
    return [
      {value:"all",label:strings.t("all")},
      {value:"Theme",label:strings.t("themes")},
      {value:"Extras",label:strings.t("extras")},
      {value:"Pictures",label:strings.t("pictures")},
      {value:"favorites",label:strings.t("favorites")},
      {value:"recent",label:strings.t("recent")},
      {value:"video",label:strings.t("videos")}
    ]
  }

  function themeOptions() {
    let list = [{value:"",label:strings.t("allThemes")}]
    for (let t of library.themes) list.push({value:t,label:t})
    return list
  }

  function statusText() {
    if(library.scanning) return strings.t("scanning")
    if(library.applying) return strings.t("applying")
    if(library.previewing) return strings.t("previewing")
    if(library.errorCode) return strings.t("error." + library.errorCode)
    if(library.truncated) return strings.t("truncated")
    return strings.t("hint")
  }

  Connections {
    target: library
    function onFilteredChanged() { root.closePreview(); grid.resetSelection() }
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.hostWidget || root
    bar: root.bar
    open: root.opened
    focusTarget: keys
    contentWidth: panel.fittedContentWidth(Style.space(1140))
    contentHeight: panel.fittedContentHeight(Style.space(610))

    PanelKeyCatcher {
      id: keys
      anchors.fill: parent
      blocked: search.activeFocus || groupDropdown.popupOpen || themeDropdown.popupOpen || languageDropdown.popupOpen
      onCloseRequested: { if(root.previewOpen) root.closePreview(); else root.close() }
      onTabRequested: function(d) { root.switchPanel(d) }
      onMoveRequested: function(dx,dy) { if(!root.previewOpen) grid.move(dx,dy) }
      onActivateRequested: root.previewSelection()
      onReturnRequested: root.previewSelection()
      onTextKey: function(t,modifiers) {
        if(t==="f") root.favoriteSelection()
        else if(t==="v") root.previewSelection()
        else if(t==="r") library.scan(true)
        else if(t==="/") search.forceActiveFocus()
      }

      ColumnLayout {
        anchors.fill: parent
        anchors.margins: Style.space(10)
        spacing: Style.space(8)

        RowLayout {
          Layout.fillWidth: true
          Text {
            textFormat: Text.PlainText
            text: strings.t("title")
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.subtitle
            font.bold: true
            Layout.fillWidth: true
          }
          Text {
            textFormat: Text.PlainText
            text: strings.tn("count", library.filtered.length).arg(Commons.I18n.formatNumber(library.filtered.length))
            color: root.foreground
            opacity: 0.7
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
          Dropdown {
            id: languageDropdown
            objectName: "languageDropdown"
            showLabel: false
            options: [{value:"auto",label:strings.t("systemLanguage")},{value:"en",label:"English"},{value:"fi",label:"Suomi"},{value:"de",label:"Deutsch"}]
            value: root.languagePreference
            onChanged: function(value) {
              if (["auto","en","fi","de"].includes(value) && value !== root.languagePreference)
                Quickshell.execDetached(["omarchy","bar","set",root.moduleName,"language",value])
            }
          }
          Button {
            text: strings.t("refresh")
            enabled: !library.scanning
            onClicked: library.scan(true)
          }
        }

        TextField {
          id: search
          objectName: "wallpaperSearch"
          Layout.fillWidth: true
          placeholderText: strings.t("search")
          text: library.query
          onTextEdited: library.query = text
          onAccepted: keys.forceActiveFocus()
          Keys.onEscapePressed: root.close()
          Keys.onDownPressed: keys.forceActiveFocus()
        }

        RowLayout {
          Layout.fillWidth: true
          spacing: Style.space(8)
          Dropdown {
            id: groupDropdown
            objectName: "wallpaperGroup"
            Layout.fillWidth: true
            showLabel: false
            options: root.groupOptions()
            value: library.filter
            onChanged: function(value) { library.filter=value }
          }
          Dropdown {
            id: themeDropdown
            objectName: "wallpaperTheme"
            Layout.fillWidth: true
            showLabel: false
            options: root.themeOptions()
            value: library.themeFilter
            onChanged: function(value) { library.themeFilter=value }
          }
          Button {
            text: strings.t("reset")
            onClicked: {
              search.text=""
              library.query=""
              library.filter="all"
              library.themeFilter=""
              keys.forceActiveFocus()
            }
          }
        }

        Rectangle { Layout.fillWidth: true; height: 1; color: root.foreground; opacity: 0.2 }

        Item {
          Layout.fillWidth: true
          Layout.fillHeight: true
          clip: true
          WallpaperGrid {
            id: grid
            languagePreference: root.languagePreference
            anchors.fill: parent
            library: library
            onPreviewRequested: root.previewSelection()
          }
          Text {
            anchors.centerIn: parent
            width: parent.width - Style.space(24)
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
            text: library.scanning ? strings.t("scanning") : strings.t("empty")
            visible: library.filtered.length === 0 && !root.previewOpen
            color: root.foreground
            opacity: 0.7
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
          Rectangle {
            id: largePreview
            objectName: "largeWallpaperPreview"
            anchors.fill: parent
            visible: root.previewOpen
            z: 10
            color: Commons.Color.popups.background
            border.width: 1
            border.color: Commons.Color.popups.border
            clip: true
            MouseArea { anchors.fill: parent; acceptedButtons: Qt.LeftButton | Qt.RightButton; onClicked: function(mouse) { if(mouse.button===Qt.RightButton) root.closePreview() } }
            ColumnLayout {
              anchors.fill: parent
              anchors.margins: Style.space(10)
              spacing: Style.space(6)
              RowLayout {
                Layout.fillWidth: true
                Text {
                  Layout.fillWidth: true
                  textFormat: Text.PlainText
                  text: root.previewRecord ? root.previewRecord.name : ""
                  color: root.foreground
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                  elide: Text.ElideRight
                }
                Button { text: strings.t("closePreview"); onClicked: root.closePreview() }
              }
              Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Image {
                  id: smallPreview
                  anchors.fill: parent
                  source: root.previewOpen && root.previewRecord && root.previewRecord.kind==="image" ? (library.thumbnails[root.previewRecord.path] || "") : ""
                  fillMode: Image.PreserveAspectFit
                  asynchronous: true
                  visible: largeImage.status!==Image.Ready
                }
                Image {
                  id: largeImage
                  objectName: "largeWallpaperImage"
                  anchors.fill: parent
                  asynchronous: true
                  cache: false
                  sourceSize.width: 1280
                  sourceSize.height: 800
                  fillMode: Image.PreserveAspectFit
                  source: {
                    if(!root.previewOpen || !root.previewRecord) return ""
                    const r=root.previewRecord
                    return r.kind==="video" ? (library.posters[r.path] || "") : (library.largePreviews[r.path] || "")
                  }
                }
                Text {
                  anchors.centerIn: parent
                  visible: root.previewOpen && smallPreview.status!==Image.Ready && largeImage.status!==Image.Ready
                  text: largeImage.status===Image.Loading || library.previewing || library.loadingLarge ? strings.t("loadingPreview") : strings.t("noPreview")
                  textFormat: Text.PlainText
                  color: root.foreground
                  font.family: Style.font.family
                  font.pixelSize: Style.font.body
                }
              }
              Text {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: root.previewRecord && root.previewRecord.kind==="video" ? strings.t("videoFrame") : strings.t("previewHint")
                color: root.foreground
                opacity: 0.7
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }
          }
        }

        RowLayout {
          Layout.fillWidth: true
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: grid.selectedRecord ? grid.selectedRecord.name : strings.t("noneSelected")
            elide: Text.ElideRight
            color: root.foreground
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
          Button {
            text: grid.selectedRecord && library.favorites.indexOf(grid.selectedRecord.path)>=0 ? strings.t("unfavorite") : strings.t("favorite")
            enabled: !!grid.selectedRecord && !library.stateBusy && !library.applying
            onClicked: root.favoriteSelection()
          }
          Button {
            text: root.previewOpen ? strings.t("closePreview") : strings.t("preview")
            enabled: !!grid.selectedRecord && !library.applying
            onClicked: root.previewSelection()
          }
          Button {
            text: strings.t("apply")
            selected: true
            enabled: !!grid.selectedRecord && !library.applying && !library.stateBusy
            onClicked: root.useSelection()
          }
        }

        Text {
          Layout.fillWidth: true
          textFormat: Text.PlainText
          text: root.statusText()
          color: library.errorCode ? root.accent : root.foreground
          opacity: 0.78
          elide: Text.ElideRight
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
