import os,sys,pathlib,tempfile,shutil,subprocess,threading,queue,json,time,signal
from PIL import Image,ImageDraw
work=pathlib.Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="ilta-wallpaper-test-") as tmp:
    base=pathlib.Path(tmp)
    shell=base/'shell';shell.mkdir()
    omarchy=pathlib.Path(os.environ.get('OMARCHY_PATH','/usr/share/omarchy'))/'shell'
    for entry in omarchy.iterdir():
        if entry.name!='shell.qml':(shell/entry.name).symlink_to(entry)
    fixture=base/'home';pictures=fixture/'Pictures';pictures.mkdir(parents=True)
    roots=[base/'system/themes/Frost/backgrounds',fixture/'.config/omarchy/themes/Gold/backgrounds',pictures]
    for root in roots:root.mkdir(parents=True,exist_ok=True)
    # Synthetic colorful tiny thumbnails; never open files in real Pictures.
    for i in range(600):
        r=roots[i%3]
        img=Image.new("RGB",(240,150),((i*41)%170+35,(i*17)%150+35,(i*73)%170+35))
        d=ImageDraw.Draw(img);d.rectangle((12,12,228,138),outline=(235,235,235),width=2);d.text((20,55),f"Wallpaper {i:03d}",fill="white")
        img.save(r/f"Wallpaper {i:03d}.png")
        os.utime(r/f"Wallpaper {i:03d}.png",(1000000000+i,1000000000+i))
    subprocess.run(["ffmpeg","-v","error","-f","lavfi","-i","color=c=blue:s=320x200:r=5","-t","2","-c:v","mpeg4","-y",str(pictures/'video clip.mp4')],check=True)
    (fixture/'.local/state/omarchy/current').mkdir(parents=True)
    (fixture/'.local/state/omarchy/current/background').symlink_to(roots[0]/"Wallpaper 000.png")
    # Staged test copy replaces only exact setter executable with a mock which
    # records the selected absolute path. Real theme / wallpaper never touched.
    staged=base/'plugin'
    shutil.copytree(work,staged,ignore=shutil.ignore_patterns(".git",".planning","tests","__pycache__"))
    fake=base/'mock-setter'
    fake.write_text("#!/bin/sh\nprintf '%s' \"$1\" > "+str(base/'applied')+"\n")
    fake.chmod(0o700)
    m=staged/'LibraryModel.qml'; t=m.read_text()
    assert '/usr/bin/omarchy-theme-bg-set' in t
    m.write_text(t.replace('/usr/bin/omarchy-theme-bg-set',str(fake)))
    qml='''import QtQuick
import Quickshell
import qs.Commons
ShellRoot {
  id: root
  property var lib
  property var grid
  property int phase: 0
  property int ticks: 0
  property int maxDelegates: 0
  property int elapsed: 0
  property string picked: ""
  FloatingWindow {
    id: win
    implicitWidth: 1120
    implicitHeight: 610
    color: Color.background
    Item { id: host; anchors.fill: parent }
  }
  function report(code, detail) { console.log("TEST_"+code+" "+detail) }
  function fail(detail) { report("FAIL",detail); Qt.quit(); }
  Timer {
    running: true
    repeat: true
    interval: 100
    onTriggered: {
      root.ticks++
      if(root.ticks>250){root.fail("timeout phase "+root.phase);return}
      if(root.phase===0){
        let c=Qt.createComponent("MODEL_URL")
        if(c.status!==Component.Ready){root.fail(c.errorString());return}
        root.lib=c.createObject(host,{homeDir:"FIXTURE",omarchyDir:"SYSTEM",pictureDir:"PICS",thumbActive:true})
        let g=Qt.createComponent("GRID_URL")
        if(g.status!==Component.Ready){root.fail(g.errorString());return}
        root.grid=g.createObject(host,{library:root.lib,width:host.width,height:host.height})
        if(!root.lib||!root.grid){root.fail("creation");return}
        root.lib.scan(true);root.phase=1;return
      }
      if(root.phase===1){
        if(root.lib.scanning)return
        if(root.lib.items.length<590){root.fail("scan items="+root.lib.items.length+" error="+root.lib.errorCode);return}
        if(root.grid.count!==root.lib.filtered.length){root.fail("grid count");return}
        root.grid.resetSelection()
        root.report("PASS","scan "+root.grid.count+" wallpapers")
        root.grid.contentY=root.grid.originY
        if(!root.grid.scrollWheel(0,-120) || Math.abs(root.grid.contentY-root.grid.originY-root.grid.cellHeight*4)>1){root.fail("wheel step");return}
        let before=root.grid.contentY
        if(!root.grid.scrollWheel(-50,0)||Math.abs(root.grid.contentY-before-100)>1){root.fail("pixel step");return}
        if(root.grid.scrollWheel(0,0)){root.fail("horizontal event consumed");return}
        root.grid.scrollWheel(0,120000)
        if(Math.abs(root.grid.contentY-root.grid.originY)>1){root.fail("wheel clamp");return}
        root.report("PASS","wheel four rows/notch, smooth pixels and clamp")
        root.phase=2;return
      }
      if(root.phase===2){
        let kids=root.grid.contentItem.children
        let live=0
        for(let child of kids) if(child.objectName==="wallpaperTile") live++
        root.maxDelegates=Math.max(root.maxDelegates,live)
        root.elapsed++
        if(root.elapsed===3) root.grid.grabToImage(function(r){r.saveToFile("PREVIEW")})
        let max=root.grid.originY+Math.max(0,root.grid.contentHeight-root.grid.height)
        if(max<=root.grid.originY+root.grid.height){root.fail("not scrollable");return}
        root.grid.contentY=root.grid.originY+(max-root.grid.originY)*((root.elapsed%20)/19)
        if(root.elapsed>=26){
          if(root.maxDelegates<10||root.maxDelegates>=100){root.fail("too many tile delegates "+root.maxDelegates);return}
          root.report("PASS","26 scroll steps, max visible/cached delegates "+root.maxDelegates)
          if(Object.keys(root.lib.thumbnails).length<12){root.fail("thumbnail cache not populated");return}
          root.report("PASS","background thumbnail cache "+Object.keys(root.lib.thumbnails).length+" images")
          root.lib.query="Wallpaper 099"
          root.phase=3
        }
        return
      }
      if(root.phase===3){
        if(root.lib.filtered.length!==1)return
        root.picked=root.lib.filtered[0].path
        root.lib.toggleFavorite(root.picked);root.phase=4;return
      }
      if(root.phase===4){
        if(root.lib.stateBusy)return
        if(root.lib.favorites.indexOf(root.picked)<0){root.fail("favorite not written "+root.lib.errorCode);return}
        root.lib.query="";root.lib.filter="favorites"
        root.report("PASS","search and persisted favorite")
        root.phase=5;return
      }
      if(root.phase===5){
        if(root.lib.filtered.length!==1)return
        root.lib.apply(root.picked);root.phase=6;return
      }
      if(root.phase===6){
        if(root.lib.applying||root.lib.stateBusy)return
        if(root.lib.currentPath!==root.picked||root.lib.recent.indexOf(root.picked)<0){root.fail("apply/recents "+root.lib.errorCode);return}
        root.lib.filter="video";root.lib.query=""
        root.phase=7;return
      }
      if(root.phase===7){
        if(root.lib.filtered.length!==1)return
        root.picked=root.lib.filtered[0].path
        root.lib.preview(root.picked);root.phase=8;return
      }
      if(root.phase===8){
        if(root.lib.previewing)return
        if(!root.lib.posters[root.picked]){root.fail("poster "+root.lib.errorCode);return}
        root.report("PASS","mock background-only apply and recent list, on-demand video poster")
        root.report("DONE","all native tests passed")
        Qt.quit()
      }
    }
  }
}
'''
    for key,value in {"MODEL_URL":(staged/'LibraryModel.qml').as_uri(),"GRID_URL":(staged/'WallpaperGrid.qml').as_uri(),"FIXTURE":str(fixture),"SYSTEM":str(base/'system'),"PICS":str(pictures),"PREVIEW":str(base/'grid-preview.png')}.items():
        qml=qml.replace(key,value)
    (shell/'shell.qml').write_text(qml)
    env=os.environ.copy()
    env.update(XDG_STATE_HOME=str(base/'state'),XDG_CACHE_HOME=str(base/'cache'),QT_QPA_PLATFORM='offscreen',QT_QUICK_BACKEND='software',QT_QPA_PLATFORMTHEME='')
    p=subprocess.Popen(['quickshell','-p',str(shell),'--no-color'],env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,start_new_session=True)
    try:out,_=p.communicate(timeout=32)
    except subprocess.TimeoutExpired:
        os.killpg(p.pid,signal.SIGTERM);out,_=p.communicate()
        print(out[-6000:]);raise SystemExit("Native harness timeout")
    print('\n'.join(x for x in out.splitlines() if 'TEST_' in x or 'error' in x.lower() or 'ReferenceError' in x or 'warning' in x.lower())[-9000:])
    if "TEST_DONE" not in out or "TEST_FAIL" in out or any("plugin/" in x and ("ReferenceError" in x or "TypeError" in x or "Binding loop" in x or "Cannot assign" in x) for x in out.splitlines()):sys.exit(1)
    assert (base/'applied').is_file(), "Mock setter not invoked"
    assert (fixture/'.local/state/omarchy/current/background').resolve()==roots[0]/"Wallpaper 000.png", "Real test background symlink changed"
