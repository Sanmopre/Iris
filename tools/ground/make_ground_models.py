"""Makes the boulders, stones, ledges, bushes and twigs of project/addons/iris_world/ground/models from the scans of Poly Haven
(CC0). Needs Python with bpy (Blender 5.3), numpy, scipy and pillow, and the network once:

    python tools/ground/make_ground_models.py [cache folder]

  rocks.glb        meshes <name>_0 (close) and _1 (from about 40 m on), foot at the origin, z up in Blender, y up in the file
  plants.glb       bushes and twigs, close; far away they are pictures on crossed cards
  <scan>_c.webp    colour of a scan (rocks: divided by its mean, as the ground's: the place gives the tint), alpha of leaves
  <scan>_n.webp    normal map (OpenGL) of the rocks
  cards.webp       4 x 2 pictures of the plants from the side, 512 pixels each (CARDS), colour and alpha
"""
import json
import math
import sys
import urllib.request
from pathlib import Path

import bpy
import bmesh  # (is there once bpy is)
import numpy as np
from mathutils import Vector
from PIL import Image, ImageFilter
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

OUT = Path(__file__).resolve().parents[2] / "project/addons/iris_world/ground/models"
# name: scan, objects (None: all joined), triangles of the two levels, share of the height that is buried
ROCKS = {
    "boulder_a": ("namaqualand_boulder_03", None, (3000, 300), 0.18),
    "boulder_b": ("namaqualand_boulder_04", None, (3000, 300), 0.15),
    "boulder_c": ("boulder_01", None, (3000, 300), 0.2),
    "stone_a": ("namaqualand_rocks_01", "namaqualand_rocks_02_a", (200, 36), 0.25),
    "stone_d": ("namaqualand_rocks_01", "namaqualand_rocks_02_d", (200, 36), 0.2),
    "ledge_a": ("namaqualand_cliff_01", None, (6500, 700), 0.1),
    "ledge_c": ("rock_face_01", None, (4500, 600), 0.08),
}
# name: scan, object, triangles
PLANTS = {
    "bush_a": ("searsia_lucida", "searsia_lucida_d_LOD0", 16000),
    "bush_b": ("searsia_lucida", "searsia_lucida_f_LOD0", 7300),
    "scrub_a": ("wild_rooibos_bush", "wild_rooibos_bush_b", 6300),
    "weed_a": ("weed_plant_02", "weed_plant_02_a_LOD0", 900),
    "fern_a": ("fern_02", "fern_02_b", 1200),
    "twig_a": ("dry_branches_medium_01", "dry_branches_medium_01_a", 400),
}
# The pictures: scan, object
CARDS = [("searsia_lucida", "searsia_lucida_d_LOD0"), ("searsia_lucida", "searsia_lucida_f_LOD0"),
         ("wild_rooibos_bush", "wild_rooibos_bush_b"), ("shrub_03", "shrub_03_a"),
         ("grass_medium_02", "grass_medium_02_d"), ("grass_medium_02", "grass_medium_02_e"),
         ("fern_02", "fern_02_b"), ("weed_plant_02", "weed_plant_02_a_LOD0")]
# The scan of the grass has a picture of it in summer
DRY = "grass_medium_02"


def get(url: str) -> bytes:
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "texture-fetch/1.0"}), timeout=200) as r:
        return r.read()


def scan(cache: Path, name: str) -> Path:
    folder = cache / name
    file = folder / f"{name}.gltf"
    if not file.exists():
        gltf = json.loads(get(f"https://api.polyhaven.com/files/{name}"))["gltf"]["1k"]["gltf"]
        for path, url in [(p, i["url"]) for p, i in gltf["include"].items()] + [(file.name, gltf["url"])]:
            (folder / path).parent.mkdir(parents=True, exist_ok=True)
            (folder / path).write_bytes(get(url))
    return file


