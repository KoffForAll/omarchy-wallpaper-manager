"""Small bounded header check for private helper-generated baseline JPEG files."""
import os
import stat

def valid_jpeg(path, max_bytes, width, height):
    try:
        fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK)
        with os.fdopen(fd, "rb") as f:
            s = os.fstat(f.fileno())
            if not stat.S_ISREG(s.st_mode) or not 4 <= s.st_size <= max_bytes:
                return False
            # Read at most the allowed output size; no image decoder runs here.
            b = f.read(max_bytes + 1)
        if not b.startswith(b"\xff\xd8") or not b.endswith(b"\xff\xd9") or len(b) > max_bytes:
            return False
        i = 2
        seen = False
        while i < len(b)-2:
            if b[i] != 255:
                return False
            while i < len(b) and b[i] == 255:
                i += 1
            if i + 2 >= len(b):
                return False
            marker = b[i]; i += 1
            n = int.from_bytes(b[i:i+2], "big")
            if n < 2 or i+n > len(b):
                return False
            if marker == 0xC0:  # output is baseline JPEG, 8 bit RGB or YCbCr
                if seen or n < 8 or b[i+2] != 8:
                    return False
                h = int.from_bytes(b[i+3:i+5], "big")
                w = int.from_bytes(b[i+5:i+7], "big")
                c = b[i+7]
                if not (0 < w <= width and 0 < h <= height and c in (1,3) and n == 8+3*c):
                    return False
                seen = True
            elif marker == 0xDA:
                return seen
            elif marker not in (0xC4,0xDB,0xDD,0xFE) and not 0xE0 <= marker <= 0xEF:
                return False
            i += n
    except (OSError, ValueError):
        return False
    return False
