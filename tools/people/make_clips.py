"""Makes the movements of Iris' people: project/models/people/clips.glb and clips.json.

    python tools/people/make_clips.py <Microsoft-Rocketbox> <UAL1_Standard.glb> <UAL2_Standard.glb>

Sources: the animations of Microsoft Rocketbox (MIT), Quaternius' Universal Animation Library 1 and 2 (CC0), moved onto the
Rocketbox skeleton, and postures made here from the directions of the limbs (prone, crawling, kneeling, hands up...).

Every clip holds the rotations of the bones and the position of the hips for a person whose hips are 1 m above the ground
(Skeleton3D.motion_scale scales it to each person), without the way walked: clips.json has the speed that goes with it. Clips of
steps start with the left foot's contact, so that they can be mixed."""
import glob
import json
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_people import SCENE_IMPORT, res  # noqa: E402
from rig import (FPS, HIPS, Glb, arc, axis_angle, import_fbx, qinv, qmul, qrot, read_clip, read_glb_clips, read_rig,  # noqa: E402
                 slerp, to_local)

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "..", "project", "models", "people")

# clip -> Rocketbox animation, for men (m) and women (f)
STEPS = {"walk_slow": "walk_slow_01", "walk": "walk_neutral", "walk_fast": "walk_fast_01", "run_slow": "run_slow_01",
         "run": "run_neutral", "run_fast": "run_fast_01", "walk_hurt": "walk_bruised"}
LOOPS = {"idle_1": "idle_breathe_01", "idle_2": "idle_neutral_01", "idle_3": "idle_neutral_02", "idle_4": "idle_look_around_01",
         "idle_5": "idle_neutral_04", "sit_1": "sit_chair_idle_neutral_02",
         "sit_2": "sit_chair_breathe_01", "squat": "crouch_idle"}
# clip -> Quaternius animation
QUATERNIUS = {"crouch": "Crouch_Idle_Loop", "crouch_walk": "Crouch_Fwd_Loop", "swim": "Swim_Fwd_Loop", "tread": "Swim_Idle_Loop",
              "fall": "Jump_Loop", "land": "Jump_Land", "jump": "Jump_Start", "die": "Death01",
              "pistol_low": "Pistol_Idle_Loop", "pistol_aim": "Pistol_Aim_Neutral"}
PAIRS = {"pelvis": "Pelvis", "spine_01": "Spine", "spine_02": "Spine1", "spine_03": "Spine2", "neck_01": "Neck", "Head": "Head"}
CHILD = {"pelvis": "spine_01", "spine_01": "spine_02", "spine_02": "spine_03", "spine_03": "neck_01", "neck_01": "Head"}
for s, side in (("l", "L"), ("r", "R")):
    chain = ["clavicle", "upperarm", "lowerarm", "hand", "middle_01"]
    leg = ["thigh", "calf", "foot", "ball"]
    for bones in (chain, leg):
        for a, b in zip(bones, bones[1:]):
            CHILD["%s_%s" % (a, s)] = "%s_%s" % (b, s)
    for a, b in zip(["clavicle", "upperarm", "lowerarm", "hand", "thigh", "calf", "foot", "ball"],
                    ["Clavicle", "UpperArm", "Forearm", "Hand", "Thigh", "Calf", "Foot", "Toe0"]):
        PAIRS["%s_%s" % (a, s)] = "%s %s" % (side, b)
    for finger, number in (("thumb", 0), ("index", 1), ("middle", 2), ("ring", 3), ("pinky", 4)):
        for joint, end in ((1, ""), (2, "1"), (3, "2")):
            PAIRS["%s_0%d_%s" % (finger, joint, s)] = "%s Finger%d%s" % (side, number, end)
            if joint < 3:
                CHILD["%s_0%d_%s" % (finger, joint, s)] = "%s_0%d_%s" % (finger, joint + 1, s)
FACE_KEPT = ("EyeBlink", "REye", "LEye")


def bone(name):
    return HIPS + " " + name


def body_bones(rig):
    face = {i for i, p in enumerate(rig.parents) if rig.names[p] == bone("Head")}
    return [i for i, n in enumerate(rig.names) if i > 0 and (i not in face or any(k in n for k in FACE_KEPT))]


