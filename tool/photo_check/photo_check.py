#!/usr/bin/env python3
"""Checks a photo archive for missing or strange tags, and can fill them in.

    python photo_check.py FOLDER          changes nothing
    python photo_check.py FOLDER --fix    asks what to write into the photos

Lists empty and damaged files, duplicates, and photos without a date or GPS,
and suggests what could be filled in. It only reads the photos, and writes one
page to look at: photo-check.html in the current folder. Works offline.

With --fix, the same page opens in the browser, served from this computer
only. Accepted suggestions are written into the photos. This only ever adds a
date or position where there is none, and lists each in photo-check-changes.csv.

Needs Python 3.9+ and ExifTool (https://exiftool.org). Names places if
towns.gz is next to it, or in assets/places of the Ruko repository.
"""

import argparse
import bisect
import collections
import csv
import gzip
import hashlib
import html
import json
import math
import mimetypes
import os
import re
import secrets
import shutil
import subprocess
import sys
import threading
import webbrowser
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Optional

PHOTOS = set("jpg jpeg png heic heif webp gif avif tif tiff bmp dng cr2 cr3 nef arw orf rw2 raf".split())
VIDEOS = set("mp4 mov m4v 3gp avi mkv webm mts".split())
# What browsers can show.
SHOWN = {"jpg", "jpeg", "png", "webp", "gif", "avif", "bmp"}
SAME_TYPE = [{"jpg", "jpeg"}, {"tif", "tiff"}, {"heic", "heif"}, {"mp4", "m4v", "mov", "3gp"}]
# What is safe to write into. Camera originals (RAW) stay as they are.
WRITABLE = set("jpg jpeg png heic heif webp tif tiff mp4 mov m4v 3gp".split())
# Marks positions that are only a guess, so that no other guess builds on them.
ESTIMATED = "ESTIMATED"
TEMPORARY = ".photo-check-tmp-"
BATCH = 300
TAGS = [
    "-FileType", "-FileTypeExtension", "-Error",
    "-DateTimeOriginal", "-EXIF:CreateDate", "-Keys:CreationDate",
    "-QuickTime:CreateDate", "-GPSLatitude", "-GPSLongitude",
    "-GPSProcessingMethod",
]  # fmt: skip


