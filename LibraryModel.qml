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
  property var largePreviews: ({})
  property var largeOrder: []
  property string pendingLarge: ""
  property string requestedLarge: ""
  readonly property bool loadingLarge: largeWorker.running
  function requestLarge(path) {
    requestedLarge=path
    if(largeWorker.running || !record(path) || largePreviews[path]) return
    pendingLarge=path
    largeWorker.command=["/usr/bin/timeout","8s","/usr/bin/nice","-n","10","/usr/bin/python3",helper("image_thumbs.py"),"preview",homeDir,path]
    largeWorker.running=true
  }
  Process {
    id: largeWorker
    stdout: StdioCollector { id: largeOutput }
    onExited: function(code,status) {
      const path=root.pendingLarge
      root.pendingLarge=""
      if(code===0 && largeOutput.text.length<=16384) {
        try {
          const d=JSON.parse(largeOutput.text)
          if(d && root.record(path) && root.validUrl(d.url)) {
            const next={}, order=[path].concat(root.largeOrder.filter(p=>p!==path)).slice(0,24)
            for(let p of order) next[p]=(p===path?d.url:root.largePreviews[p])
            root.largeOrder=order;root.largePreviews=next
          }
        } catch(_) {}
      }
      if(root.requestedLarge!==path && root.requestedLarge) Qt.callLater(()=>root.requestLarge(root.requestedLarge))
    }
  }
  readonly property bool scanning: scanner.running
  readonly property bool applying: setter.running
  readonly property bool stateBusy: stateWriter.running
  readonly property bool previewing: posterWriter.running
  signal applied()

  // Decode original stills once, off the UI thread, in small bounded batches.
  property bool thumbActive: false
  property bool thumbEnabled: true
  property var thumbnails: ({})
  property var thumbAttempted: ({})
  property var pendingThumbs: []
  property int thumbFirst: 0
  property int thumbLast: 40
  onThumbActiveChanged: if (thumbActive) Qt.callLater(startThumbBatch)

  function prioritizeThumbs(first,last) {
    thumbFirst=Math.max(0,Math.floor(first))
    thumbLast=Math.max(thumbFirst,Math.floor(last))
    Qt.callLater(startThumbBatch)
  }
  function refreshThumbnailIndex(rows) {
    const next={}
    for(let r of rows) if(validUrl(r.thumb)) next[r.path]=r.thumb
    thumbnails=next
    thumbAttempted=({})
    Qt.callLater(startThumbBatch)
  }
  function startThumbBatch() {
    if(!thumbActive || !thumbEnabled || scanning || thumbWorker.running) return
    const order=filtered.slice(thumbFirst,thumbLast+1).concat(items)
    let batch=[], attempted=Object.assign({},thumbAttempted)
    for(let item of order) {
      if(item.kind!=="image" || thumbnails[item.path] || attempted[item.path]) continue
      attempted[item.path]=true
      batch.push(item.path)
      if(batch.length>=12) break
    }
    if(!batch.length)return
    thumbAttempted=attempted;pendingThumbs=batch
    thumbWorker.command=["/usr/bin/timeout","18s","/usr/bin/nice","-n","10","/usr/bin/python3",helper("image_thumbs.py"),"batch",homeDir].concat(batch)
    thumbWorker.running=true
  }
  Process {
    id: thumbWorker
    stdout: StdioCollector { id: thumbOutput }
    onExited: function(code,status) {
      const expected=root.pendingThumbs;root.pendingThumbs=[]
      if(code===0 && thumbOutput.text.length<=200000){
        try {
          const d=JSON.parse(thumbOutput.text)
          if(d && d.available===false){root.thumbEnabled=false;return}
          if(d && Array.isArray(d.results) && d.results.length<=12){
            const next=Object.assign({},root.thumbnails)
            for(let r of d.results){
              if(r && expected.indexOf(r.path)>=0 && root.record(r.path) && root.validUrl(r.url)) next[r.path]=r.url
            }
            root.thumbnails=next
          }
        } catch(_) {}
      }
      Qt.callLater(root.startThumbBatch)
    }
  }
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
      list.push({path:row.path,url:row.url,name:row.name,group:row.group,theme:row.theme,kind:row.kind,mtime:row.mtime,thumb:validUrl(row.thumb)?row.thumb:""})
    }
    largePreviews=({});largeOrder=[]
    items=list; themes=Array.from(names).sort()
    currentPath=validPath(doc.current)?doc.current:""
    favorites=pathList(doc.favorites,100)
    recent=pathList(doc.recent,20)
    truncated=doc.truncated
    lastAccepted=Date.now()
    rebuildFiltered()
    refreshThumbnailIndex(list)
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
      Qt.callLater(root.startThumbBatch)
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
