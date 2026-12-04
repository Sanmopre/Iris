# Performance

Goal: a reliable 60 fps minimum at 1080p (RTX 2080 Ti class GPU) without lowering the visual quality.

## Measuring

`project/tests/bench.gd` is a windowed benchmark (vsync off) over fixed camera positions:

```
godot --path project -s res://tests/bench.gd --resolution 1920x1080 -- [scenarios] [options] [shots=<dir>]
```

| scenario | what |
|---|---|
| `start` | the start view: 380 m over Huelva, the whole area to the horizon |
| `town` | 180 m over the town |
| `coast` | 62 m over the Punta Umbria beach, looking at the sea |
| `fly` | 20 s at 120 m/s, 350 m over the town (tiles load while recording) |
| `spin` | 10 s turning at 72 deg/s over the town |

It prints, per scenario: the frame time (avg / p50 / p95 / p99 / max), fps, GPU time, render-thread CPU time, the time of all `_process` (`scr`, the tileset update included), draw calls (of them shadow), primitives, and the tileset's own work (view update, main-thread tile loading, node updates).

Options for A/B tests: `noshadow`, `nossao`, `nossil`, `noglow`, `noclouds`, `noocean`, `nofsr`, `nophysics`, `notreeshadow`, `shadowfilter=<0-5>`, `shadowdist=<m>`, `sse=<n>`, `treerange=<m>`, `url=<tileset.json>`, `utc=<time>`; `worst` also lists the slowest frames with their breakdown. With `shots=<dir>`, it saves a screenshot per scenario, for checking the visual quality.

## Results (1920x1061, RTX 2080 Ti)

Frame time in ms (fps). The benchmark fixes the sun at 14:00 UTC: the sun follows the clock, and a lower sun means
longer shadows and more shadow casters, so runs at different hours do not compare otherwise.

| scenario | first measurement | round 1 | now | notes |
|---|---|---|---|---|
| start | 19.6 (51) | 12.8 (78) | **11.7 (85)**, p99 12.8 | GPU 18.2 → 10.6 ms |
| town | 19.0 (53) | 13.3 (75) | **11.8 (85)**, p99 16.8 | |
| coast | 7.5 (133) | 6.7 (149) | **6.6 (151)** | |
| fly | 23.0, p99 34 | 15.2, p99 24, max 30–120 | **12.3 (81), p99 17.7, max 23** | |
| spin | 25.2, max 110 | 14–21, p99 30–80, max 100–180 | **11.1 (90), p99 15.1, max 20** | cold start: max 17–24 |

The first measurement was taken after fixing the benchmark's camera placement (GeoCamera only moves the floating
origin through `apply_now()` / `move_local()`).

## What was done

### Trees: far level (spain-tiler, biggest win: ~7 ms of GPU)

The view from 380 m drew 562k tree billboards, 98 % of them beyond 4 km and ~300k at 16–32 km. The coarsest tree level (11) had no distance limit: the root's geometric error only limits the distance from the area, and the camera is inside it.

Cutting the trees off at 8–12 km would have been cheap, but it visibly removes the green forest on the horizon, so I rejected it.

Instead, each level-11 tile now has a parent "far" tile (`trees/far/{z}/{x}/{y}.glb`, geometric error 270, so it refines within ~12 km). It holds 1/64 of the trees, grown so the forest keeps the same cover (count × size²). At that distance a tree is a pixel or two, so the cover is what shows.

The horizon looks the same in screenshots, and the GPU time at `start` drops from 18.2 to 11.7 ms. Options: `--far-share` (0 turns it off) and `--far-error`.

### Roads, furniture and water: balanced spatial tree (spain-tiler)

These layers had all their tiles as direct children of the root. cesium-native then refines the root to hundreds of children every frame, and its loading-descendant limit hid many of them.

The new `regroup` command, and the layers' own builds, place them under a balanced quadtree. A group gets a geometric error just above its children's (×1.001), so it is a "hole" that cesium-native culls by distance. It must not equal the parent's error: then it would be a placeholder, refined unconditionally.

**Visual change:** roads and furniture now load where they should; before, many were missing.

