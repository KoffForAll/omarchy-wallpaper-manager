"""Portable synthetic tests; never read the real wallpaper collection."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from urllib.parse import unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts" / "library.py"
POSTER = ROOT / "scripts" / "video-poster.py"


class LibraryTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.base = Path(self.temp.name)
        self.home = self.base / "home"
        self.system = self.base / "omarchy"
        self.pictures = self.home / "Pictures"
        self.pictures.mkdir(parents=True)
        self.env = dict(os.environ, HOME=str(self.home),
                        XDG_STATE_HOME=str(self.base / "state"),
                        XDG_CACHE_HOME=str(self.base / "cache"))
        self.state = self.base / "state" / "omarchy-wallpaper-manager" / "library.json"

    def tearDown(self):
        self.temp.cleanup()

    def file(self, root, filename, stamp=1000000000):
        root.mkdir(parents=True, exist_ok=True)
        p = root / filename
        p.write_bytes(b"fixture")
        os.utime(p, (stamp, stamp))
        return p

    def command(self, *args, script=SCRIPT):
        p = subprocess.run([sys.executable, str(script), *map(str, args)],
                           env=self.env, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           timeout=12, check=True)
        self.assertLessEqual(len(p.stdout), 1024 * 1024)
        return json.loads(p.stdout)

    def scan(self):
        return self.command("scan", self.home, self.system, self.pictures)

    def test_scans_and_preserves_exact_paths(self):
        sys_bg = self.system / "themes" / "Frost" / "backgrounds"
        user_bg = self.home / ".config/omarchy/themes/Gold/backgrounds"
        extra_bg = self.home / ".config/omarchy/backgrounds/Night"
        first = self.file(sys_bg, "UPPER.JPG")
        second = self.file(user_bg, "space # % & ü.webp")
        extra = self.file(extra_bg, "two\nlines.png")
        third = self.file(self.pictures, "moving.MP4")
        self.file(self.pictures, "ignore.txt")
        self.file(self.pictures / "nested", "not-included.png")
        (self.pictures / "duplicate.jpg").symlink_to(first)
        link = self.home / ".local/state/omarchy/current/background"
        link.parent.mkdir(parents=True)
        link.symlink_to(second)
        r = self.scan()
        by_path = {x["path"]: x for x in r["items"]}
        self.assertEqual(set(by_path), set(map(str, (first, second, extra, third))))
        self.assertEqual(r["current"], str(second))
        for path, group, theme in [(first,"Theme","Frost"),(second,"Theme","Gold"),(extra,"Extras","Night"),(third,"Pictures","")]:
            row = by_path[str(path)]
            self.assertEqual(row["group"],group)
            self.assertEqual(row["theme"],theme)
            self.assertEqual(unquote(urlsplit(row["url"]).path),str(path))
            self.assertNotIn("\n",row["name"])
        self.assertEqual(by_path[str(third)]["kind"],"video")

    def test_pictures_are_most_recent_and_bounded(self):
        for i in range(215):
            self.file(self.pictures, f"{i:04d}.PNG", 1000000000+i)
        r = self.scan()
        pictures = [x for x in r["items"] if x["group"]=="Pictures"]
        self.assertEqual(len(pictures),200)
        self.assertEqual(pictures[0]["name"],"0214.PNG")
        self.assertEqual(pictures[-1]["name"],"0015.PNG")
        self.assertTrue(r["truncated"])

    def test_theme_count_bound(self):
        bg = self.system / "themes" / "Many" / "backgrounds"
        for i in range(1100):
            self.file(bg, f"{i:04d}.jpg",1000000000+i)
        r=self.scan()
        self.assertLessEqual(len(r["items"]),1000)
        self.assertTrue(r["truncated"])

    def test_favorites_recent_persist(self):
        a=self.file(self.pictures,"one.png")
        b=self.file(self.pictures,"other.webp")
        self.assertIn(str(a),self.command("toggle",self.home,a)["favorites"])
        self.assertNotIn(str(a),self.command("toggle",self.home,a)["favorites"])
        self.command("toggle",self.home,b)
        self.command("remember",self.home,a)
        self.command("remember",self.home,b)
        self.command("remember",self.home,a)
        r=self.scan()
        self.assertEqual(r["favorites"],[str(b)])
        self.assertEqual(r["recent"],[str(a),str(b)])
        self.assertEqual(self.state.stat().st_mode & 0o777,0o600)

    def test_bad_state_and_missing_dirs(self):
        self.state.parent.mkdir(parents=True)
        self.state.write_text('{"favorites":"not-an-array","recent":[12,null,"relative","/tmp/x"]}')
        r=self.scan()
        self.assertEqual(r["favorites"],[])
        self.assertNotIn("relative",r["recent"])
        self.state.write_bytes(b" " * (64 * 1024 + 1))
        r=self.scan()
        self.assertEqual(r["favorites"],[])
        self.assertEqual(r["recent"],[])
        self.assertEqual(r["items"],[])

    def test_state_symlink_and_fifo_never_read(self):
        self.state.parent.mkdir(parents=True)
        other = self.base / "other.json"
        other.write_text('{"favorites":["/tmp/not-ours.png"]}')
        self.state.symlink_to(other)
        self.assertEqual(self.scan()["favorites"], [])
        self.state.unlink()
        os.mkfifo(self.state)
        self.assertEqual(self.scan()["favorites"], [])

    def test_thumbnail_cache_hit_and_invalidation(self):
        try:
            from PIL import Image
        except ImportError:
            self.skipTest("Pillow not installed")
        p = self.pictures / "sample # image.png"
        Image.new("RGB",(1500,1000),(20,50,100)).save(p)
        script=ROOT/"scripts/image_thumbs.py"
        self.assertEqual(self.scan()["items"][0]["thumb"], "")
        first=self.command("batch",self.home,p,script=script)
        self.assertTrue(first["available"])
        u=first["results"][0]["url"]
        cache=Path(unquote(urlsplit(u).path))
        self.assertTrue(cache.is_file())
        self.assertEqual(cache.stat().st_mode & 0o777,0o600)
        self.assertLessEqual(cache.stat().st_size,128*1024)
        with Image.open(cache) as thumb:
            self.assertLessEqual(thumb.width,320)
            self.assertLessEqual(thumb.height,200)
        self.assertEqual(self.scan()["items"][0]["thumb"],u)
        self.assertEqual(self.command("batch",self.home,p,script=script)["results"][0]["url"],u)
        os.utime(p, (1000000000,1000000000))
        self.assertEqual(self.scan()["items"][0]["thumb"],"")
        self.assertNotEqual(self.command("batch",self.home,p,script=script)["results"][0]["url"],u)

    def test_invalid_images_do_not_generate_thumbnails(self):
        p=self.file(self.pictures,"fake.jpg")
        r=self.command("batch",self.home,p,script=ROOT/"scripts/image_thumbs.py")
        if r["available"]:
            self.assertEqual(r["results"][0]["url"],"")

    def test_video_poster_opt_in(self):
        if not Path("/usr/bin/ffmpeg").exists():
            self.skipTest("ffmpeg not installed")
        p=self.pictures / "clip #1.mp4"
        subprocess.run(["/usr/bin/ffmpeg","-v","error","-f","lavfi","-i",
                        "color=c=blue:s=640x360:r=10","-t","2","-c:v","mpeg4","-y",str(p)],
                       timeout=10,check=True)
        r=self.command(self.home,p,script=POSTER)
        url=r["url"]
        self.assertTrue(url.startswith("file:///"),r)
        image=Path(unquote(urlsplit(url).path))
        self.assertTrue(image.is_file())
        self.assertLessEqual(image.stat().st_size,262144)
        self.assertEqual(url,self.command(self.home,p,script=POSTER)["url"])


if __name__ == "__main__":
    unittest.main()
