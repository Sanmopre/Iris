"""Makes Iris' people (project/models/<name>/) from the Microsoft Rocketbox avatars (MIT licence).

    git clone --depth 1 https://github.com/microsoft/Microsoft-Rocketbox
    python tools/people/make_people.py <Microsoft-Rocketbox> [name ...]      (Python with bpy, numpy and pillow)

people.json says which avatar each person is. Each becomes a glTF with its skeleton (names and axes of the clips of
make_clips.py, so every clip fits every person), WebP textures next to it, their Godot import settings (compressed in video
memory) and the model's descriptor."""
import glob
import json
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from rig import HIPS, Glb, bpy, import_fbx, read_rig  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
MODELS = os.path.join(HERE, "..", "..", "project", "models")
SIZE = {"color": 2048, "normal": 1024, "surface": 1024}
FEMALE = ("woman", "girl", "builder_03", "cook_01", "paramedic_02", "firefighter_02", "soldier_04", "pilot_02", "runner_02")

TEXTURE_IMPORT = """[remap]

importer="texture"
type="CompressedTexture2D"

[deps]

source_file="%s"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/normal_map=%d
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=%d
roughness/src_normal=""
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
"""
SCENE_IMPORT = """[remap]

importer="scene"
importer_version=1
type="PackedScene"

[deps]

source_file="%s"

[params]

nodes/root_type=""
nodes/root_name=""
nodes/apply_root_scale=true
nodes/root_scale=1.0
meshes/ensure_tangents=true
meshes/generate_lods=true
meshes/create_shadow_meshes=true
meshes/light_baking=0
meshes/force_disable_compression=false
skins/use_named_skins=true
animation/import=%s
animation/fps=30
animation/trimming=false
animation/remove_immutable_tracks=%s
import_script/path="%s"
_subresources={}
gltf/naming_version=2
gltf/embedded_image_handling=1
"""


def texture(source, folder, name, kind):
    """One texture of the avatar as the file `name` of the model."""
    image = Image.open(source)
    size = 1024 if name.startswith("opacity") else SIZE[kind]
    if kind == "surface":  # specular map -> glTF's occlusion, roughness, metallic
        shine = np.asarray(image.convert("L").resize((size, size), Image.LANCZOS), np.float32) / 255.0
        rough = np.clip(0.92 - 0.75 * np.sqrt(shine), 0.3, 0.95)
        out = np.stack([np.ones_like(rough), rough, np.zeros_like(rough)], -1)
        image = Image.fromarray((out * 255 + 0.5).astype(np.uint8))
    else:
        image = image.convert("RGBA" if name.startswith("opacity") else "RGB")
        if max(image.size) > size:
            image = image.resize((size, size), Image.LANCZOS)
    path = os.path.join(folder, name)
    image.save(path, quality=84, method=6, use_sharp_yuv=True)
    with open(path + ".import", "w", newline="\n") as f:
        f.write(TEXTURE_IMPORT % (res(path), 1 if kind == "normal" else 0, 0))


def res(path):
    return "res://models/" + os.path.relpath(path, MODELS).replace(os.sep, "/")


def mesh_arrays(o, rig):
    """Per material: positions, normals, uvs, joints, weights, indices (in the bind pose, glTF axes)."""
    m = o.data
    m.calc_loop_triangles()
    to_world = np.array(o.matrix_world)
    co = np.empty(len(m.vertices) * 3)
    m.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3) @ to_world[:3, :3].T + to_world[:3, 3]
    turn = to_world[:3, :3] / np.linalg.norm(to_world[:3, :3], axis=0)
    normals = np.empty(len(m.loops) * 3)
    m.corner_normals.foreach_get("vector", normals)
    normals = normals.reshape(-1, 3) @ turn.T
    uv = np.empty(len(m.loops) * 2)
    m.uv_layers[0].data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2)
    uv[:, 1] = 1.0 - uv[:, 1]
    co, normals = (np.stack([a[:, 0], a[:, 2], -a[:, 1]], 1) for a in (co, normals))
    prefix = o.vertex_groups[0].name.split()[0]
    bone = {g.index: rig.index[g.name.replace(prefix, HIPS, 1)] for g in o.vertex_groups}
    joints, weights = np.zeros((len(co), 4), np.uint8), np.zeros((len(co), 4))
    for v in m.vertices:
        groups = sorted(((g.weight, bone[g.group]) for g in v.groups), reverse=True)[:4]
        for k, (w, b) in enumerate(groups):
            joints[v.index, k], weights[v.index, k] = b, w
    weights /= weights.sum(1, keepdims=True)
    out = {}
    loops = np.array([t.loops[:] for t in m.loop_triangles])
    vertex = np.empty(len(m.loops), int)
    m.loops.foreach_get("vertex_index", vertex)
    material = np.array([t.material_index for t in m.loop_triangles])
    for slot, mat in enumerate(m.materials):
        corners = loops[material == slot].reshape(-1)
        if len(corners) == 0:
            continue
        key = np.concatenate([vertex[corners, None], np.round(uv[corners] * 1e5), np.round(normals[corners] * 1e3)], 1)
        _, first, index = np.unique(key, axis=0, return_index=True, return_inverse=True)
        c = corners[first]
        out[mat] = (co[vertex[c]], normals[c], uv[c], joints[vertex[c]], weights[vertex[c]], index.reshape(-1))
    return out


