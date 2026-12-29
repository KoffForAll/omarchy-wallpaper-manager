#!/usr/bin/env python3
"""Local wallpaper index and small private user state. No media decoding."""
import fcntl
import json
import os
from pathlib import Path
import stat
import sys
import tempfile

from image_thumbs import cached_url

IMAGES = {".jpg", ".jpeg", ".png", ".webp"}
VIDEOS = {".mp4", ".mkv", ".mov", ".webm", ".m4v", ".avi"}
MAX_SCAN, MAX_DIRS, MAX_ITEMS, MAX_PICTURES = 20000, 256, 1000, 200
MAX_JSON, MAX_STATE, MAX_PATH = 1024 * 1024, 64 * 1024, 4096


def encoded_valid(p):
    try:
        return isinstance(p, str) and p.startswith("/") and bool(p) and len(p.encode("utf-8")) <= MAX_PATH
    except UnicodeError:
        return False


def safe_label(s):
    return "".join(c if c.isprintable() else " " for c in s)[:512]


def bounded_paths(value, limit):
    result = []
    if not isinstance(value, list):
        return result
    for p in value[:limit * 2]:
        if encoded_valid(p) and p not in result:
            result.append(p)
            if len(result) >= limit:
                break
    return result


def state_path(home):
    base = os.environ.get("XDG_STATE_HOME") or os.path.join(home, ".local/state")
    if not os.path.isabs(base):
        base = os.path.join(home, ".local/state")
    return Path(base) / "omarchy-wallpaper-manager" / "library.json"


def read_state(home):
    data = {}
    try:
        path = state_path(home)
        if path.parent.is_symlink() or path.is_symlink() or not path.is_file():
            raise ValueError()
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        try:
            if not stat.S_ISREG(os.fstat(fd).st_mode):
                raise ValueError()
            with os.fdopen(fd, "rb") as f:
                fd = -1
                raw = f.read(MAX_STATE + 1)
        finally:
            if fd >= 0:
                os.close(fd)
        if len(raw) > MAX_STATE:
            raise ValueError()
        data = json.loads(raw)
        if not isinstance(data, dict):
            data = {}
    except (OSError, ValueError, UnicodeError):
        data = {}
    return {"favorites": bounded_paths(data.get("favorites"), 100),
            "recent": bounded_paths(data.get("recent"), 20)}


def safe_file(path):
    if not encoded_valid(path) or Path(path).suffix.lower() not in IMAGES | VIDEOS:
        return None
    try:
        canonical = os.path.realpath(path)
        if not encoded_valid(canonical) or not stat.S_ISREG(os.stat(canonical).st_mode):
            return None
        return canonical
    except OSError:
        return None