@dataclass
class Media:
    path: Path
    size: int
    error: Optional[str] = None
    real_type: str = ""
    # From the tags of the file, in local time.
    taken: Optional[datetime] = None
    # From the name of the file. Some only have the day.
    named: Optional[datetime] = None
    named_has_time: bool = False
    gps: Optional[tuple] = None
    gps_is_guess: bool = False
    modified: int = 0

    @property
    def extension(self):
        return self.path.suffix[1:].lower()

    @property
    def is_video(self):
        return self.extension in VIDEOS

    @property
    def from_whatsapp(self):
        """The name says when it was received, not when or where it was taken."""
        return bool(re.search(r"-WA\d{4}|^WhatsApp ", self.path.name))

    @property
    def is_screenshot(self):
        return "screenshot" in str(self.path.name + self.path.parent.name).lower()

    @property
    def date(self):
        return self.taken or self.named

    @property
    def moment(self):
        """The date, if it's exact enough to compare."""
        # Midnight sharp stands for a day without a time.
        if self.taken:
            return self.taken if self.taken.time() != datetime.min.time() else None
        return self.named if self.named_has_time else None

    @property
    def is_writable(self):
        return self.extension in WRITABLE and not self.error

    @property
    def date_to_add(self):
        """The date from the name, for files without one."""
        if self.taken or not self.named:
            return None
        if not self.named_has_time:
            # Messengers save it the moment it arrives, and copies often keep that.
            changed = datetime.fromtimestamp(self.modified // 10**9)
            if changed.date() == self.named.date():
                return changed
        return self.named


# --- Reading ---------------------------------------------------------------


def find(folder):
    media, others = [], collections.Counter()
    for root, folders, names in os.walk(folder):
        # Hidden folders, and those of NAS and Windows for previews and trash.
        folders[:] = sorted(f for f in folders if f[0] not in ".@$#")
        for name in sorted(names):
            path = Path(root, name)
            extension = path.suffix[1:].lower()
            if name.startswith(".") or path.is_symlink():
                continue
            if extension in PHOTOS | VIDEOS:
                try:
                    stat = path.stat()
                    media.append(Media(path, stat.st_size, modified=stat.st_mtime_ns))
                except OSError as error:
                    media.append(Media(path, -1, error=error.strerror or str(error)))
            else:
                others[extension or "no ending"] += 1
    return media, others


def parse_date(text):
    match = re.match(r"(\d{4}):(\d\d):(\d\d)[ T](\d\d):(\d\d)(?::(\d\d))?", str(text or ""))
    try:
        return datetime(*(int(e or 0) for e in match.groups())) if match else None
    except ValueError:
        return None


def date_in_name(name):
    """Returns the date and whether it includes the time."""
    # Pixel phones use UTC in the name.
    utc = name.startswith("PXL_")
    for match in re.finditer(
        r"(?<!\d)((?:19|20)\d\d)[-_.]?(\d\d)[-_.]?(\d\d)"
        r"(?:(?:[-_ T.]| at )*(\d\d)[-_.:h]?(\d\d)[-_.:m]?(\d\d)(?!\d{4}))?",
        name,
    ):
        parts = [int(e) for e in match.groups() if e]
        try:
            date, has_time = datetime(*parts), len(parts) > 3
            if utc and has_time:
                date = date.replace(tzinfo=timezone.utc).astimezone().replace(tzinfo=None)
            return date, has_time
        except ValueError:
            try:
                return datetime(*parts[:3]), False
            except ValueError:
                continue
    # Milliseconds since 1970, as some messengers name them.
    match = re.search(r"(?<!\d)(1\d{12})(?!\d)", name)
    if match:
        return datetime.fromtimestamp(int(match[1]) / 1000).replace(microsecond=0), True
    return None, False


def read_tags(exiftool, batch):
    result = subprocess.run(
        # An empty config, so that nobody's own settings get in the way.
        [exiftool, "-config", "", "-@", "-"],
        input=b"\n".join(
            [
                *(e.encode() for e in ["-json", "-n", "-G0", "-charset", "filename=utf8"]),
                *(e.encode() for e in ["-api", "QuickTimeUTC=1", *TAGS]),
                *(os.fsencode(e.path) for e in batch),
            ]
        ),
        capture_output=True,
    )
    text = result.stdout.decode("utf-8", "replace").strip()
    if not text:
        raise SystemExit("ExifTool failed: " + result.stderr.decode("utf-8", "replace")[:500])
    found = {os.path.normcase(os.path.normpath(e["SourceFile"])): e for e in json.loads(text)}
    for item in batch:
        name = os.fsencode(item.path).decode("utf-8", "replace")
        apply_tags(item, found.get(os.path.normcase(os.path.normpath(name))))


def apply_tags(item, tags):
    if tags is None:
        item.error = "could not be read"
        return
    item.error = tags.get("ExifTool:Error")
    item.real_type = str(tags.get("File:FileTypeExtension", "")).lower()
    if not item.error and item.real_type not in PHOTOS | VIDEOS | {"qt"}:
        item.error = "not a photo or video inside"

    def first(name, groups=None):
        for key, value in tags.items():
            group, _, tag = key.partition(":")
            if tag == name and (groups is None or group in groups) and parse_date(value):
                return parse_date(value)

    taken = first("DateTimeOriginal") or first("CreationDate")
    taken = taken or first("CreateDate", {"EXIF"} if not item.is_video else None)
    # Cameras without a date write 1904, 1970 or 1980.
    item.taken = taken if taken and taken.year > 1980 else None

    # Composite has the sign for west and south.
    position = [
        next((tags[f"{g}:{t}"] for g in ("Composite", "QuickTime", "XMP", "EXIF") if f"{g}:{t}" in tags), None)
        for t in ("GPSLatitude", "GPSLongitude")
    ]
    if all(isinstance(e, (int, float)) for e in position) and any(position):
        item.gps = tuple(position)
    methods = [str(v) for k, v in tags.items() if k.endswith(":GPSProcessingMethod")]
    item.gps_is_guess = any(ESTIMATED in e for e in methods)


def find_duplicates(media):
    def digest(item, limit=None):
        sha = hashlib.sha256()
        with open(item.path, "rb") as file:
            if limit:
                sha.update(file.read(limit))
            else:
                while block := file.read(1 << 20):
                    sha.update(block)
        return sha.digest()

    def split(groups, key):
        for group in groups:
            parts = collections.defaultdict(list)
            for item in group:
                try:
                    parts[key(item)].append(item)
                except OSError as error:
                    item.error = item.error or error.strerror
            yield from (e for e in parts.values() if len(e) > 1)

    groups = split([[e for e in media if e.size > 0]], lambda e: e.size)
    groups = split(groups, lambda e: digest(e, 1 << 16))
    return list(split(groups, digest))


# --- Places ----------------------------------------------------------------


def distance_km(a, b):
    lat1, lng1, lat2, lng2 = map(math.radians, (*a, *b))
    h = (
        math.sin((lat2 - lat1) / 2) ** 2
        + math.cos(lat1) * math.cos(lat2) * math.sin((lng2 - lng1) / 2) ** 2
    )
    return 12742 * math.asin(min(1, math.sqrt(h)))


class Towns:
    def __init__(self):
        here = Path(__file__).resolve().parent
        files = [here / "towns.gz", here.parent.parent / "assets/places/towns.gz"]
        self.towns = []
        for file in files:
            if file.exists():
                lines = gzip.decompress(file.read_bytes()).decode().split("\n")[1:]
                rows = (e.split("\t") for e in lines if e)
                self.towns = [(float(lat), float(lng), name) for name, _, lat, lng in rows]
                break
        self.latitudes = [e[0] for e in self.towns]
        self.known = {}

    def name(self, gps):
        key = (round(gps[0], 3), round(gps[1], 3))
        if key not in self.known:
            self.known[key] = self._nearest(gps)
        return self.known[key]

    def _nearest(self, gps):
        best, name = 30.0, f"{gps[0]:.3f}, {gps[1]:.3f}"
        # 111 km per degree.
        low = bisect.bisect(self.latitudes, gps[0] - best / 111)
        high = bisect.bisect(self.latitudes, gps[0] + best / 111)
        for lat, lng, town in self.towns[low:high]:
            km = distance_km(gps, (lat, lng))
            if km < best:
                best, name = km, town
        return name


@dataclass
class PlaceGuess:
    item: Media
    gps: tuple
    place: str
    minutes: int
    unsure: bool


def guess_places(media, towns, minutes):
    """Where photos were taken, going by others from around the same time."""
    limit = timedelta(minutes=minutes)
    located = sorted((e for e in media if e.gps and e.moment and not e.gps_is_guess), key=lambda e: e.moment)
    moments = [e.moment for e in located]
    guesses, unknown = [], []
    missing = [e for e in media if needs_gps(e)]
    for item in sorted(missing, key=lambda e: (e.moment or datetime.max, e.path)):
        near = []
        if item.moment and not item.from_whatsapp:
            i = bisect.bisect(moments, item.moment)
            near = [e for e in located[max(0, i - 1) : i + 1] if abs(e.moment - item.moment) <= limit]
        if not near:
            unknown.append(item)
            continue
        closest = min(near, key=lambda e: abs(e.moment - item.moment))
        place = towns.name(closest.gps)
        away = math.ceil(abs(closest.moment - item.moment).total_seconds() / 60)
        # On the move, so it can be anywhere in between.
        unsure = len(near) == 2 and distance_km(near[0].gps, near[1].gps) > 2
        guesses.append(PlaceGuess(item, closest.gps, place, away, unsure))
    return guesses, unknown


def needs_gps(item):
    return not item.gps and not item.error and not item.is_screenshot


# --- Writing ---------------------------------------------------------------


def date_tags(item, date):
    text = f"{date:%Y:%m:%d %H:%M:%S}"
    if item.is_video:
        zone = f"{date.astimezone():%z}"
        return [
            *(f"-QuickTime:{e}={text}" for e in ("CreateDate", "TrackCreateDate", "MediaCreateDate")),
            f"-Keys:CreationDate={text}{zone[:3]}:{zone[3:]}",
        ]
    tags = [f"-EXIF:DateTimeOriginal={text}", f"-EXIF:CreateDate={text}"]
    if item.extension in ("png", "webp"):
        # Many apps don't look for EXIF in these.
        tags.append(f"-XMP-exif:DateTimeOriginal={text}")
    return tags


def gps_tags(item, gps):
    lat, lng = gps
    if item.is_video:
        return [
            f"-Keys:GPSCoordinates={lat}, {lng}",
            f"-UserData:GPSCoordinates={lat}, {lng}",
            f"-XMP-exif:GPSProcessingMethod={ESTIMATED}",
        ]
    return [
        f"-EXIF:GPSLatitude={abs(lat)}",
        f"-EXIF:GPSLatitudeRef={'S' if lat < 0 else 'N'}",
        f"-EXIF:GPSLongitude={abs(lng)}",
        f"-EXIF:GPSLongitudeRef={'W' if lng < 0 else 'E'}",
        f"-EXIF:GPSProcessingMethod={ESTIMATED}",
    ]


class Writer:
    """Adds tags to photos. The original stays until the new file was checked."""

    def __init__(self, exiftool, log):
        self.exiftool = exiftool
        self.log = log

    def write(self, changes):
        """Takes (item, date, gps) and returns what went wrong, by index."""
        problems, waiting = {}, []
        for index, (item, date, gps) in enumerate(changes):
            stat = item.path.stat() if item.path.exists() else None
            if (date and item.taken) or (gps and item.gps):
                problems[index] = "already has one"
            elif not item.is_writable:
                problems[index] = f"can't write into {item.extension} files"
            elif not stat or (stat.st_size, stat.st_mtime_ns) != (item.size, item.modified):
                problems[index] = "changed since the check, start it again"
            else:
                copy = item.path.with_name(TEMPORARY + secrets.token_hex(4) + item.path.suffix)
                waiting.append((index, item, date, gps, copy))
        try:
            errors = self._make_copies(waiting)
            facts = self._read([e for _, item, _, _, copy in waiting for e in (item.path, copy) if copy.exists()])
            for index, item, date, gps, copy in waiting:
                problem = self._check(item, date, gps, copy, facts)
                if problem:
                    problems[index] = errors.get(index) or problem
                    continue
                try:
                    shutil.copystat(item.path, copy)
                    stat = copy.stat()
                    # Logged first, so that nothing is ever changed without it.
                    self._log(item, date, gps)
                    os.replace(copy, item.path)
                except OSError as error:
                    problems[index] = error.strerror or str(error)
                    continue
                item.size, item.modified = stat.st_size, stat.st_mtime_ns
                item.taken = date or item.taken
                if gps:
                    item.gps, item.gps_is_guess = gps, True
        finally:
            for *_, copy in waiting:
                copy.unlink(missing_ok=True)
        return problems

    def _run(self, lines, *common):
        return subprocess.run(
            [self.exiftool, "-config", "", "-@", "-", "-common_args"]
            + ["-charset", "filename=utf8", "-api", "QuickTimeUTC=1", *common],
            input=b"\n".join(e if isinstance(e, bytes) else e.encode() for e in lines),
            capture_output=True,
        )

    def _make_copies(self, waiting):
        lines = []
        for _, item, date, gps, copy in waiting:
            lines += date_tags(item, date) if date else []
            lines += gps_tags(item, gps) if gps else []
            lines += ["-o", os.fsencode(copy), os.fsencode(item.path), "-execute"]
        if not lines:
            return {}
        errors = self._run(lines, "-q").stderr.decode("utf-8", "replace").splitlines()
        found = {}
        for index, item, *_ in waiting:
            for line in errors:
                if line.startswith("Error") and show(item.path.name) in line:
                    found[index] = line.split(" - ")[0]
        return found

    def _read(self, paths):
        if not paths:
            return {}
        tags = ["-ImageDataHash", "-ImageSize", "-Error", "-DateTimeOriginal", "-QuickTime:CreateDate", "-GPSLatitude", "-GPSLongitude"]
        result = self._run([*tags, *(os.fsencode(e) for e in paths)], "-json", "-n")
        rows = json.loads(result.stdout.decode("utf-8", "replace") or "[]")
        return {os.path.normcase(os.path.normpath(e["SourceFile"])): e for e in rows}

    def _check(self, item, date, gps, copy, facts):
        def of(path):
            name = os.fsencode(path).decode("utf-8", "replace")
            return facts.get(os.path.normcase(os.path.normpath(name)))

        old, new = of(item.path), of(copy)
        if not old or not new or new.get("Error"):
            return "could not be written"
        for tag in ("ImageDataHash", "ImageSize"):
            if old.get(tag) != new.get(tag):
                return "the picture would have changed, so it was left alone"
        if date and date.replace(microsecond=0) not in (
            parse_date(new.get("DateTimeOriginal")),
            parse_date(new.get("CreateDate")),
        ):
            return "the date could not be written"
        if gps and not (
            abs(new.get("GPSLatitude", 999) - gps[0]) < 0.001
            and abs(new.get("GPSLongitude", 999) - gps[1]) < 0.001
        ):
            return "the position could not be written"

    def _log(self, item, date, gps):
        is_new = not self.log.exists()
        with open(self.log, "a", encoding="utf-8", newline="") as file:
            rows = csv.writer(file)
            if is_new:
                rows.writerow(["changed", "file", "added", "value"])
            now = f"{datetime.now():%Y-%m-%d %H:%M:%S}"
            if date:
                rows.writerow([now, show(item.path), "date", f"{date:%Y-%m-%d %H:%M:%S}"])
            if gps:
                rows.writerow([now, show(item.path), "gps", f"{gps[0]}, {gps[1]}"])


class Page:
    """Shows the report in the browser, and writes what gets accepted."""

    def __init__(self, media, guesses, writer):
        self.media = media
        self.dates = {i: e.date_to_add for i, e in enumerate(media) if e.date_to_add}
        index = {id(e): i for i, e in enumerate(media)}
        self.places = {index[id(e.item)]: e.gps for e in guesses}
        self.writer = writer
        self.lock = threading.Lock()
        self.html = b""
        # Other sites and users of this computer can't guess the address.
        self.token = secrets.token_urlsafe(16)

    def apply(self, kind, ids):
        values = {"date": self.dates, "gps": self.places}[kind]
        ids = [i for i in dict.fromkeys(ids) if i in values]
        with self.lock:
            changes = [
                (self.media[i], *((values[i], None) if kind == "date" else (None, values[i])))
                for i in ids
            ]
            problems = self.writer.write(changes)
        return {i: problems.get(n, "") for n, i in enumerate(ids)}

    def serve(self):
        page = self

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *_):
                pass

            def _send(self, code, kind="text/plain", body=b""):
                self.send_response(code)
                self.send_header("Content-Type", kind)
                self.send_header("Content-Length", str(len(body)))
                self.send_header("Referrer-Policy", "no-referrer")
                self.send_header("X-Content-Type-Options", "nosniff")
                self.end_headers()
                self.wfile.write(body)

            def _parts(self):
                parts = self.path.split("/")[1:]
                return parts[1:] if secrets.compare_digest(parts[0].encode(), page.token.encode()) else None

            def do_GET(self):
                parts = self._parts()
                if parts == [""]:
                    return self._send(200, "text/html; charset=utf-8", page.html)
                if parts and parts[0] == "file" and parts[-1].isdigit() and int(parts[-1]) < len(page.media):
                    return self._send_file(page.media[int(parts[-1])])
                self._send(404)

            def _send_file(self, item):
                kind = mimetypes.guess_type(item.path.name)[0] or "application/octet-stream"
                try:
                    with open(item.path, "rb") as file:
                        self.send_response(200)
                        self.send_header("Content-Type", kind)
                        self.send_header("Content-Length", str(os.fstat(file.fileno()).st_size))
                        self.end_headers()
                        shutil.copyfileobj(file, self.wfile)
                except (BrokenPipeError, ConnectionResetError):
                    pass
                except OSError:
                    self._send(404)

            def do_POST(self):
                if self._parts() != ["apply"]:
                    return self._send(404)
                try:
                    body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                    result = page.apply(body["kind"], body["ids"])
                except (KeyError, TypeError, ValueError):
                    return self._send(400)
                self._send(200, "application/json", json.dumps(result).encode())

        return ThreadingHTTPServer(("127.0.0.1", 0), Handler)


