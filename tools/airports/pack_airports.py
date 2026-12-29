#!/usr/bin/env python3
"""Packs the airports of OurAirports (public domain, https://ourairports.com/data/) into the database Iris answers
from (project/assets/airports/airports.json.gz, read by project/scripts/airports/airport_database.gd):

    pip install pyproj
    python tools/airports/pack_airports.py [folder with airports.csv, runways.csv, airport-frequencies.csv]

Without a folder it downloads them. Kept are the airports with a runway whose two ends are published. Published
elevations are above mean sea level; Iris' heights are above the WGS84 ellipsoid, so the geoid (EGM96, from cdn.proj.org) is added.
"""
import csv
import datetime
import gzip
import io
import json
import math
import os
import re
import sys
import tempfile
import urllib.request

import pyproj

SOURCE = "https://raw.githubusercontent.com/davidmegginson/ourairports-data/main/"
FILES = ("airports.csv", "runways.csv", "airport-frequencies.csv")
OUT = os.path.join(os.path.dirname(__file__), "..", "..", "project", "assets", "airports", "airports.json.gz")
GEOID = "us_nga_egm96_15.tif"
FOOT = 0.3048
SHORTEST = 250.0  # m
PAVED = re.compile(r"^(ASP|CON|PEM|BIT|TAR|PAVED|MAC|ASF|BLACKTOP|COP)", re.I)


def read(folder, name):
    if folder:
        with open(os.path.join(folder, name), encoding="utf-8") as f:
            return list(csv.DictReader(f))
    with urllib.request.urlopen(SOURCE + name) as r:
        return list(csv.DictReader(io.StringIO(r.read().decode("utf-8"))))


def number(text):
    try:
        value = float(text)
        return value if math.isfinite(value) else None
    except ValueError:
        return None


def runway_of(row, airport_elevation, geod):
    if row["closed"] == "1":
        return None
    ends = [(number(row[e + "_latitude_deg"]), number(row[e + "_longitude_deg"])) for e in ("le", "he")]
    if any(v is None for end in ends for v in end) or not row["le_ident"] or not row["he_ident"]:
        return None
    if row["le_ident"].startswith("H"):
        return None  # helipads
    _, _, length = geod.inv(ends[0][1], ends[0][0], ends[1][1], ends[1][0])
    published = (number(row["length_ft"]) or 0) * FOOT
    # Ends that do not fit the published length are mistakes in the data
    if length < SHORTEST or length > 7000 or (published > 0 and abs(length - published) > max(250.0, 0.15 * published)):
        return None
    heights, displaced = [], []
    for e in ("le", "he"):
        h = number(row[e + "_elevation_ft"])
        h = h * FOOT if h is not None else None
        heights.append(h if h is not None and (airport_elevation is None or abs(h - airport_elevation) < 100) else airport_elevation)
        d = (number(row[e + "_displaced_threshold_ft"]) or 0) * FOOT
        displaced.append(d if 0 <= d < 0.4 * length else 0)
    if heights[0] is None or heights[1] is None:
        heights = [h if h is not None else 0.0 for h in heights]
    surface = row["surface"].strip()[:24]
    return {"length": length, "ends": ends, "heights": heights, "names": [row["le_ident"].strip(), row["he_ident"].strip()],
            "width": (number(row["width_ft"]) or 0) * FOOT, "displaced": displaced, "surface": surface,
            "paved": bool(PAVED.match(surface)), "lighted": row["lighted"] == "1"}


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else None
    airports, runways, frequencies = (read(folder, f) for f in FILES)
    geod = pyproj.Geod(ellps="WGS84")
    by_airport, radio = {}, {}
    elevation = {a["id"]: (number(a["elevation_ft"]) or 0) * FOOT if a["elevation_ft"] else None for a in airports}
    for r in runways:
        packed = runway_of(r, elevation.get(r["airport_ref"]), geod)
        if packed:
            by_airport.setdefault(r["airport_ref"], []).append(packed)
    for f in frequencies:
        mhz = number(f["frequency_mhz"])
        if mhz and 100 < mhz < 400:
            radio.setdefault(f["airport_ref"], []).append([f["type"].strip()[:12], round(mhz, 3)])

    grids = tempfile.mkdtemp()
    with urllib.request.urlopen("https://cdn.proj.org/" + GEOID) as r, open(os.path.join(grids, GEOID), "wb") as f:
        f.write(r.read())
    pyproj.datadir.append_data_dir(grids)
    geoid = pyproj.Transformer.from_pipeline("+proj=pipeline +step +proj=unitconvert +xy_in=deg +xy_out=rad +step +proj=vgridshift "
                                             "+grids=" + GEOID + " +multiplier=1 +step +proj=unitconvert +xy_in=rad +xy_out=deg")

    def ellipsoidal(lat, lon, above_sea):
        return round(geoid.transform(lon, lat, above_sea)[2], 1)

    sizes = {"small_airport": 0, "medium_airport": 1, "large_airport": 2}
    out, taken = [], set()
    for a in airports:
        lanes = by_airport.get(a["id"])
        lat, lon = number(a["latitude_deg"]), number(a["longitude_deg"])
        if a["type"] not in sizes or not lanes or lat is None or lon is None:
            continue
        # Two airports with one code are mistakes in the data: the second one gets another
        names = [c.upper() for c in (a["icao_code"], a["gps_code"], a["ident"], a["ident"] + "-" + a["id"]) if c]
        code = next(c for c in names if c not in taken)
        taken.add(code)
        height = ellipsoidal(lat, lon, elevation[a["id"]] if elevation[a["id"]] is not None else lanes[0]["heights"][0])
        entry = {"code": code, "name": a["name"], "size": sizes[a["type"]], "at": [round(lat, 6), round(lon, 6), height], "runways": []}
        for key, value in (("iata", a["iata_code"]), ("town", a["municipality"]), ("country", a["iso_country"])):
            if value:
                entry[key] = value
        also = sorted({c for c in (a["ident"], a["gps_code"], a["local_code"]) if c and c != code})
        if also:
            entry["also"] = also
        for r in sorted(lanes, key=lambda r: -r["length"])[:12]:
            ends = []
            for (la, lo), h in zip(r["ends"], r["heights"]):
                ends += [round(la, 7), round(lo, 7), ellipsoidal(la, lo, h)]
            entry["runways"].append(r["names"] + ends + [round(r["width"], 1), round(r["displaced"][0], 1), round(r["displaced"][1], 1),
                                                         r["surface"], int(r["paved"]), int(r["lighted"])])
        if a["id"] in radio:
            entry["radio"] = radio[a["id"]][:24]
        out.append(entry)
    out.sort(key=lambda e: e["code"])
    data = {"source": "OurAirports (public domain), %s" % datetime.date.today().isoformat(), "airports": out}
    text = json.dumps(data, ensure_ascii=False, separators=(",", ":"), allow_nan=False).encode("utf-8")
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "wb") as f, gzip.GzipFile("", "wb", 9, f, mtime=0) as z:
        z.write(text)
    print("%d airports, %d runways, %.1f MB, packed %.1f MB" % (len(out), sum(len(e["runways"]) for e in out), len(text) / 1e6, os.path.getsize(OUT) / 1e6))


if __name__ == "__main__":
    main()
