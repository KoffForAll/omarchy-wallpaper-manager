"""Regression cases for Marketplace #20097. No large allocations required."""
import json, os, struct, subprocess, sys, tempfile, unittest, zlib
from pathlib import Path
from urllib.parse import unquote,urlsplit
try:
    from PIL import Image
except ImportError:
    Image=None
ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"scripts"))
from safe_jpeg import valid_jpeg

class MediaSafety(unittest.TestCase):
    def setUp(self):
        self.tmp=tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root=Path(self.tmp.name)
        self.env=dict(os.environ,XDG_CACHE_HOME=str(self.root/"cache"))
    def call(self,script,*args):
        return json.loads(subprocess.check_output([sys.executable,str(ROOT/"scripts"/script),*map(str,args)],env=self.env,timeout=10))
    def path(self,u):return Path(unquote(urlsplit(u).path))
    @unittest.skipIf(Image is None,"Pillow required")
    def test_large_still_preview_and_rejection(self):
        p=self.root/"normal.png"
        Image.new("RGB",(2000,1100),"navy").save(p)
        d=self.call("image_thumbs.py","preview",self.root,p)
        self.assertTrue(valid_jpeg(self.path(d["url"]),768*1024,1280,800))
        with Image.open(self.path(d["url"])) as im:self.assertGreater(im.width,320)
        def chunk(name,data):return struct.pack(">I",len(data))+name+data+struct.pack(">I",zlib.crc32(name+data))
        huge=self.root/"huge.png"
        huge.write_bytes(b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR",struct.pack(">IIBBBBB",100000,100000,8,2,0,0,0))+chunk(b"IDAT",zlib.compress(b"\x00"))+chunk(b"IEND",b""))
        self.assertEqual(self.call("image_thumbs.py","preview",self.root,huge)["url"],"")
        self.assertEqual(self.call("image_thumbs.py","batch",self.root,huge)["results"][0]["url"],"")
    @unittest.skipIf(Image is None,"Pillow required")
    def test_cache_header_dimensions(self):
        p=self.root/"normal.jpg"
        Image.new("RGB",(640,360),"red").save(p)
        u=self.call("image_thumbs.py","batch",self.root,p)["results"][0]["url"]
        cache=self.path(u)
        b=bytearray(cache.read_bytes());i=b.index(b"\xff\xc0")
        # Header-only oversized dimensions: no large image is allocated.
        b[i+5:i+9]=struct.pack(">HH",60000,60000)
        cache.write_bytes(b)
        self.assertFalse(valid_jpeg(cache,128*1024,320,200))
        self.assertEqual(self.call("image_thumbs.py","batch",self.root,p)["results"][0]["url"],u)
        self.assertTrue(valid_jpeg(cache,128*1024,320,200))
    def test_oversized_video_header_rejected(self):
        if not Path("/usr/bin/ffmpeg").exists():self.skipTest("ffmpeg required")
        p=self.root/"oversized.avi"
        subprocess.run(["ffmpeg","-v","error","-f","lavfi","-i","color=c=blue:s=64x64:r=1","-t","1","-pix_fmt","bgr24","-threads","1","-c:v","rawvideo","-y",str(p)],check=True,timeout=10)
        b=bytearray(p.read_bytes())
        struct.pack_into("<II",b,b.index(b"avih")+40,10000,10000)
        struct.pack_into("<II",b,b.index(b"strf")+12,10000,10000)
        p.write_bytes(b)
        self.assertEqual(self.call("video-poster.py",self.root,p)["url"],"")
    def test_qml_sources_no_original(self):
        grid=(ROOT/"WallpaperGrid.qml").read_text()
        panel=(ROOT/"Panel.qml").read_text()
        self.assertNotIn("tile.record.url",grid)
        self.assertNotIn("r.url",panel)
        self.assertIn("library.largePreviews",panel)
        self.assertIn("library.thumbnails",grid)

if __name__=="__main__":unittest.main()