def update_state(home, action, path):
    canonical = safe_file(path)
    if canonical is None:
        raise ValueError("Invalid local wallpaper")
    pathfile = state_path(home)
    pathfile.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    if pathfile.parent.is_symlink() or pathfile.is_symlink():
        raise ValueError("Unsafe state path")
    lock_path = pathfile.parent / "library.lock"
    fd = os.open(lock_path, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    try:
        if not stat.S_ISREG(os.fstat(fd).st_mode):
            raise ValueError("Unsafe lock")
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        data = read_state(home)
        key = "favorites" if action == "toggle" else "recent"
        values = data[key]
        if action == "toggle":
            if canonical in values:
                values.remove(canonical)
            else:
                values.insert(0, canonical)
        else:
            values = [canonical] + [v for v in values if v != canonical]
        data[key] = values[:100 if key == "favorites" else 20]
        # Bound bytes as well as record count.
        raw = json.dumps(data, ensure_ascii=True,separators=(",",":")).encode()
        while len(raw) > MAX_STATE:
            if len(data["recent"]) > 1:
                data["recent"].pop()
            elif len(data["favorites"]) > 1:
                data["favorites"].pop()
            else:
                raise ValueError("State size")
            raw = json.dumps(data, ensure_ascii=True,separators=(",",":")).encode()
        tmp = None
        try:
            with tempfile.NamedTemporaryFile(dir=pathfile.parent, prefix=".library-", delete=False) as f:
                tmp = f.name
                f.write(raw)
            os.replace(tmp, pathfile)
        finally:
            if tmp and os.path.exists(tmp):
                os.unlink(tmp)
        return data
    finally:
        os.close(fd)


def scan(home, omarchy, pictures):
    rows = []
    seen = set()
    budget = MAX_SCAN
    directory_count = 0
    truncated = False

    def entries(directory):
        nonlocal budget, truncated
        try:
            with os.scandir(directory) as iterator:
                for entry in iterator:
                    if budget <= 0:
                        truncated = True
                        break
                    budget -= 1
                    yield entry
        except OSError:
            return

    def scan_dir(directory, group, theme):
        found = []
        for e in entries(directory):
            try:
                suffix = Path(e.name).suffix.lower()
                if suffix not in IMAGES | VIDEOS or not e.is_file():
                    continue
                canonical = safe_file(e.path)
                if canonical is None or canonical in seen:
                    continue
                if len(seen) >= MAX_SCAN:
                    break
                mtime = int(e.stat().st_mtime)
                seen.add(canonical)
                found.append({"path":canonical,"url":Path(canonical).as_uri(),
                              "name":safe_label(e.name),"group":group,
                              "theme":safe_label(theme),"kind":"video" if suffix in VIDEOS else "image",
                              "mtime":mtime,"thumb":cached_url(home,canonical) if suffix in IMAGES else ""})
            except (OSError, ValueError, UnicodeError):
                continue
        return found

    def iterate_themes(directory, group, suffix):
        nonlocal directory_count, truncated
        dirs = []
        for e in entries(directory):
            try:
                if not e.is_dir():
                    continue
                if directory_count >= MAX_DIRS:
                    truncated = True
                    break
                directory_count += 1
                dirs.append((e.name, e.path))
            except OSError:
                continue
        for name, path in sorted(dirs, key=lambda x:x[0].casefold()):
            rows.extend(scan_dir(os.path.join(path,suffix) if suffix else path, group,name))

    iterate_themes(os.path.join(omarchy,"themes"), "Theme","backgrounds")
    iterate_themes(os.path.join(home,".config/omarchy/themes"),"Theme","backgrounds")
    iterate_themes(os.path.join(home,".config/omarchy/backgrounds"),"Extras","")
    own = scan_dir(pictures,"Pictures","")
    own.sort(key=lambda r:(-r["mtime"],r["path"]))
    if len(own)>MAX_PICTURES:
        truncated=True
    rows.extend(own[:MAX_PICTURES])
    rows.sort(key=lambda r:(-r["mtime"],r["path"]))
    if len(rows)>MAX_ITEMS:
        truncated=True
    data = {"items":rows[:MAX_ITEMS],
            "current":safe_file(os.path.realpath(os.path.join(home,".local/state/omarchy/current/background"))) or "",
            **read_state(home),"truncated":truncated}
    # Avoid unbounded output and quadratic serialization over giant inputs.
    while True:
        raw = json.dumps(data,ensure_ascii=True,separators=(",",":"))
        if len(raw.encode())<=MAX_JSON:
            return raw
        if not data["items"]:
            raise ValueError("State too large")
        data["items"] = data["items"][:max(0,len(data["items"])*3//4)]
        data["truncated"]=True


def main():
    args=sys.argv[1:]
    try:
        if len(args)==4 and args[0]=="scan":
            print(scan(*args[1:]))
        elif len(args)==3 and args[0] in ("toggle","remember"):
            print(json.dumps(update_state(args[1],args[0],args[2]),ensure_ascii=True,separators=(",",":")))
        else:
            return 2
        return 0
    except (OSError,ValueError,UnicodeError):
        print('{"error":"unavailable"}')
        return 1


if __name__=="__main__":
    sys.exit(main())