class Clip:
    def __init__(self, rotations, hips, loop, speed=0.0):
        self.rotations, self.hips, self.loop, self.speed = rotations, hips, loop, speed


# ------------------------------------------------------------------------------------------- Rocketbox

def rocketbox(library, name, target):
    path = glob.glob(os.path.join(library, "Assets", "Animations", "*", name + ".max.fbx"))
    if not path:
        print("no animation", name)
        return None
    rig, rotations, hips, moved = read_clip(import_fbx(path[0]))
    order = [rig.index[n] for n in target.names]
    return rig, rotations[:, order], hips, moved


def steps(library, name, target, height):
    rig, rotations, hips, moved = rocketbox(library, name, target)
    n = len(rotations) - 1  # the last frame is the first one again
    way = hips[-1] - hips[0]
    hips = hips - way * (np.arange(n + 1) / n)[:, None] * [1, 0, 1]
    speed = float(np.hypot(way[0], way[2])) / (n / FPS)
    # Start where the left foot is furthest ahead
    wp, _ = target.world(rotations)
    start = int(np.argmax((wp[:n, target.index[bone("L Foot")]] - wp[:n, 1])[:, 2]))
    turn = np.r_[np.arange(start, n), np.arange(0, start + 1)]
    return Clip(rotations[turn], hips[turn] / height, True, speed / height)


# ------------------------------------------------------------------------------------------- Quaternius

def retarget(source, clip, target):
    """A clip of another skeleton: every bone turns in the world as its counterpart does, from a common pose."""
    rotations, positions = clip
    sp, sq = source.world()
    tp, tq = target.world()
    wp, wq = source.world(rotations, positions)
    order = [HIPS]
    out = np.repeat(target.rotations[None], len(rotations), 0)
    world = {}
    reference = {}
    for s, t in PAIRS.items():
        i, k = source.index[s], target.index[bone(t)]
        ref = tq[0, k]
        if s in CHILD and s != "pelvis":
            a = source.index[CHILD[s]]
            t_child = PAIRS.get(CHILD[s])
            want = sp[0, a] - sp[0, i]
            have = tp[0, target.index[bone(t_child)]] - tp[0, k]
            ref = qmul(arc(have, want), ref)
        reference[k] = ref
        world[k] = qmul(qmul(wq[:, i], qinv(sq[0, i])), ref)
    pelvis = source.index["pelvis"]
    # The hips bone (Bip01) turns with the pelvis
    world[1] = qmul(qmul(wq[:, pelvis], qinv(sq[0, pelvis])), tq[0, 1])
    q = np.zeros_like(out)
    q[:, 0] = [0, 0, 0, 1]
    for i, p in enumerate(target.parents):
        if p < 0:
            continue
        q[:, i] = world[i] if i in world else qmul(q[:, p], target.rotations[i])
        out[:, i] = qmul(qinv(q[:, p]), q[:, i])
    # The legs of the two are not of the same length: the hips go by the height above the ground
    return out, wp[:, pelvis] / sp[0, pelvis, 1]


def speed_of_feet(rig, clip):
    """How fast the foot on the ground goes back under the hips: the speed of the walk (hips at 1 m)."""
    wp, _ = rig.world(clip.rotations)
    height = wp[0, 1, 1]
    feet = np.stack([wp[:, rig.index[bone(s + " Toe0")]] - wp[:, 1] + clip.hips * height for s in "LR"])
    down = np.argmin(feet[:, :, 1], 0)
    back = -np.diff(feet[:, :, 2], axis=1) * FPS
    return float(np.median(back[down[:-1], np.arange(len(down) - 1)])) / height


# ------------------------------------------------------------------------------------------- made here

LIMBS = {"L Clavicle": "L UpperArm", "L UpperArm": "L Forearm", "L Forearm": "L Hand", "L Hand": "L Finger2",
         "R Clavicle": "R UpperArm", "R UpperArm": "R Forearm", "R Forearm": "R Hand", "R Hand": "R Finger2",
         "L Thigh": "L Calf", "L Calf": "L Foot", "L Foot": "L Toe0", "R Thigh": "R Calf", "R Calf": "R Foot", "R Foot": "R Toe0"}


