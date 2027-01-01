"""Draws the aircraft carrier of Iris: python make_carrier.py <models folder> [--draft]"""
import argparse
import sys
import time
from multiprocessing import Pool
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "aircraft"))
import paint  # noqa: E402
import structure  # noqa: E402
import topside  # noqa: E402
from meshes import Part, picture, write_glb  # noqa: E402


Part.REPEATS = 1 / 8  # the picture of painted steel is 8 m wide


def linear(rgb):
    c = np.asarray(rgb, float) / 255
    return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)


def _job(a):
    return getattr(paint, a[0])(*a[1:])


def materials(draft):
    n = 1024 if draft else 4096
    jobs = [("deck_tile", i, n) for i in range(4)] + [("hull_picture", n * 2), ("steel", n // 2)]
    with Pool(4) as pool:
        made = pool.map(_job, jobs, chunksize=1)
    pics, mats = {}, {}
    for name, got in zip(["deck0", "deck1", "deck2", "deck3", "hull", "steel"], made):
        pics[name], pics[name + "_normal"], pics[name + "_orm"] = picture(got[0]), picture(got[1], quality=90), picture(got[2], quality=88)
    pics["number"], pics["net"], pics["lattice"] = (picture(f(), "PNG") for f in (lambda: paint.number(1), paint.net, paint.lattice))
    pics["flag"] = picture(paint.flag())

    def own(s):
        return {"pbrMetallicRoughness": {"baseColorTexture": {"index": s}, "metallicRoughnessTexture": {"index": s + "_orm"}}, "normalTexture": {"index": s + "_normal"}}

    def steel(rgb, rough=.62, metal=0.0, bump=.6):
        m = own("steel")
        m["pbrMetallicRoughness"] |= {"baseColorFactor": [*np.round(linear(rgb), 5).tolist(), 1.0], "metallicFactor": metal, "roughnessFactor": min(1, rough / .82)}
        m["normalTexture"]["scale"] = bump
        return m

    def plain(rgb, rough, metal=0.0, glow=None):
        m = {"pbrMetallicRoughness": {"baseColorFactor": [*np.round(linear(rgb), 5).tolist(), 1.0], "metallicFactor": metal, "roughnessFactor": rough}}
        return m | ({"emissiveFactor": glow} if glow else {})

    def cut(s, two=True):
        return {"pbrMetallicRoughness": {"baseColorTexture": {"index": s}, "metallicFactor": 0, "roughnessFactor": .7}, "alphaMode": "MASK", "alphaCutoff": .5, "doubleSided": two}
    for s in ("deck0", "deck1", "deck2", "deck3", "hull"):
        mats["cvn_" + s] = own(s)
    mats |= {
        "cvn_gray": steel((142, 148, 152)), "cvn_gray_dark": steel((84, 88, 92), .7), "cvn_edge": steel((112, 114, 112), .75), "cvn_white": steel((228, 229, 226), .45, bump=.2),
        "cvn_raft": steel((214, 214, 208), .5, bump=.1), "cvn_walk": steel((72, 76, 80), .9), "cvn_grate": steel((58, 60, 62), .8),
        "cvn_hangar": steel((206, 208, 202), .6) | {"emissiveFactor": [.05, .048, .042]}, "cvn_hangar_floor": steel((74, 78, 80), .7), "cvn_red": steel((110, 42, 36), .6), "cvn_black": steel((26, 26, 27), .8),
        "cvn_yellow": steel((212, 166, 34), .5, bump=.2), "cvn_rescue": steel((176, 38, 28), .5, bump=.2), "cvn_blue": steel((40, 62, 120), .5, bump=.2),
        "cvn_gold": steel((206, 158, 62), .35, .6, .2), "cvn_steel": steel((120, 120, 122), .42, .9), "cvn_bronze": steel((168, 128, 74), .4, .9, .2), "cvn_wire": plain((70, 68, 64), .45, .85),
        "cvn_glass": plain((18, 30, 32), .06, .1), "cvn_lamp": plain((250, 248, 236), .2, glow=[.9, .87, .75]), "cvn_lamp_red": plain((180, 20, 14), .2, glow=[.6, .03, .02]),
        "cvn_lamp_green": plain((20, 170, 80), .2, glow=[.03, .8, .25]), "cvn_lens": plain((240, 170, 40), .1, glow=[.9, .5, .05]),
        "cvn_net": cut("net"), "cvn_lattice": cut("lattice"), "cvn_number": cut("number", False),
        "cvn_flag": {"pbrMetallicRoughness": {"baseColorTexture": {"index": "flag"}, "metallicFactor": 0, "roughnessFactor": .8}, "doubleSided": True},
    }
    return mats, pics


def build():
    hull, top, fittings = Part("Hull"), Part("Island"), Part("Fittings")
    structure.hull(hull)
    structure.deck(hull)
    structure.hangar(hull)
    structure.fantail(hull)
    topside.island(top)
    topside.mainmast(top)
    topside.aftmast(top)
    # the pedestal of the big flat radar
    top.lathe("cvn_gray", (29.9, -53.3, topside.D + 16.6), (0, 0, 1), [(0, 1.35), (.3, 1.25), (3.9, .8), (4.3, .8)], 12)
    parts = [hull, top, fittings]
    parts += topside.weapons(fittings)
    for f in (topside.catwalks, topside.rafts, topside.nets, topside.aerials, topside.landing_aids, topside.bow, topside.side_details, topside.deck_gear, topside.lamps):
        f(fittings)
    parts += structure.elevators() + structure.deflectors() + structure.shuttles() + structure.wires(fittings) + topside.radars()
    return parts


MODEL = """# Written by tools/carrier/make_carrier.py
irisModel: 1
description: "Aircraft carrier of the Nimitz class (CVN-68), 332 m"
author: "Iris"
file: cvn-68.glb
transform:
  forward: -Z
  up: +Y
  origin: [0, 0, 0]   # amidships at the waterline; the flight deck lies {deck} m above it
hull:
  waterline: 0
  metacentric_height: 2.8
articulations:
  # RPR names two elevators, catapults and deflectors and three wires; `Extension` of the same part is the one after the last of them
  # 0 up at the flight deck, 1 down at the hangar
  - {{ part: DeckElevator1, metric: Position, animation: Elevator_1, travel: 15 }}
  - {{ part: DeckElevator2, metric: Position, animation: Elevator_2, travel: 15 }}
  - {{ part: DeckElevator1, metric: Extension, animation: Elevator_3, travel: 15 }}
  - {{ part: DeckElevator2, metric: Extension, animation: Elevator_4, travel: 15 }}
  # 0 flat, 1 raised
  - {{ part: JetBlastDeflector1, metric: Position, animation: Deflector_1, travel: 5 }}
  - {{ part: JetBlastDeflector2, metric: Position, animation: Deflector_2, travel: 5 }}
  - {{ part: JetBlastDeflector1, metric: Extension, animation: Deflector_3, travel: 5 }}
  - {{ part: JetBlastDeflector2, metric: Extension, animation: Deflector_4, travel: 5 }}
  # Shuttle: 0 ready for an aircraft, 1 at the end of its track
  - {{ part: Catapult1, metric: Position, animation: Shuttle_1 }}
  - {{ part: Catapult2, metric: Position, animation: Shuttle_2 }}
  - {{ part: Catapult1, metric: Extension, animation: Shuttle_3 }}
  - {{ part: Catapult2, metric: Extension, animation: Shuttle_4 }}
  # Wires from the stern: 0 across the deck, 1 pulled out {run:.0f} m along the landing area's centre line
  - {{ part: ArrestorWires1, metric: Position, animation: Wire_1 }}
  - {{ part: ArrestorWires2, metric: Position, animation: Wire_2 }}
  - {{ part: ArrestorWires3, metric: Position, animation: Wire_3 }}
  - {{ part: ArrestorWires1, metric: Extension, animation: Wire_4 }}
{weapons}rotors:
  - {{ kind: other, node: Radar_SPS48, axis: [0, 1, 0], rpm: 15, spin_up: 10 }}
  - {{ kind: other, node: Radar_SPS49, axis: [0, 1, 0], rpm: 6, spin_up: 15 }}
  - {{ kind: other, node: Radar_Navigation, axis: [0, 1, 0], rpm: 24, spin_up: 4 }}
effects:
  - {{ kind: wake, position: [0, 0, 0], size: 40.8 }}
lights:
  - {{ kind: navigation_left, position: [25.0, 34.0, 41.0] }}
  - {{ kind: navigation_right, position: [37.4, 34.0, 41.0] }}
  - {{ kind: navigation_tail, position: [0, 17.5, 163.2] }}
"""


def descriptor():
    w = "".join(f"  - {{ part: {p}{k}, metric: Azimuth, node: {n}_{k}, frame: local, axis: [0, -1, 0], smoothing: 0.6 }}\n"
                for p, n, c in (("PrimaryLauncher", "Launcher", 4), ("PrimaryDefenseSystems", "Turret", 3)) for k in range(1, c + 1))
    return MODEL.format(deck=structure.D, run=structure.S.WIRE_RUN, weapons="  # Missile launchers and guns: against how they lie at rest, to starboard positive\n" + w)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("models", type=Path)
    ap.add_argument("--draft", action="store_true", help="small pictures")
    a = ap.parse_args()
    out = a.models / "cvn-68"
    out.mkdir(parents=True, exist_ok=True)
    t = time.time()
    (out / "model.yaml").write_text(descriptor())
    parts = build()
    print(f"shapes {time.time() - t:.0f} s")
    mats, pics = materials(a.draft)
    print(f"pictures {time.time() - t:.0f} s")
    n = write_glb(out / "cvn-68.glb", parts, mats, pics, "Iris tools/carrier/make_carrier.py")
    print(f"{n} triangles, {time.time() - t:.0f} s")
    for p in sorted(parts, key=lambda p: -sum(len(x[1]) for x in p.tris))[:6]:
        print("  ", p.name, sum(len(x[1]) for x in p.tris))


if __name__ == "__main__":
    main()
