import QtQuick
import Quickshell
import Quickshell.Io

Item {
  id: root
  objectName: "wallpaperLibrary"
  visible: false
  property string homeDir: Quickshell.env("HOME")
  property string omarchyDir: Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy"
  property string pictureDir: "~/Pictures"
  property var items: []
  property var filtered: []
  property var favorites: []
  property var recent: []
  property var themes: []
  property var posters: ({})
  property var posterOrder: []
  property string currentPath: ""
  property bool truncated: false
  property string errorCode: ""
  property string filter: "all"
  property string themeFilter: ""
  property string query: ""
  property double lastAccepted: 0
  property string pendingApply: ""
  property string pendingPoster: ""
  readonly property bool scanning: scanner.running
  readonly property bool applying: setter.running
  readonly property bool stateBusy: stateWriter.running
  readonly property bool previewing: posterWriter.running
  signal applied()

  function helper(name) {
    const uri = String(Qt.resolvedUrl("scripts/" + name))
    if (!uri.startsWith("file:///")) return ""
    try { return decodeURIComponent(uri.substring(7)) } catch (_) { return "" }
  }
  function picturePath() {
    if (pictureDir.startsWith("~/")) return homeDir + pictureDir.substring(1)
    return pictureDir.startsWith("/") && pictureDir.length <= 4096 ? pictureDir : homeDir + "/Pictures"
  }
  function validPath(p) { return typeof p === "string" && p.startsWith("/") && p.length <= 4096 && p.indexOf("\u0000") < 0 }
  function validUrl(u) { return typeof u === "string" && u.startsWith("file:///") && u.length <= 12288 && u.indexOf("\u0000") < 0 }
  function validLabel(s) { return typeof s === "string" && s.length <= 512 }
  function pathList(value, cap) {
    if (!Array.isArray(value) || value.length > cap) return []
    let result=[]
    for (let p of value) if (validPath(p) && result.indexOf(p)<0) result.push(p)
    return result
  }
  function record(path) {
    for(let item of items) if(item.path===path) return item
    return null
  }
  function acceptScan(raw) {
    if (typeof raw !== "string" || raw.length > 1048576) return false
    let doc
    try { doc=JSON.parse(raw) } catch (_) { return false }
    if (!doc || !Array.isArray(doc.items) || doc.items.length>1000 || typeof doc.truncated !== "boolean") return false
    let list=[], seen=new Set(), names=new Set()
    for (let row of doc.items) {
      if (!row || !validPath(row.path) || !validUrl(row.url) || !validLabel(row.name) || !validLabel(row.theme)
          || !["Theme","Extras","Pictures"].includes(row.group) || !["image","video"].includes(row.kind)
          || typeof row.mtime !== "number" || !Number.isFinite(row.mtime) || seen.has(row.path)) continue
      seen.add(row.path)
      if(row.theme) names.add(row.theme)
      list.push({path:row.path,url:row.url,name:row.name,group:row.group,theme:row.theme,kind:row.kind,mtime:row.mtime})
    }
    items=list; themes=Array.from(names).sort()
    currentPath=validPath(doc.current)?doc.current:""
    favorites=pathList(doc.favorites,100)
    recent=pathList(doc.recent,20)
    truncated=doc.truncated
    lastAccepted=Date.now()
    rebuildFiltered()
    return true
  }
  function rebuildFiltered() {
    const search=query.trim().toLowerCase()
    const favoriteSet=new Set(favorites), recentSet=new Set(recent)
    let result=items.filter(row=>{
      if(filter==="favorites" && !favoriteSet.has(row.path)) return false
      if(filter==="recent" && !recentSet.has(row.path)) return false
      if(filter==="video" && row.kind!=="video") return false
      if(["Theme","Extras","Pictures"].includes(filter) && row.group!==filter) return false
      if(themeFilter!=="" && row.theme!==themeFilter) return false
      return !search || (row.name+" "+row.theme+" "+row.group).toLowerCase().includes(search)
    })
    if(filter==="recent") result.sort((a,b)=>recent.indexOf(a.path)-recent.indexOf(b.path))
    filtered=result
  }
  onFilterChanged: rebuildFiltered()
  onThemeFilterChanged: rebuildFiltered()
  onQueryChanged: searchDelay.restart()
  Timer { id: searchDelay; interval:120; onTriggered: root.rebuildFiltered() }

  function scan(force) {
    if (scanning) return
    if (!force && lastAccepted>0 && Date.now()-lastAccepted<30000) return
    errorCode=""
    scanner.command=["/usr/bin/timeout","8s","/usr/bin/python3",helper("library.py"),"scan",homeDir,omarchyDir,picturePath()]
    scanner.running=true
  }
  Process {
    id: scanner
    stdout: StdioCollector { id: scanOut }
    onExited: function(code,status) {
      if(code!==0 || !root.acceptScan(scanOut.text)) root.errorCode="scan"
      else root.errorCode=""
    }
  }

  function writeState(action,path) {
    if(stateBusy || !record(path)) return
    stateWriter.command=["/usr/bin/timeout","5s","/usr/bin/python3",helper("library.py"),action,homeDir,path]
    stateWriter.running=true
  }
  function toggleFavorite(path) {
    if(applying || stateBusy || !record(path)) return
    errorCode=""
    writeState("toggle",path)
  }
  Process {
    id: stateWriter
    stdout: StdioCollector { id: stateOut }
    onExited: function(code,status) {
      if(code!==0 || stateOut.text.length>65536) { root.errorCode="state"; return }
      try {
        const d=JSON.parse(stateOut.text)
        if(!d || !Array.isArray(d.favorites) || !Array.isArray(d.recent)) throw Error("invalid")
        root.favorites=root.pathList(d.favorites,100)
        root.recent=root.pathList(d.recent,20)
        if (root.filter==="favorites" || root.filter==="recent") root.rebuildFiltered()
      } catch(_) { root.errorCode="state" }
    }
  }

  function apply(path) {
    if(applying || stateBusy || !record(path)) return
    errorCode=""; pendingApply=path
    setter.command=["/usr/bin/timeout","12s","/usr/bin/omarchy-theme-bg-set",path]
    setter.running=true
  }
  Process {
    id: setter
    onExited: function(code,status) {
      const p=root.pendingApply
      root.pendingApply=""
      if(code!==0) { root.errorCode="apply"; return }
      root.currentPath=p
      root.writeState("remember",p)
      root.applied()
    }
  }
  function preview(path) {
    const item=record(path)
    if(!item || item.kind!=="video" || previewing) return
    if(posters[path]) return
    errorCode=""; pendingPoster=path
    posterWriter.command=["/usr/bin/timeout","8s","/usr/bin/python3",helper("video-poster.py"),homeDir,path]
    posterWriter.running=true
  }
  Process {
    id: posterWriter
    stdout: StdioCollector { id: posterOut }
    onExited: function(code,status) {
      const path=root.pendingPoster
      root.pendingPoster=""
      if(code!==0 || posterOut.text.length>16384) { root.errorCode="preview"; return }
      try {
        const d=JSON.parse(posterOut.text)
        if(!d || !root.validUrl(d.url)) throw Error("invalid")
        const next={}, order=[path].concat(root.posterOrder.filter(p=>p!==path)).slice(0,24)
        for(let p of order) next[p]=(p===path?d.url:root.posters[p])
        root.posterOrder=order; root.posters=next
      } catch(_) { root.errorCode="preview" }
    }
  }
}