# --- Report ----------------------------------------------------------------

STYLE = """
body { background: #000; color: #fff; font: 15px/1.5 system-ui, sans-serif; max-width: 1000px; margin: 40px auto; padding: 0 16px }
h1, h2 { font-family: ui-monospace, monospace } h2 { margin-top: 48px }
p, .dim { color: #bbb } a { color: #fff } td { padding: 2px 16px 2px 0; text-align: right }
details { border: 2px solid #fff; margin: 12px 0; padding: 8px 12px } summary { cursor: pointer }
.grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 10px; margin-top: 12px }
.grid div { font-size: 12px; overflow-wrap: anywhere }
img { width: 100%; height: 150px; object-fit: cover; background: #222; display: block }
label { cursor: pointer } label:has(input:not(:checked)) img { opacity: .3 }
button { background: #fff; color: #000; border: 0; padding: 10px 16px; margin-top: 12px; font: inherit; cursor: pointer }
button:disabled { opacity: .5; cursor: default } .bad { color: #ff8a80 }
"""
SCRIPT = """
for (const form of document.querySelectorAll('form')) {
  const button = form.querySelector('button'), all = form.querySelector('.all');
  const open = () => [...form.querySelectorAll('input[name]')];
  const update = () => {
    const count = open().filter(e => e.checked).length;
    button.textContent = count ? `write ${form.dataset.name} into ${count} files` : 'nothing chosen';
    button.disabled = !count;
  };
  form.addEventListener('change', event => {
    if (event.target === all) open().forEach(e => e.checked = all.checked);
    update();
  });
  form.addEventListener('submit', async event => {
    event.preventDefault();
    const chosen = open().filter(e => e.checked);
    all.disabled = true;
    for (let i = 0; i < chosen.length; i += 25) {
      button.disabled = true;
      button.textContent = `writing ${i} of ${chosen.length}`;
      const part = chosen.slice(i, i + 25);
      let result = {};
      try {
        const response = await fetch('apply', {method: 'POST', body: JSON.stringify(
          {kind: form.dataset.kind, ids: part.map(e => +e.name)})});
        result = await response.json();
      } catch (_) {}
      for (const input of part) {
        const problem = result[input.name] ?? 'no answer, is it still running?';
        const note = input.closest('.item').querySelector('.dim, .bad');
        note.textContent = problem || 'written';
        note.className = problem ? 'bad' : 'dim';
        input.remove();
      }
    }
    all.disabled = false;
    update();
  });
  update();
}
"""
MAX_SHOWN = 200