def leaves(cache: Path, name: str):
    """Colour and alpha of a scan with leaves as one picture (its glTF leaves the alpha out), or None for one without."""
    file = cache / name / "with_alpha.png"
    if not file.exists():
        maps = json.loads(get(f"https://api.polyhaven.com/files/{name}"))
        if "Alpha" not in maps:
            return None
        for kind, key in (("alpha", "Alpha"), ("colour", "dry_diff" if name == DRY else "Diffuse")):
            (cache / name / f"{kind}.png").write_bytes(get(maps[key]["1k"]["png"]["url"]))
        alpha = np.asarray(Image.open(cache / name / "alpha.png").convert("L"), dtype=np.float32) / 255
        colour = np.asarray(Image.open(cache / name / "colour.png").convert("RGB").resize(alpha.shape[::-1]), dtype=np.float32) / 255
        Image.fromarray(np.round(np.clip(spread(colour, alpha), 0, 1) * 255).astype(np.uint8), "RGBA").save(file)
    return file


def spread(rgb, alpha):
    """The colour goes on under the empty pixels, or edges turn black in the mipmaps."""
    known = (alpha > 0.6).astype(np.float32)[..., None]
    full = rgb * known
    for r in (2, 4, 8, 16, 32, 64, 256):
        blur = lambda x: np.asarray(Image.fromarray(np.round(np.clip(x, 0, 1) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(r)), dtype=np.float32) / 255
        k = blur(known[..., 0])[..., None]
        f = np.dstack([blur(full[..., i]) for i in range(3)])
        full = np.where((known < 0.5) & (k > 0.05), f / np.maximum(k, 1e-4), full)
        known = np.where(k > 0.05, 1, known).astype(np.float32)
    return np.dstack([full, alpha])


def load(cache: Path, name: str):
    """The scan's objects by name, with their transforms applied; those of other scans stay in the scene."""
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(scan(cache, name)))
    new = [o for o in bpy.data.objects if o not in before and o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in new:
        o.select_set(True)
        bpy.context.view_layer.objects.active = o
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    file = leaves(cache, name)
    for m in {m for o in new for m in o.data.materials} if file else ():
        t = m.node_tree
        bsdf = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = bpy.data.images.load(str(file), check_existing=True)
        n.image.alpha_mode = "CHANNEL_PACKED"
        t.links.new(n.outputs[0], bsdf.inputs["Base Color"])
        t.links.new(n.outputs[1], bsdf.inputs["Alpha"])
    return {o.name.split(".")[0]: o for o in new}


def reduced(source, name: str, triangles: int):
    o = source.copy()
    o.data = source.data.copy()
    o.name = o.data.name = name
    bpy.context.scene.collection.objects.link(o)
    bpy.context.view_layer.objects.active = o
    if name.startswith(("boulder", "stone", "ledge")):       # glTF cuts a mesh along its seams, and a cut mesh cannot be made simpler
        o.modifiers.new("w", "WELD").merge_threshold = 1e-4
    o.modifiers.new("t", "TRIANGULATE")
    bpy.context.view_layer.update()
    count = len(o.evaluated_get(bpy.context.evaluated_depsgraph_get()).data.polygons)
    if count > triangles:
        o.modifiers.new("d", "DECIMATE").ratio = triangles / count
    bpy.ops.object.select_all(action="DESELECT")
    o.select_set(True)
    bpy.ops.object.convert(target="MESH")
    return bpy.context.view_layer.objects.active


def thinned(o, triangles: int):
    """Fewer but larger leaves: a bush that is only made simpler tears its leaves apart."""
    mesh = o.data
    many = len(mesh.polygons)
    if many <= triangles * 1.3:
        return o
    edges = np.empty(len(mesh.edges) * 2, dtype=np.int64)
    mesh.edges.foreach_get("vertices", edges)
    edges = edges.reshape(-1, 2)
    n = len(mesh.vertices)
    count, part = connected_components(coo_matrix((np.ones(len(edges)), (edges[:, 0], edges[:, 1])), shape=(n, n)), directed=False)
    size = np.bincount(part, minlength=count)
    small = size <= np.percentile(size, 90) * 1.5        # (stems are few and have many vertices)
    keep = max(triangles / many, 0.12) ** 0.6            # the rest is left to the modifier
    stays = ~small | (np.random.default_rng(4).random(count) < keep)
    at = np.empty(n * 3)
    mesh.vertices.foreach_get("co", at)
    at = at.reshape(-1, 3)
    middle = np.stack([np.bincount(part, at[:, i], count) for i in range(3)], 1) / size[:, None]
    grown = middle[part] + (at - middle[part]) * np.where(small, keep ** -0.45, 1.0)[part][:, None]
    mesh.vertices.foreach_set("co", grown.ravel())
    b = bmesh.new()
    b.from_mesh(mesh)
    b.verts.ensure_lookup_table()
    bmesh.ops.delete(b, geom=[b.verts[int(i)] for i in np.nonzero(~stays[part])[0]], context="VERTS")
    b.to_mesh(mesh)
    b.free()
    return o


def to_foot(o, buried=0.0):
    pts = np.empty(len(o.data.vertices) * 3)
    o.data.vertices.foreach_get("co", pts)
    pts = pts.reshape(-1, 3)
    low, high = pts.min(0), pts.max(0)
    o.data.transform(__import__("mathutils").Matrix.Translation((-(low[0] + high[0]) / 2, -(low[1] + high[1]) / 2, -low[2] - buried * (high[2] - low[2]))))
    return high - low


def picture(material, kind: str):
    """The image behind the colour, the alpha or the normal of a material."""
    bsdf = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    socket = bsdf.inputs[{"colour": "Base Color", "alpha": "Alpha", "normal": "Normal"}[kind]]
    todo = [l.from_node for l in socket.links]
    while todo:
        n = todo.pop(0)
        if n.type == "TEX_IMAGE":
            return bpy.path.abspath(n.image.filepath)
        todo += [l.from_node for i in n.inputs for l in i.links]
    return None


def to_linear(c):
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def to_srgb(c):
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-6) ** (1 / 2.4) - 0.055)