def posture(target, hips, body=(0, 0, 0), limbs=None, spine=0.0, head=0.0, curl=0.0, twist=None):
    """Local rotations and hips position. body: pitch forward, yaw left, roll right (degrees); limbs: bone -> direction it points
    to, in the body's level frame (x left, y up, z ahead); spine, head: bend forward spread over their bones; curl: fingers;
    twist: bone -> turn around its own direction."""
    tp, tq = target.world()
    turn = qmul(axis_angle([0, 1, 0], body[1]), qmul(axis_angle([1, 0, 0], body[0]), axis_angle([0, 0, 1], body[2])))
    q = np.zeros_like(target.rotations)
    q[0] = [0, 0, 0, 1]
    bend = {"Spine": spine / 3, "Spine1": 2 * spine / 3, "Spine2": spine, "Neck": spine + head / 2, "Head": spine + head}
    out = target.rotations.copy()
    for i, p in enumerate(target.parents):
        if p < 0:
            continue
        name = target.names[i].replace(HIPS, "").strip()
        if i == 1 or name == "Pelvis":
            q[i] = qmul(turn, tq[0, i])
        elif name in bend:
            q[i] = qmul(turn, qmul(axis_angle([1, 0, 0], bend[name]), tq[0, i]))
        else:
            q[i] = qmul(q[p], target.rotations[i])
            if limbs and name in limbs:
                child = target.index[bone(LIMBS[name])]
                q[i] = qmul(arc(qrot(q[i], target.positions[child]), limbs[name]), q[i])
                if twist and name in twist:
                    q[i] = qmul(axis_angle(limbs[name], twist[name]), q[i])
            elif curl and "Finger" in name and "Finger0" not in name:
                out[i] = qmul(target.rotations[i], axis_angle([0, 0, 1], -curl))
                q[i] = qmul(q[p], out[i])
        out[i] = qmul(qinv(q[p]), q[i])
    return out, np.asarray(hips, float)


def mirrored(limbs):
    swap = {"L": "R", "R": "L"}
    return {swap[k[0]] + k[1:]: (-v[0], v[1], v[2]) for k, v in limbs.items()}


def cycle(poses, seconds):
    """A loop through the postures, eased."""
    n = int(round(seconds * FPS))
    rotations, hips = [], []
    for f in range(n + 1):
        x = f / n * len(poses)
        k = int(x) % len(poses)
        t = 0.5 - 0.5 * np.cos(np.pi * (x - int(x)))
        a, b = poses[k], poses[(k + 1) % len(poses)]
        rotations.append(slerp(a[0], b[0], t))
        hips.append(a[1] * (1 - t) + b[1] * t)
    return Clip(np.array(rotations), np.array(hips), True)