### Shadows: flat roads cast none (spain-tiler + extension)

A material can carry `extras.cast_shadows`. Water defaults to no shadows. The extension sets the tile's `cast_shadows` from it. Road tiles without bridges cast none, since they lie on the terrain.

### Extension (Godot-Digital-Twin)

- **Tile updates:** only tiles new to the render list go through `render_tile_as_node`, not every rendered tile every frame. The node-update time fell from 2.5 to 0.15 ms.
- **Collision faces:** the triangles for a tile's collision shape are built on the load worker. The main thread no longer reads the mesh back from the RenderingServer (`Mesh::get_faces`).

### Round 2: load hitches

`bench.gd -- spin worst` lists the slowest frames with where their time went (tile meshes, multimeshes, collision,
the slowest single tile, node updates, scripts). They were:

- **Collision shapes (the big one).** A terrain tile's concave collision shape costs ~130 ms per 180k triangles to
  build (its BVH), on the main thread. Godot Physics builds it again when the body enters the world; Jolt builds it
  only then, but takes as long. HatHotService also set `backface_collision` on every new shape, which rebuilds it a
  third time. Physics was only used for HAT/HOT rays and the ocean's coastline probes, so the tiles no longer get
  colliders: `Cesium3DTileset.build_ray_data` builds each tile's triangles and a BVH on the load worker, and
  `Cesium3DTileset.raycast(from, to, exclude)` queries the tiles shown now (0.026 ms a ray over ~1000 tiles).
  HatHotService and the ShoreField use it (physics stays as a fallback for other colliders);
  test_hat_hot_tiles checks that it gives the same hits as the physics shapes (64/64 rays, within 2 mm).
  `create_physics_meshes` is off in Iris.
- **Sea tiles read back from the GPU.** The ShoreField took each sea tile's triangles with `Mesh.get_faces()`, a
  RenderingServer readback: 10–40 ms per tile. It now takes them from the ray data (`Cesium3DTile.get_ray_faces()`).
- **MultiMesh setup order.** `MultiMesh.mesh` set after the instances costs ~0.7 ms per multimesh (7 per tree tile:
  ~14 ms); set before them, ~0.07 ms. The custom AABB is also set before the buffer, so the buffer is not scanned.

### Round 2: shadows

Shadows cost ~2.5–3 ms of GPU at `start` / `town`. Measured with `notreeshadow`, `shadowfilter=<n>`,
`shadowdist=<m>`:

| change | GPU start / town (ms) | |
|---|---|---|
| (before) | 12.5 / 12.8 | |
| no tree shadows at all | 11.1 / 11.1 | trees were 1/3 of the shadow draws and most of the shadow triangles |
| soft shadow filter Ultra → High | 12.1 / 11.9 | small gain, slightly coarser penumbras: not done |
| shadow distance 6 → 3 km | 11.2 / 11.9 | shadows end visibly nearer: not done |

Done: the billboard levels 13 and below (2 km and beyond) and the far level no longer cast shadows
(spain-tiler `--shadow-min-level`, default 14, via `extras.cast_shadows`; the extension now applies it to the tree
batches too). A tree's shadow there is a few shadow-map texels. GPU 12.5 → 10.6 ms at `start`, 12.8 → 10.6 at
`town`; screenshots before and after look the same.

## Remaining (plan)

1. **Town p99 (16.8 ms).** GPU-bound frames while looking over the dense town; the next GPU items are SSIL / SSAO /
   volumetric clouds (measure with `nossil`, `nossao`, `noclouds` before touching the "high quality" look).
2. **Tree billboards drawn double-wound** (3 quads × 2 windings). A single-sided card turned to the camera in the
   vertex shader would halve their triangles; it needs a shader change and correct normals for the lighting.
3. **Soft shadow filter Ultra → High** saves ~0.5 ms; compare screenshots of near shadows before deciding.

## Visual quality notes

- No visual quality was given up in the work above. The far trees keep the horizon forest; screenshots before and after match.
- A hard tree distance cutoff would gain ~2 ms more, but removes the horizon forest. Not done.
- Roads and furniture are now *more* complete than before: they were missing because of the tile layout.