def save_rock_pictures(material, name: str):
    c = to_linear(np.asarray(Image.open(picture(material, "colour")).convert("RGB"), dtype=np.float32) / 255)
    used = c.sum(2) > 0.02                                    # (around the pieces of the scan it is black)
    c = c / c[used].mean(0)
    light = c @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32)
    c = light[..., None] * 0.55 + c * 0.45                    # orange stone: only a part of its hue
    Image.fromarray(np.round(np.clip(to_srgb(np.clip(c * 0.2140, 0, 1)), 0, 1) * 255).astype(np.uint8)).save(OUT / f"{name}_c.webp", quality=84)
    Image.open(picture(material, "normal")).convert("RGB").save(OUT / f"{name}_n.webp", quality=84)


def card(objects, target: Path):
    """An orthographic picture of an object from the side: its colour without light."""
    s = bpy.context.scene
    for o in bpy.data.objects:
        o.hide_render = o not in objects
    o = objects[0]
    size = to_foot(o)
    wide = max(size[0], size[2]) * 1.02
    for m in o.data.materials:
        t = m.node_tree
        bsdf = next((n for n in t.nodes if n.type == "BSDF_PRINCIPLED"), None)
        out = next(n for n in t.nodes if n.type == "OUTPUT_MATERIAL")
        if bsdf is None or bsdf.name == "done":
            continue
        bsdf.name = "done"
        e, clear, mix = t.nodes.new("ShaderNodeEmission"), t.nodes.new("ShaderNodeBsdfTransparent"), t.nodes.new("ShaderNodeMixShader")
        if bsdf.inputs["Base Color"].links:
            t.links.new(bsdf.inputs["Base Color"].links[0].from_socket, e.inputs[0])
        mix.inputs[0].default_value = 1
        if bsdf.inputs["Alpha"].links:
            t.links.new(bsdf.inputs["Alpha"].links[0].from_socket, mix.inputs[0])
        t.links.new(clear.outputs[0], mix.inputs[1])
        t.links.new(e.outputs[0], mix.inputs[2])
        t.links.new(mix.outputs[0], out.inputs[0])
    cam = s.camera or bpy.data.objects.new("cam", bpy.data.cameras.new("cam"))
    if s.camera is None:
        s.collection.objects.link(cam)
        s.camera = cam
    cam.hide_render = False
    cam.data.type, cam.data.ortho_scale = "ORTHO", wide
    cam.location = (0, -20, wide / 2 - 0.005 * wide)
    cam.rotation_euler = (math.pi / 2, 0, 0)
    s.render.engine, s.cycles.samples, s.cycles.device = "CYCLES", 32, "CPU"
    s.cycles.transparent_max_bounces = 64
    s.render.film_transparent = True
    s.view_settings.view_transform = "Standard"
    s.render.resolution_x = s.render.resolution_y = 512
    s.render.filepath = str(target)
    bpy.ops.render.render(write_still=True)
    a = np.asarray(Image.open(target).convert("RGBA"), dtype=np.float32) / 255
    return spread(a[..., :3], a[..., 3]), wide


