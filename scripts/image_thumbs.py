#!/usr/bin/env python3
"""Private, bounded on-disk still-image thumbnails. Pillow is optional."""
import hashlib
import json
import os
from pathlib import Path
import re
import resource
from safe_jpeg import valid_jpeg
import stat
import sys
import tempfile
import warnings

EXTENSIONS = {".png", ".jpeg", ".jpg", ".webp"}
MAX_SOURCE = 128 * 1024 * 1024
MAX_PIXELS = 40_000_000
MAX_SIDE = 16384
MEMORY_LIMIT = 512 * 1024 * 1024
PREVIEW_BYTES = 768 * 1024
MAX_THUMB = 128 * 1024
MAX_CACHE = 1200
MAX_BYTES = 64 * 1024 * 1024
MAX_BATCH = 12
OWN_NAME = re.compile(r"[0-9a-f]{64}\.jpg\Z")


def cache_dir(home, create=False, large=False):
    base = os.environ.get("XDG_CACHE_HOME") or os.path.join(home, ".cache")
    if not os.path.isabs(base):
        base = os.path.join(home, ".cache")
    folder = Path(base) / "omarchy-wallpaper-manager" / ("previews" if large else "images")
    try:
        # Never follow a symlink at the plugin's dedicated storage directories.
        for d in (folder.parent, folder):
            if d.is_symlink():
                return None
            if create:
                d.mkdir(mode=0o700, parents=True, exist_ok=True)
            if not d.is_dir():
                return None
        return folder
    except OSError:
        return None


def source_info(path, large=False):
    try:
        if not isinstance(path, str) or not path.startswith("/") or len(path.encode("utf-8")) > 4096:
            return None
        if Path(path).suffix.lower() not in EXTENSIONS:
            return None
        canonical = str(Path(path).resolve(strict=True))
        st = os.stat(canonical)
        if not stat.S_ISREG(st.st_mode) or st.st_size <= 0 or st.st_size > MAX_SOURCE:
            return None
        key = hashlib.sha256(f"{canonical}\0{st.st_mtime_ns}\0{st.st_size}\0v2-{'large' if large else 'small'}".encode("utf-8")).hexdigest()+".jpg"
        return canonical,st,key
    except (OSError,ValueError,UnicodeError):
        return None


def valid_thumb(p, large=False):
    return valid_jpeg(p, PREVIEW_BYTES if large else MAX_THUMB,
                      1280 if large else 320, 800 if large else 200)


def cached_url(home,path):
    folder=cache_dir(home)
    if folder is None:return ""
    info=source_info(path)
    if info is None:return ""
    target=folder/info[2]
    return target.as_uri() if valid_thumb(target) else ""


def pillow_available():
    try:
        import PIL.Image
        return True
    except ImportError:
        return False


def make_thumb(home,path,large=False):
    """Return file URI for a cache hit or safely create one small JPEG."""
    folder=cache_dir(home,True,large)
    info=source_info(path,large)
    if folder is None or info is None:return ""
    canonical,st,key=info
    target=folder/key
    if valid_thumb(target,large):
        try:os.utime(target,None,follow_symlinks=False)
        except OSError:pass
        return target.as_uri()
    if target.is_symlink():return ""
    temp=None
    try:
        from PIL import Image,ImageOps
        Image.MAX_IMAGE_PIXELS=MAX_PIXELS
        fd=os.open(canonical,os.O_RDONLY|os.O_NOFOLLOW|os.O_NONBLOCK)
        try:
            actual=os.fstat(fd)
            if not stat.S_ISREG(actual.st_mode) or actual.st_mtime_ns!=st.st_mtime_ns or actual.st_size!=st.st_size:
                return ""
            with os.fdopen(fd,"rb") as f:
                fd=-1
                with warnings.catch_warnings():
                    warnings.simplefilter("error",Image.DecompressionBombWarning)
                    with Image.open(f) as im:
                        if im.width*im.height>MAX_PIXELS or max(im.size)>MAX_SIDE:return ""
                        if im.format not in ("JPEG","PNG","WEBP"):return ""
                        size=(1280,800) if large else (320,200)
                        im.draft("RGB",(size[0]*2,size[1]*2))
                        im.thumbnail(size,Image.Resampling.BILINEAR)
                        im=ImageOps.exif_transpose(im)
                        im.thumbnail(size,Image.Resampling.BILINEAR)
                        if im.mode in ("RGBA","LA") or "transparency" in im.info:
                            rgba=im.convert("RGBA")
                            bg=Image.new("RGB",rgba.size,(18,18,18))
                            bg.paste(rgba,mask=rgba.getchannel("A"))
                            im=bg
                        else:im=im.convert("RGB")
                        with tempfile.NamedTemporaryFile(dir=folder,prefix=".thumb-",suffix=".jpg",delete=False) as out:
                            temp=Path(out.name)
                            im.save(out,format="JPEG",quality=82,optimize=False)
            if not valid_thumb(temp,large) or target.is_symlink():return ""
            os.replace(temp,target);temp=None
            return target.as_uri()
        finally:
            if fd>=0:os.close(fd)
    except (ImportError,OSError,ValueError,UnicodeError,Warning):
        return ""
    except Exception:
        # Decoding library errors are isolated to the selected local image.
        return ""
    finally:
        if temp is not None:
            try:temp.unlink()
            except OSError:pass


def prune(home,large=False):
    folder=cache_dir(home,large=large)
    if folder is None:return
    entries=[]
    try:
        with os.scandir(folder) as it:
            for i,e in enumerate(it):
                if i>=2400:break
                if not OWN_NAME.fullmatch(e.name):continue
                try:s=e.stat(follow_symlinks=False)
                except OSError:continue
                if stat.S_ISREG(s.st_mode):entries.append((s.st_mtime_ns,s.st_size,Path(e.path)))
    except OSError:return
    entries.sort()
    size=sum(x[1] for x in entries)
    while len(entries)>(24 if large else MAX_CACHE) or size>(24*PREVIEW_BYTES if large else MAX_BYTES):
        _,sz,p=entries.pop(0)
        try:
            if not p.is_symlink() and p.is_file():p.unlink()
        except OSError:pass
        size-=sz


def main():
    args=sys.argv[1:]
    # Limits apply to the dedicated helper, not the desktop shell.
    resource.setrlimit(resource.RLIMIT_AS,(MEMORY_LIMIT,MEMORY_LIMIT))
    if len(args)==3 and args[0]=="preview":
        url=make_thumb(args[1],args[2],large=True) if pillow_available() else ""
        prune(args[1],large=True)
        print(json.dumps({"url":url},separators=(",",":")))
        return 0
    if len(args)<2 or args[0]!="batch" or len(args)>2+MAX_BATCH:
        return 2
    home=args[1]
    if not pillow_available():
        print('{"available":false,"results":[]}')
        return 0
    results=[{"path":p,"url":make_thumb(home,p)} for p in args[2:]]
    prune(home)
    print(json.dumps({"available":True,"results":results},ensure_ascii=True,separators=(",",":")))
    return 0


if __name__=="__main__":
    sys.exit(main())
