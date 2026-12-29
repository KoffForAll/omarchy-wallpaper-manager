#!/usr/bin/env python3
"""Generate a bounded JPEG poster for an explicitly previewed local video."""

import hashlib
import json
import os
import re
import stat
import subprocess
import sys
import tempfile
from pathlib import Path

FFMPEG = "/usr/bin/ffmpeg"
TIMEOUT_SECONDS = 5
MAX_PATH_BYTES = 4096
MAX_IMAGE_BYTES = 256 * 1024
MAX_CACHE_IMAGES = 24
MAX_SCAN_ENTRIES = 512
VIDEO_EXTENSIONS = {".mp4", ".mkv", ".mov", ".webm", ".m4v", ".avi"}
HASH_NAME_RE = re.compile(r"^[0-9a-f]{64}\.jpg$")


def valid_text(value):
    if not isinstance(value, str) or "\x00" in value:
        return False
    try:
        value.encode("utf-8", "strict")
    except (UnicodeEncodeError, AttributeError):
        return False
    return True


def path_within_limit(value):
    try:
        return len(value.encode("utf-8", "strict")) <= MAX_PATH_BYTES
    except UnicodeEncodeError:
        return False


def emit(url):
    if url:
        payload = {"url": url}
    else:
        payload = {"url": "", "error": "unavailable"}
    sys.stdout.write(json.dumps(payload, separators=(",", ":"), ensure_ascii=True) + "\n")
    sys.stdout.flush()


def prepare_base_dir(base):
    if not os.path.isabs(base) or not valid_text(base) or not path_within_limit(base):
        return False
    try:
        st = os.lstat(base)
        if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode):
            return False
        return True
    except FileNotFoundError:
        pass
    except OSError:
        return False
    try:
        os.makedirs(base, mode=0o700, exist_ok=True)
        st = os.lstat(base)
    except OSError:
        return False
    return not stat.S_ISLNK(st.st_mode) and stat.S_ISDIR(st.st_mode)


def ensure_private_dir(path):
    try:
        st = os.lstat(path)
    except FileNotFoundError:
        try:
            os.mkdir(path, 0o700)
            st = os.lstat(path)
        except OSError:
            return False
    except OSError:
        return False
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISDIR(st.st_mode):
        return False
    try:
        if stat.S_IMODE(st.st_mode) & 0o077:
            os.chmod(path, 0o700)
            st = os.lstat(path)
    except OSError:
        return False
    return (
        not stat.S_ISLNK(st.st_mode)
        and stat.S_ISDIR(st.st_mode)
        and (stat.S_IMODE(st.st_mode) & 0o077) == 0
    )


def prepare_cache_dir(home):
    xdg = os.environ.get("XDG_CACHE_HOME")
    if (
        xdg
        and os.path.isabs(xdg)
        and valid_text(xdg)
        and path_within_limit(xdg)
    ):
        base = os.path.normpath(xdg)
    else:
        if not valid_text(home) or not path_within_limit(home):
            return None
        base = os.path.normpath(os.path.join(home, ".cache"))

    if not prepare_base_dir(base):
        return None
    dedicated = os.path.join(base, "omarchy-wallpaper-manager")
    posters = os.path.join(dedicated, "posters")
    if not path_within_limit(posters):
        return None
    if not ensure_private_dir(dedicated):
        return None
    if not ensure_private_dir(posters):
        return None
    return posters


def is_valid_jpeg(path):
    try:
        st = os.lstat(path)
    except OSError:
        return False
    if stat.S_ISLNK(st.st_mode) or not stat.S_ISREG(st.st_mode):
        return False
    if st.st_size <= 0 or st.st_size > MAX_IMAGE_BYTES:
        return False
    flags = os.O_RDONLY | getattr(os, "O_NOFOLLOW", 0) | getattr(os, "O_CLOEXEC", 0)
    try:
        fd = os.open(path, flags)
    except OSError:
        return False
    try:
        fst = os.fstat(fd)
        if not stat.S_ISREG(fst.st_mode):
            return False
        if fst.st_size <= 0 or fst.st_size > MAX_IMAGE_BYTES:
            return False
        head = os.read(fd, 2)
        tail = os.pread(fd, 2, fst.st_size - 2)
        return head == b"\xff\xd8" and tail == b"\xff\xd9"
    except OSError:
        return False
    finally:
        os.close(fd)


def prune_cache(cache_dir, keep_name):
    entries = []
    try:
        with os.scandir(cache_dir) as iterator:
            for index, entry in enumerate(iterator):
                if index >= MAX_SCAN_ENTRIES:
                    break
                name = entry.name
                if not HASH_NAME_RE.fullmatch(name):
                    continue
                try:
                    st = entry.stat(follow_symlinks=False)
                except OSError:
                    continue
                if not stat.S_ISREG(st.st_mode):
                    continue
                entries.append((st.st_mtime_ns, name))
    except OSError:
        return

    if len(entries) <= MAX_CACHE_IMAGES:
        return
    entries.sort(key=lambda item: (item[0], item[1]))
    while len(entries) > MAX_CACHE_IMAGES:
        victim = None
        for i, (_, name) in enumerate(entries):
            if name != keep_name:
                victim = i
                break
        if victim is None:
            break
        name = entries[victim][1]
        path = os.path.join(cache_dir, name)
        try:
            st = os.lstat(path)
            if (
                HASH_NAME_RE.fullmatch(name)
                and not stat.S_ISLNK(st.st_mode)
                and stat.S_ISREG(st.st_mode)
            ):
                os.unlink(path)
        except OSError:
            pass
        del entries[victim]