class Report:
    def __init__(self, folder, media, can_fix=False):
        self.folder = folder
        self.can_fix = can_fix
        self.index = {id(e): i for i, e in enumerate(media)}
        self.parts = []

    def add(self, text):
        self.parts.append(text)

    def section(self, title, text):
        self.add(f"<h2>{html.escape(title)}</h2><p>{html.escape(text)}</p>")

    def group(self, title, items, note=lambda e: "", fix=None, is_ticked=lambda e: True):
        """With [fix], the date or gps of these can be accepted."""
        fix = fix if self.can_fix else None
        shown = items if fix else items[:MAX_SHOWN]
        cells = [self._cell(e, note(e), fix, is_ticked(e)) for e in shown]
        if len(items) > len(shown):
            cells.append(f"<div>and {len(items) - len(shown)} more</div>")
        grid = f'<div class="grid">{"".join(cells)}</div>'
        if fix:
            name = {"date": "the date", "gps": "the place"}[fix]
            grid = (
                f'<form data-kind="{fix}" data-name="{name}">'
                '<p><label><input type="checkbox" class="all" checked> all</label></p>'
                f"{grid}<button></button></form>"
            )
        self.add(
            f"<details><summary>{html.escape(title)} "
            f'<span class="dim">({len(items)})</span></summary>{grid}</details>'
        )

    def _cell(self, item, note, fix, is_ticked):
        number = self.index[id(item)]
        # Browsers don't open files of this computer from a served page.
        link = f"file/{number}" if self.can_fix else html.escape(item.path.as_uri(), quote=True)
        name = html.escape(show(item.path.relative_to(self.folder)))
        is_shown = item.extension in SHOWN and not item.error
        image = f'<img loading="lazy" src="{link}" alt="">' if is_shown else ""
        name = f'<a href="{link}" target="_blank">{name}</a>'
        if fix and item.is_writable:
            box = f'<input type="checkbox" name="{number}"{" checked" if is_ticked else ""}>'
            image = f"<label>{image}{box}</label> "
        elif fix:
            note += f", but it can't be written into {item.extension} files"
        return f'<div class="item">{image}{name}<br><span class="dim">{html.escape(note)}</span></div>'

    def page(self):
        return (
            '<!DOCTYPE html><html lang="en"><meta charset="utf-8">'
            '<meta name="viewport" content="width=device-width">'
            f"<title>Photo check</title><style>{STYLE}</style>{''.join(self.parts)}"
            f"{f'<script>{SCRIPT}</script>' if self.can_fix else ''}</html>"
        )