def make(library, name, avatar):
    source = os.path.join(library, "Assets", "Avatars", avatar)
    folder = os.path.join(MODELS, name)
    os.makedirs(folder, exist_ok=True)
    armature = import_fbx(next(f for f in glob.glob(source + "/Export/*.fbx") if "facial" not in f))
    rig = read_rig(armature)
    mesh = next(o for o in bpy.data.objects if o.type == "MESH")
    glb = Glb()
    skin = glb.skeleton(rig)
    primitives = []
    height = 0.0
    for mat, (co, normals, uv, joints, weights, index) in mesh_arrays(mesh, rig).items():
        height = max(height, co[:, 1].max())
        part = mat.name.split("_", 1)[1]
        maps = {}
        for node in mat.node_tree.nodes:
            if node.type == "TEX_IMAGE" and node.image:
                file = os.path.join(source, "Textures", os.path.basename(node.image.filepath.replace("\\", "/")))
                kind = next((k for k in ("normal", "specular") if k in os.path.basename(file)), "color")
                if os.path.exists(file):
                    maps[kind] = file
        clear = part == "opacity"
        entry = {"name": part, "pbrMetallicRoughness": {"metallicFactor": 0.0, "roughnessFactor": 0.75}}

        def use(kind):
            file = "%s_%s.webp" % (part, {"specular": "surface"}.get(kind, kind))
            texture(maps[kind], folder, file, {"specular": "surface"}.get(kind, kind))
            return {"index": glb.add("textures", {"source": glb.add("images", {"uri": file})})}

        entry["pbrMetallicRoughness"]["baseColorTexture"] = use("color")
        if "normal" in maps:
            entry["normalTexture"] = use("normal")
        if "specular" in maps:
            entry["pbrMetallicRoughness"]["roughnessFactor"] = 1.0
            entry["pbrMetallicRoughness"]["metallicRoughnessTexture"] = use("specular")
        if clear:
            entry.update(alphaMode="MASK", alphaCutoff=0.45, doubleSided=True)
        w = np.round(weights * 255).astype(int)
        w[:, 0] += 255 - w.sum(1)
        primitives.append({"material": glb.add("materials", entry), "indices": glb.accessor(index.astype(np.uint32), "SCALAR", 34963),
                           "attributes": {"POSITION": glb.accessor(co.astype(np.float32), "VEC3", 34962),
                                          "NORMAL": glb.accessor(normals.astype(np.float32), "VEC3", 34962),
                                          "TEXCOORD_0": glb.accessor(uv.astype(np.float32), "VEC2", 34962),
                                          "JOINTS_0": glb.accessor(joints, "VEC4", 34962),
                                          "WEIGHTS_0": glb.accessor(w.astype(np.uint8), "VEC4", 34962, True)}})
    body = glb.add("meshes", {"name": "Body", "primitives": primitives})
    glb.json["scenes"][0]["nodes"].append(glb.add("nodes", {"name": "Body", "mesh": body, "skin": skin}))
    path = os.path.join(folder, name + ".glb")
    glb.write(path)
    with open(path + ".import", "w", newline="\n") as f:
        f.write(SCENE_IMPORT % (res(path), "false", "true", "res://models/people/person_import.gd"))
    hips = float(rig.world()[0][0, 1, 1])
    with open(os.path.join(folder, "model.yaml"), "w", newline="\n") as f:
        f.write("""irisModel: 1
description: "%s"
author: "Microsoft Rocketbox avatar library (%s)"
license: "MIT (see ../CREDITS.md)"
file: %s.glb
person:
  height: %.3f    # m, standing
  hips: %.3f      # m, height of the hips: scales the movements
  female: %s
""" % (name.rsplit("_", 1)[0].replace("_", " ").capitalize(), avatar, name, height, hips,
            "true" if any(name.startswith(x) or x in name for x in FEMALE) else "false"))
    size = sum(os.path.getsize(os.path.join(folder, x)) for x in os.listdir(folder))
    print("%s: %.2f m, %d triangles, %.1f MB" % (name, height, sum(glb.json["accessors"][p["indices"]]["count"] for p in primitives) // 3, size / 1e6))


if __name__ == "__main__":
    people = json.load(open(os.path.join(HERE, "people.json")))
    for person in sys.argv[2:] or people:
        make(sys.argv[1], person, people[person])