def made(rig):
    clips = {}
    down = {"L Foot": (0.1, -0.35, 1), "R Foot": (-0.1, -0.35, 1)}

    # Prone, on the elbows; the hips a hand above the ground
    prone = {"L Thigh": (0.28, -0.03, -1), "L Calf": (0.12, -0.02, -1), "L Foot": (0.5, -0.5, -1),
             "R Thigh": (-0.28, -0.03, -1), "R Calf": (-0.12, -0.02, -1), "R Foot": (-0.5, -0.5, -1),
             "L UpperArm": (0.35, -1, 0.45), "L Forearm": (-0.55, -0.12, 1), "L Hand": (-0.4, -0.1, 1),
             "R UpperArm": (-0.35, -1, 0.45), "R Forearm": (0.55, -0.12, 1), "R Hand": (0.4, -0.1, 1)}
    a = posture(rig, (0, 0.15, 0), (90, 0, 0), prone, spine=-22, head=-45)
    b = posture(rig, (0, 0.15, 0), (90, 0, 0), prone, spine=-24, head=-40)
    clips["prone"] = cycle([a, b], 4.0)

    # Crawling: one knee and the other elbow ahead
    left = dict(prone)
    left.update({"L Thigh": (0.95, -0.05, -0.15), "L Calf": (0.15, -0.08, -1), "R Thigh": (-0.12, -0.03, -1),
                 "R UpperArm": (-0.35, -0.55, 1), "R Forearm": (0.25, -0.25, 1), "L UpperArm": (0.7, -0.8, -0.2)})
    a = posture(rig, (0.02, 0.16, 0), (88, 8, -7), left, spine=-18, head=-42)
    b = posture(rig, (-0.02, 0.16, 0), (88, -8, 7), mirrored(left), spine=-18, head=-42)
    clips["crawl"] = cycle([a, b], 1.8)
    clips["crawl"].speed = 0.55

    # Kneeling on the right knee
    kneel = {"L Thigh": (0.18, -0.03, 1), "L Calf": (0.02, -1, 0.04), "L Foot": (0.12, -0.4, 1),
             "R Thigh": (-0.12, -1, -0.12), "R Calf": (-0.02, -0.12, -1), "R Foot": (0, -1, -0.35),
             "L UpperArm": (0.3, -1, 0.35), "L Forearm": (-0.1, -0.35, 1), "R UpperArm": (-0.32, -1, 0.05),
             "R Forearm": (0.1, -1, 0.35)}
    a = posture(rig, (0, 0.53, 0), (4, 0, 0), kneel, spine=6, curl=12)
    b = posture(rig, (0, 0.528, 0), (4, 0, 0), kneel, spine=8, curl=12)
    clips["kneel"] = cycle([a, b], 4.0)

    # Under a parachute: hands at the risers, legs hanging together
    hang = {"L Thigh": (0.06, -1, 0.3), "L Calf": (0.0, -1, -0.12), "L Foot": (0.1, -0.8, 0.8),
            "R Thigh": (-0.06, -1, 0.3), "R Calf": (0.0, -1, -0.12), "R Foot": (-0.1, -0.8, 0.8),
            "L UpperArm": (0.75, 0.75, 0.3), "L Forearm": (-0.35, 1, 0.05), "L Hand": (-0.2, 1, 0.1),
            "R UpperArm": (-0.75, 0.75, 0.3), "R Forearm": (0.35, 1, 0.05), "R Hand": (0.2, 1, 0.1)}
    swing = {**hang, "L Thigh": (0.08, -1, 0.42), "R Thigh": (-0.08, -1, 0.2)}
    clips["parachute"] = cycle([posture(rig, (0, 1, 0), (2, 0, 2), hang, curl=45), posture(rig, (0, 1, 0), (-2, 0, -2), swing, curl=45)], 4.0)

    # The arms alone, over any movement of the legs (the others are taken from the rest)
    up = {"L UpperArm": (0.9, 0.35, 0.05), "L Forearm": (0.12, 1, 0.12), "L Hand": (0.05, 1, 0.1),
          "R UpperArm": (-0.9, 0.35, 0.05), "R Forearm": (-0.12, 1, 0.12), "R Hand": (-0.05, 1, 0.1)}
    clips["arms_up"] = cycle([posture(rig, (0, 1, 0), limbs={**up, **down}), posture(rig, (0, 1, 0), limbs={**up, **down}, spine=2)], 3.0)
    back = {"L UpperArm": (0.3, -1, -0.45), "L Forearm": (-0.75, -0.75, -0.3), "L Hand": (-0.8, -0.6, -0.1),
            "R UpperArm": (-0.3, -1, -0.45), "R Forearm": (0.75, -0.75, -0.3), "R Hand": (0.8, -0.6, -0.1)}
    clips["arms_back"] = cycle([posture(rig, (0, 1, 0), limbs=back, head=14, curl=20), posture(rig, (0, 1, 0), limbs=back, head=17, curl=20)], 4.0)
    # A rifle across the chest, muzzle down to the left
    low = {"R UpperArm": (-0.32, -1, -0.12), "R Forearm": (0.45, 0.02, 1), "R Hand": (0.6, -0.2, 0.8),
           "L UpperArm": (0.25, -1, 0.35), "L Forearm": (-0.02, 0.05, 1), "L Hand": (-0.3, 0.1, 1)}
    clips["rifle_low"] = cycle([posture(rig, (0, 1, 0), limbs=low, curl=62), posture(rig, (0, 1, 0), limbs=low, spine=1.5, curl=62)], 4.0)
    # At the shoulder, aiming ahead
    aim = {"R UpperArm": (-0.75, -0.5, 0.55), "R Forearm": (0.42, 0.42, 0.75), "R Hand": (0.3, 0.1, 1),
           "L UpperArm": (-0.1, -0.35, 1), "L Forearm": (-0.35, 0.28, 1), "L Hand": (-0.3, 0.25, 1)}
    clips["rifle_aim"] = cycle([posture(rig, (0, 1, 0), limbs=aim, spine=6, head=6, curl=62),
                                posture(rig, (0, 1, 0), limbs=aim, spine=7, head=6, curl=62)], 4.0)
    # A lamp in the right hand, held ahead
    lamp = {"R UpperArm": (-0.25, -1, 0.1), "R Forearm": (0.05, -0.05, 1), "R Hand": (0.05, -0.1, 1),
            "L UpperArm": (0.14, -1, -0.02), "L Forearm": (0.08, -1, 0.14), "L Hand": (0.03, -1, 0.1)}
    clips["lamp"] = cycle([posture(rig, (0, 1, 0), limbs=lamp, curl=50), posture(rig, (0, 1, 0), limbs=lamp, spine=1, curl=50)], 4.0)
    return clips