def show(value):
    """Names can have bytes that aren't text."""
    return str(value).encode("utf-8", "replace").decode()


def day(date):
    if not date:
        return ""
    has_time = date.time() != datetime.min.time()
    return f"{date:%Y-%m-%d %H:%M}" if has_time else f"{date:%Y-%m-%d}"


def when(item):
    return day(item.moment) or (f"{item.named:%Y-%m-%d}" if item.named else "")


def build(folder, media, others, duplicates, guesses, unknown, towns, minutes, can_fix=False):
    report = Report(folder, media, can_fix)
    empty = [e for e in media if e.size == 0]
    broken = [e for e in media if e.error and e.size != 0]
    fine = [e for e in media if not e.error]
    no_date = [e for e in fine if not e.taken]
    dated = [e for e in no_date if e.named]
    undated = [e for e in no_date if not e.named]
    # A day off can be the time zone.
    odd = [
        e
        for e in fine
        if e.taken
        and (
            e.taken > datetime.now() + timedelta(days=1)
            or (e.named and not e.from_whatsapp and abs(e.taken - e.named) > timedelta(days=2))
        )
    ]
    wrong_type = [
        e
        for e in fine
        if e.real_type not in ("", e.extension, "qt")
        and not any({e.real_type, e.extension} <= group for group in SAME_TYPE)
    ]
    received = [e for e in unknown if e.from_whatsapp]
    unplaced = [e for e in unknown if not e.from_whatsapp]
    guessed = len(guesses)
    copies = sum(len(e) - 1 for e in duplicates)

    months = collections.Counter((e.date.year, e.date.month) for e in fine if e.date)
    names = collections.defaultdict(list)
    copied = {id(e) for group in duplicates for e in group[1:]}
    for item in fine:
        if item.date and id(item) not in copied:
            names[item.date.year, item.date.month, item.path.name.lower()].append(item)
    clashes = [e for e in names.values() if len(e) > 1]

    summary = [
        ("photos and videos", len(media)),
        ("empty files", len(empty)),
        ("damaged files", len(broken)),
        ("duplicates", copies),
        ("without a date", len(no_date)),
        ("... with a date in the name", len(dated)),
        ("with a strange date", len(odd)),
        ("with GPS", sum(1 for e in media if e.gps)),
        ("without GPS", guessed + len(unknown)),
        ("... with a place suggested", guessed),
    ]

    report.add("<h1>Photo check</h1>")
    report.add(f"<p>{html.escape(show(folder))}<br>{'Nothing changes until you press a button to write it.' if can_fix else 'Nothing was changed.'}</p><table>")
    report.add("".join(f"<tr><td>{count}</td><td style='text-align:left'>{name}</td></tr>" for name, count in summary))
    report.add("</table>")

    if empty or broken:
        report.section("Broken files", "Look for these in a backup before you delete them.")
        if empty:
            report.group("empty, 0 bytes", empty, when)
        if broken:
            report.group("damaged", broken, lambda e: e.error)

    if duplicates:
        report.section("Duplicates", "Exactly the same file more than once.")
        for group in duplicates[:MAX_SHOWN]:
            report.group(show(group[0].path.name), group)
        if len(duplicates) > MAX_SHOWN:
            report.add(f"<p>and {len(duplicates) - MAX_SHOWN} more</p>")

    if no_date or odd:
        report.section("Dates", "Without one inside of the file, apps sort it by when it was copied.")
        if dated:
            report.group("no date, but the name has one", dated, lambda e: "suggested: " + day(e.date_to_add), fix="date")
        if undated:
            report.group("no date at all", undated)
        if odd:
            report.group("strange date", odd, lambda e: f"file says {day(e.taken)}" + (f", name says {day(e.named)}" if e.named else ""))

    if guesses or unknown:
        report.section("Places", f"Suggestions come from other photos taken within {minutes} minutes.")
        days = collections.defaultdict(list)
        for guess in guesses:
            days[guess.item.moment.date()].append(guess)
        for date, group in days.items():
            places = [e for e, _ in collections.Counter(e.place for e in group).most_common()]
            title = ", ".join(places[:3]) + (f" and {len(places) - 3} more" if len(places) > 3 else "")
            notes = {id(e.item): e for e in group}

            def note(item):
                guess = notes[id(item)]
                sure = ", on the move, so less sure" if guess.unsure else ""
                return f"{item.moment:%H:%M}, near {guess.place}? GPS from {guess.minutes} min away{sure}"

            report.group(f"{date}: {title}?", [e.item for e in group], note, fix="gps", is_ticked=lambda e: not notes[id(e)].unsure)
        if unplaced:
            report.group("no idea where", unplaced, when)
        if received:
            report.group("from WhatsApp, which removes the place", received, when)

    if wrong_type:
        report.section("Wrong file ending", "Some apps refuse to open these.")
        report.group("wrong ending", wrong_type, lambda e: f"is a {e.real_type}")

    report.section("As year and month folders", "How it would look sorted into folders like 2025/11.")
    years = sorted({year for year, _ in months})
    head = "".join(f"<td>{month:02}</td>" for month in range(1, 13))
    rows = "".join(
        f"<tr><td>{year}</td>" + "".join(f"<td>{months.get((year, m)) or ''}</td>" for m in range(1, 13)) + "</tr>"
        for year in years
    )
    report.add(f'<table><tr class="dim"><td></td>{head}</tr>{rows}</table>')
    if undated:
        report.add(f"<p>{len(undated)} have no date to sort them by.</p>")
    if clashes:
        report.add(f"<p>{len(clashes)} names are used by different photos of the same month, so some need a new name.</p>")
    if others:
        listed = ", ".join(f"{count} {show(name)}" for name, count in others.most_common(12))
        report.add(f"<p>Other files, not checked: {html.escape(listed)}</p>")
    if towns.towns:
        report.add("<p>Town names: GeoNames, CC BY 4.0</p>")
    return report, summary