def export(objects, file: str):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objects:
        o.select_set(True)
    bpy.ops.export_scene.gltf(filepath=str(OUT / file), use_selection=True, export_materials="PLACEHOLDER", export_tangents=True,
                              export_animations=False, export_yup=True)


def main():
    cache = Path(sys.argv[1] if len(sys.argv) > 1 else "ground_scans")
    OUT.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scans, about = {}, {}
    for name in {s for s, *_ in [*ROCKS.values(), *PLANTS.values(), *CARDS]}:
        scans[name] = load(cache, name)

    made = []
    for name, (which, part, triangles, buried) in ROCKS.items():
        source = scans[which][part] if part else list(scans[which].values())[0]
        for level, count in enumerate(triangles):
            o = reduced(source, f"{name}_{level}", count)
            size = to_foot(o, buried)
            made.append(o)
        about[name] = {"picture": which, "size": [round(float(x), 3) for x in (size[0], size[2], size[1])]}
        if not (OUT / f"{which}_c.webp").exists():
            save_rock_pictures(source.data.materials[0], which)
    export(made, "rocks.glb")

    made = []
    for name, (which, part, triangles) in PLANTS.items():
        o = reduced(thinned(reduced(scans[which][part], "whole", 10 ** 9), triangles), name, triangles)
        size = to_foot(o)
        for polygon in o.data.polygons:                      # leaves, twigs and bark share the picture: one surface
            polygon.material_index = 0
        while len(o.data.materials) > 1:
            o.data.materials.pop()
        made.append(o)
        about[name] = {"picture": which, "size": [round(float(x), 3) for x in (size[0], size[2], size[1])]}
        if not (OUT / f"{which}_c.webp").exists():
            Image.open(picture(o.data.materials[0], "colour")).save(OUT / f"{which}_c.webp", quality=84, exact=True)
    export(made, "plants.glb")

    sheet = np.zeros((1024, 2048, 4), dtype=np.float32)
    about["cards"] = []
    for i, (which, part) in enumerate(CARDS):
        pixels, wide = card([reduced(scans[which][part], f"card_{i}", 10 ** 9)], cache / f"card_{i}.png")
        sheet[i // 4 * 512:i // 4 * 512 + 512, i % 4 * 512:i % 4 * 512 + 512] = pixels
        about["cards"].append(round(float(wide), 3))
    Image.fromarray(np.round(np.clip(sheet, 0, 1) * 255).astype(np.uint8), "RGBA").save(OUT / "cards.webp", quality=88, exact=True)
    (OUT / "models.json").write_text(json.dumps(about, indent=1) + "\n")


if __name__ == "__main__":
    main()
