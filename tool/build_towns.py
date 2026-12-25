"""Builds assets/places/towns.gz, the offline list of town names.

Data: https://www.geonames.org (CC BY 4.0), every town with 1000+ people.
Needs `pip install fonttools`. Run from the root of the repository.

The first line has the country names. Every other line is a town, from south
to north: name, index of the country, latitude, longitude.
"""

import gzip
import io
import urllib.request
import zipfile

from fontTools.ttLib import TTFont

URL = "https://download.geonames.org/export/dump/"
FONT = "assets/google_fonts/PressStart2P-Regular.ttf"
# Historical, abandoned and destroyed places, and districts: a name like "Mitte"
# says little without the city.
SKIP = {"PPLH", "PPLQ", "PPLW", "PPLX"}


def fetch(name):
    with urllib.request.urlopen(URL + name) as response:
        return response.read()


glyphs = TTFont(FONT).getBestCmap()


def rows(text):
    return [
        line.split("\t")
        for line in text.splitlines()
        if line and not line.startswith("#")
    ]


countries = {row[0]: row[4] for row in rows(fetch("countryInfo.txt").decode())}
codes = sorted(countries)
index = {code: i for i, code in enumerate(codes)}

archive = zipfile.ZipFile(io.BytesIO(fetch("cities1000.zip")))
towns = []
for row in rows(archive.read("cities1000.txt").decode()):
    name, ascii_name, latitude, longitude = row[1], row[2], row[4], row[5]
    if row[7] in SKIP or row[8] not in index:
        continue
    if any(ord(char) not in glyphs for char in name):
        name = ascii_name
    towns.append((float(latitude), float(longitude), name, index[row[8]]))
towns.sort()

lines = ["\t".join(countries[code] for code in codes)]
lines += [f"{n}\t{c}\t{lat:.2f}\t{lng:.2f}" for lat, lng, n, c in towns]
with open("assets/places/towns.gz", "wb") as file:
    file.write(gzip.compress("\n".join(lines).encode(), 9, mtime=0))
print(len(towns), "towns")