# ------------------------------------------------------------------------------------------- output

def write(rig, clips):
    os.makedirs(OUT, exist_ok=True)
    glb = Glb()
    glb.skeleton(rig)
    kept = body_bones(rig)
    table = {}
    for name, clip in clips.items():
        times = glb.accessor((np.arange(len(clip.rotations)) / FPS).astype(np.float32), "SCALAR")
        channels, samplers = [], []

        def track(node, path, values, kind):
            short = kind == "VEC4"  # rotations as 16 bit numbers
            output = np.round(values * 32767).astype(np.int16) if short else values.astype(np.float32)
            samplers.append({"input": times, "output": glb.accessor(output, kind, None, short), "interpolation": "LINEAR"})
            channels.append({"sampler": len(samplers) - 1, "target": {"node": node, "path": path}})

        for i in kept:
            q = clip.rotations[:, i].copy()
            for f in range(1, len(q)):  # neighbours on the same side
                if q[f] @ q[f - 1] < 0:
                    q[f] = -q[f]
            track(i, "rotation", q, "VEC4")
        track(1, "translation", clip.hips, "VEC3")
        glb.add("animations", {"name": name, "channels": channels, "samplers": samplers})
        table[name] = {"length": round((len(clip.rotations) - 1) / FPS, 4), "loop": clip.loop, "speed": round(clip.speed, 4)}
    path = os.path.join(OUT, "clips.glb")
    glb.write(path)
    with open(path + ".import", "w", newline="\n") as f:
        f.write(SCENE_IMPORT % (res(path), "true", "false", ""))
    with open(os.path.join(OUT, "clips.json"), "w", newline="\n") as f:
        json.dump(table, f, indent=1)
    print(len(clips), "clips,", round(os.path.getsize(path) / 1e6, 1), "MB")


def main():
    library, ual1, ual2 = sys.argv[1:4]
    avatars = os.path.join(library, "Assets", "Avatars")
    man = read_rig(import_fbx(os.path.join(avatars, "Adults/Male_Adult_06/Export/Male_Adult_06.fbx")))
    woman = read_rig(import_fbx(os.path.join(avatars, "Adults/Female_Adult_08/Export/Female_Adult_08.fbx")))
    clips = {}
    for sex, rig in (("m", man), ("f", woman)):
        height = rig.world()[0][0, 1, 1]
        for name, source in STEPS.items():
            clips["%s_%s" % (name, sex)] = steps(library, "%s_%s" % (sex, source), rig, height)
        for name, source in LOOPS.items():
            found = rocketbox(library, "%s_%s" % (sex, source), rig)
            if found:
                clips["%s_%s" % (name, sex)] = Clip(found[1], found[2] / height, True)
    libraries = [read_glb_clips(p) for p in (ual1, ual2)]
    for name, source in QUATERNIUS.items():
        rig, found = next(x for x in libraries if source in x[1])
        rotations, hips = retarget(rig, found[source], man)
        clips[name] = Clip(rotations, hips, source.endswith("_Loop"))
        if name == "crouch_walk":
            clips[name].speed = speed_of_feet(man, clips[name])
    clips.update(made(man))
    write(man, clips)


if __name__ == "__main__":
    main()