def ffmpeg_available():
    try:
        st = os.stat(FFMPEG)
    except OSError:
        return False
    return stat.S_ISREG(st.st_mode) and os.access(FFMPEG, os.X_OK)


def build_hash_name(canonical_path, st):
    digest = hashlib.sha256()
    digest.update(canonical_path.encode("utf-8", "strict"))
    digest.update(b"\x00")
    digest.update(str(st.st_mtime_ns).encode("ascii"))
    digest.update(b"\x00")
    digest.update(str(st.st_size).encode("ascii"))
    return digest.hexdigest() + ".jpg"


def generate_poster(canonical_path, temp_path):
    scale = "scale=w='min(iw,320)':h='min(ih,200)':force_original_aspect_ratio=decrease"
    cmd = [
        FFMPEG,
        "-nostdin",
        "-loglevel",
        "error",
        "-protocol_whitelist",
        "file,pipe",
        "-threads",
        "1",
        "-y",
        "-i",
        canonical_path,
        "-frames:v",
        "1",
        "-an",
        "-sn",
        "-vf",
        scale,
        "-c:v",
        "mjpeg",
        "-q:v",
        "5",
        "-f",
        "image2",
        "-update",
        "1",
        temp_path,
    ]
    try:
        result = subprocess.run(
            cmd,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            timeout=TIMEOUT_SECONDS,
            shell=False,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return False
    return result.returncode == 0 and is_valid_jpeg(temp_path)


def poster_for_video(home, video_path):
    if not valid_text(home) or not valid_text(video_path):
        return None
    if not os.path.isabs(home) or not os.path.isabs(video_path):
        return None
    if not path_within_limit(home) or not path_within_limit(video_path):
        return None
    if not os.path.isdir(home):
        return None
    if video_path.startswith("-"):
        return None
    ext = os.path.splitext(video_path)[1].casefold()
    if ext not in VIDEO_EXTENSIONS:
        return None

    try:
        canonical = os.path.realpath(video_path)
    except (OSError, ValueError):
        return None
    if not valid_text(canonical) or not path_within_limit(canonical):
        return None
    if not os.path.isabs(canonical):
        return None
    try:
        st = os.stat(canonical)
    except OSError:
        return None
    if not stat.S_ISREG(st.st_mode):
        return None

    cache_dir = prepare_cache_dir(home)
    if cache_dir is None:
        return None

    name = build_hash_name(canonical, st)
    target = os.path.join(cache_dir, name)
    if not path_within_limit(target):
        return None

    try:
        target_st = os.lstat(target)
    except FileNotFoundError:
        target_st = None
    except OSError:
        return None
    if target_st is not None:
        if stat.S_ISLNK(target_st.st_mode) or not stat.S_ISREG(target_st.st_mode):
            return None
        if is_valid_jpeg(target):
            try:
                os.utime(target, None, follow_symlinks=False)
            except (OSError, NotImplementedError):
                pass
            prune_cache(cache_dir, name)
            try:
                return Path(target).as_uri()
            except ValueError:
                return None

    if not ffmpeg_available():
        return None
    try:
        fd, temp_path = tempfile.mkstemp(
            prefix=".tmp-", suffix=".jpg", dir=cache_dir
        )
    except OSError:
        return None
    try:
        try:
            os.fchmod(fd, 0o600)
        except OSError:
            pass
        finally:
            os.close(fd)

        if not generate_poster(canonical, temp_path):
            return None
        if not is_valid_jpeg(temp_path):
            return None
        try:
            os.chmod(temp_path, 0o600)
        except OSError:
            return None
        try:
            current_target = os.lstat(target)
        except FileNotFoundError:
            current_target = None
        except OSError:
            return None
        if current_target is not None:
            if stat.S_ISLNK(current_target.st_mode) or not stat.S_ISREG(current_target.st_mode):
                return None
        try:
            os.replace(temp_path, target)
            temp_path = None
        except OSError:
            return None
        try:
            final_st = os.lstat(target)
        except OSError:
            return None
        if (
            stat.S_ISLNK(final_st.st_mode)
            or not stat.S_ISREG(final_st.st_mode)
            or final_st.st_size <= 0
            or final_st.st_size > MAX_IMAGE_BYTES
        ):
            return None
        prune_cache(cache_dir, name)
        try:
            return Path(target).as_uri()
        except ValueError:
            return None
    finally:
        if temp_path is not None:
            try:
                os.unlink(temp_path)
            except OSError:
                pass


def main():
    url = None
    try:
        if len(sys.argv) == 3:
            url = poster_for_video(sys.argv[1], sys.argv[2])
    except Exception:
        url = None
    emit(url)


if __name__ == "__main__":
    main()
