"""python3 -m unittest discover tool/photo_check (needs ExifTool and ffmpeg)"""

import os
import subprocess
import sys
import tempfile
import unittest
from datetime import datetime
from pathlib import Path

import photo_check as check

SCRIPT = Path(check.__file__)


class Names(unittest.TestCase):
    def test_dates(self):
        moment = datetime(2025, 11, 29, 19, 5, 19)
        for name, date, has_time in [
            ("IMG_20251129_190519.jpg", moment, True),
            ("IMG_20251129_190519123.jpg", moment, True),
            ("PXL_20251129_190519123.jpg", moment, False),
            ("Screenshot_20251129-190519.png", moment, True),
            ("Screenshot_2025-11-29-19-05-19-12_ab.png", moment, True),
            ("WhatsApp Image 2025-11-29 at 19.05.19.jpeg", moment, True),
            ("signal-2025-11-29-19-05-19-123.jpg", moment, True),
            ("IMG-20251129-WA0001.jpg", datetime(2025, 11, 29), False),
            ("20251129.jpg", datetime(2025, 11, 29), False),
            ("IMG_20259929_190519.jpg", None, False),
            ("DSC_0123.jpg", None, False),
            ("IMG_12345678901234567.jpg", None, False),
        ]:
            with self.subTest(name):
                self.assertEqual(check.date_in_name(name), (date, has_time))


class Archive(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home = Path(temp.name)
        self.folder = self.home / "archive ä"
        self.folder.mkdir()

    def photo(self, name, *tags, color="red"):
        path = self.folder / name
        path.parent.mkdir(parents=True, exist_ok=True)
        size = "64x64"
        subprocess.run(
            ["ffmpeg", "-v", "error", "-f", "lavfi", "-i", f"color={color}:s={size}:d=1"]
            + (["-frames:v", "1", "-update", "1"] if path.suffix != ".mp4" else [])
            + ["-f", "mp4" if path.suffix == ".mp4" else "image2", "-y", str(path)],
            check=True,
        )
        if tags:
            subprocess.run(["exiftool", "-q", "-overwrite_original", *tags, str(path)], check=True)
        return path

    def run_check(self, *arguments, code=0):
        result = subprocess.run(
            [sys.executable, str(SCRIPT), str(self.folder), *arguments],
            cwd=self.home, capture_output=True, text=True,
            env={**os.environ, "TZ": "Europe/Berlin"},
        )  # fmt: skip
        self.assertEqual(result.returncode, code, result.stderr)
        rows = (e.strip().split("  ", 1) for e in result.stdout.splitlines())
        return {e[1]: int(e[0]) for e in rows if len(e) == 2 and e[0].isdigit()}, result

    def snapshot(self):
        return {
            e: (e.stat().st_mtime_ns, e.read_bytes() if e.is_file() else None)
            for e in self.folder.rglob("*")
        }

    def test_everything(self):
        def at(time):
            return f"-DateTimeOriginal=2025:11:29 {time}"

        potsdam = ["-GPSLatitude=52.4", "-GPSLatitudeRef=N", "-GPSLongitude=13.06", "-GPSLongitudeRef=E"]
        lima = ["-GPSLatitude=12.05", "-GPSLatitudeRef=S", "-GPSLongitude=77.04", "-GPSLongitudeRef=W"]
        self.photo("tagged.jpg", at("12:00:00"), *potsdam)
        self.photo("south.jpg", "-DateTimeOriginal=2020:01:01 10:00:00", *lima, color="blue")
        self.photo("near_south.jpg", "-DateTimeOriginal=2020:01:01 10:03:00", color="cyan")
        self.photo("close.jpg", at("12:10:00"), color="green")
        self.photo("closer <b>.jpg", at("12:05:00"), color="lime")
        self.photo("far.jpg", at("18:00:00"), color="white")
        # Videos have UTC inside, an hour behind in Berlin.
        self.photo("clip.mp4", "-api", "QuickTimeUTC=0", "-QuickTime:CreateDate=2025:11:29 11:20:00")
        self.photo("IMG_20251129_121500.jpg", color="pink")
        self.photo("IMG-20251129-WA0001.jpg", color="gold")
        self.photo("Screenshots/Screenshot_20251129-120000.png")
        self.photo("mystery.jpg", color="navy")
        self.photo("IMG_20151129_190519.jpg", at("12:20:00"), *potsdam, color="gray")
        self.photo("sub/copy.jpg", at("20:00:00"), color="teal")
        (self.folder / "copy2.jpg").write_bytes((self.folder / "sub/copy.jpg").read_bytes())
        (self.folder / "IMG_20251129_190519.jpg").touch()
        (self.folder / "junk.jpg").write_text("not a photo")
        (self.folder / "notes.txt").write_text("hi")
        (self.folder / ".trashed-1-x.jpg").touch()
        before = self.snapshot()

        counts, _ = self.run_check()
        self.assertEqual(self.snapshot(), before)
        self.assertEqual(
            counts,
            {
                "photos and videos": 16,
                "empty files": 1,
                "damaged files": 1,
                "duplicates": 1,
                "without a date": 4,
                "... with a date in the name": 3,
                "with a strange date": 1,
                "with GPS": 3,
                "without GPS": 10,
                "... with a place suggested": 5,
            },
        )
        page = (self.home / "photo-check.html").read_text("utf-8")
        self.assertIn("2025-11-29: Potsdam? <span class=\"dim\">(4)", page)
        self.assertIn("10:03, near Breña? GPS from 3 min away<", page)
        self.assertNotIn("00:00<", page)
        self.assertIn("closer &lt;b&gt;.jpg", page)
        self.assertNotIn("closer <b>", page)
        self.assertNotIn("trashed", page)
        # Its own report can be replaced.
        self.run_check()

    def test_never_writes_in_the_wrong_place(self):
        self.photo("a.jpg")
        self.run_check("--report", str(self.folder / "x.html"), code=1)
        self.assertFalse((self.folder / "x.html").exists())
        other = self.home / "photo-check.html"
        other.write_text("mine")
        self.run_check(code=1)
        self.assertEqual(other.read_text(), "mine")

    def test_missing_exiftool(self):
        self.photo("a.jpg")
        _, result = self.run_check("--exiftool", "nope", code=1)
        self.assertIn("ExifTool is missing", result.stderr)


if __name__ == "__main__":
    unittest.main()