def main():
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(errors="replace")
    parser = argparse.ArgumentParser(description="Checks a photo archive. Changes nothing without --fix.")
    parser.add_argument("folder", type=Path)
    parser.add_argument("--fix", action="store_true", help="choose in the browser what to write into the photos")
    parser.add_argument("--report", type=Path, default=Path("photo-check.html"))
    parser.add_argument("--minutes", type=int, default=30, help="how far apart photos can be to suggest a place (default: 30)")
    parser.add_argument("--exiftool", default="exiftool", help="where ExifTool is, if it isn't found")
    parser.add_argument("--no-browser", action="store_true", help="with --fix, only print the address")
    options = parser.parse_args()

    folder, target = options.folder.resolve(), options.report.resolve()
    if not folder.is_dir():
        raise SystemExit(f"There is no folder {folder}")
    if folder in target.parents:
        raise SystemExit("Reports don't belong between your photos. Run this from another folder, or use --report.")
    if not options.fix and target.exists() and "<title>Photo check</title>" not in target.read_text("utf-8", "replace")[:500]:
        raise SystemExit(f"{target} is something else, so it stays. Use --report for another name.")
    exiftool = shutil.which(options.exiftool)
    if not exiftool:
        raise SystemExit(
            "ExifTool is missing.\n"
            "  Windows: winget install OliverBetz.ExifTool\n"
            "  Mac:     brew install exiftool\n"
            "  Linux:   sudo apt install libimage-exiftool-perl\n"
            "Or see https://exiftool.org"
        )

    print("Looking for photos...")
    media, others = find(folder)
    if not media:
        raise SystemExit("No photos or videos in there.")
    for item in media:
        item.named, item.named_has_time = date_in_name(item.path.name)
    readable = [e for e in media if not e.error and e.size > 0]
    for start in range(0, len(readable), BATCH):
        read_tags(exiftool, readable[start : start + BATCH])
        print(f"\rRead {min(start + BATCH, len(readable))} of {len(readable)}", end="", flush=True)
    print("\nLooking for duplicates...")
    duplicates = find_duplicates(media)
    for item in media:
        if item.size == 0:
            item.error = "empty"
    towns = Towns()
    guesses, unknown = guess_places(media, towns, options.minutes)
    report, summary = build(
        folder, media, others, duplicates, guesses, unknown, towns, options.minutes, options.fix
    )
    print()
    for name, count in summary:
        print(f"{count:8}  {name}")
    if not options.fix:
        target.write_text(report.page(), encoding="utf-8")
        print(f"\nNothing was changed. Open this to see all of it:\n{target}")
        return

    page = Page(media, guesses, Writer(exiftool, target.with_name("photo-check-changes.csv")))
    page.html = report.page().encode("utf-8")
    server = page.serve()
    address = f"http://127.0.0.1:{server.server_port}/{page.token}/"
    print(f"\nOpen this to choose what to write:\n{address}\nPress Ctrl+C here when you are done.", flush=True)
    if not options.no_browser:
        webbrowser.open(address)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        # Lets it finish what it's writing.
        with page.lock:
            print("\nDone.")


if __name__ == "__main__":
    main()
