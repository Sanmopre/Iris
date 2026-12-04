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

Options for A/B tests: `noshadow`, `nossao`, `nossil`, `noglow`, `noclouds`, `noocean`, `nofsr`, `nophysics`, `sse=<n>`, `treerange=<m>`. With `shots=<dir>`, it saves a screenshot per scenario, for checking the visual quality.

## Results (1920x1061, RTX 2080 Ti)

Frame time in ms (fps):

| scenario | before | now | notes |
|---|---|---|---|
| start | 19.6 (51) | 12.8 (78) | GPU 18.2 → 11.7 ms |
| town | 19.0 (53) | 13.3 (75) | |
| coast | 7.5 (133) | 6.7 (149) | |
| fly | 23.0, p99 34 | 15.2 (66), p99 24 | main-thread loading 6.1 → 0.5 ms/frame |
| spin | 25.2, max 110 | 13.7–20.9, p99 30–80 | see "Remaining" |

"Before" is after fixing the benchmark's camera placement (GeoCamera only moves the floating origin through `apply_now()` / `move_local()`).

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

## Remaining (plan)

1. **Load hitches (spin p99 / max).** Turning fast toward an area that is not loaded creates many tiles on the main thread. The main-thread limit is already 5 ms per frame (`mainThreadLoadingTimeLimit`; the constant is named `LOADING_LIMIT_SECONDS`, but the unit is ms). A single big terrain tile still costs tens of ms, mostly building its concave collision shape (BVH).
   - Next step: build the shape off the main thread, if the physics backend allows it.
   - Or only give collision to the tiles near the camera (HAT/HOT needs the terrain under the aircraft, not at 30 km).
   - Tried and rejected: a per-frame budget that splits the collision shapes into chunks. p99 got worse, and the colliders fell hundreds of tiles behind the view, which broke HAT/HOT.
2. **Shadows (~5 ms GPU at `start`).**
   - Tune the directional shadow: max distance, cascade splits, and blend splits off.
   - Stop far tiles from casting shadows: buildings beyond the last cascade, tree billboards in the far level.
   - Expect a visible but small change in distant shading; compare screenshots before deciding.
3. **Trees, level 11–13 billboards.** They are still drawn double-wound: 3 quads × 2 windings. A single-sided card that faces the camera in the vertex shader would halve their triangles. It needs a shader change, and correct normals for the lighting.
4. **SSIL / SSAO / volumetric clouds.** These are quality settings with a fixed cost. Measure them with `nossil`, `nossao` and `noclouds` before touching them; they are the "high quality" look.

## Visual quality notes

- No visual quality was given up in the work above. The far trees keep the horizon forest; screenshots before and after match.
- A hard tree distance cutoff would gain ~2 ms more, but removes the horizon forest. Not done.
- Roads and furniture are now *more* complete than before: they were missing because of the tile layout.
