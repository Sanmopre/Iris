# Roadmap

The architecture and the phases are in [Iris_IG_Architecture_and_Roadmap.pdf](../Iris_IG_Architecture_and_Roadmap.pdf)
(built by `docs/src/make_roadmap_pdf.py`). Next steps, in order:

1. **Release 0.1.0**: logs to file, warnings for ignored configuration values, licences and attributions, a run
   on a clean Windows PC and a Linux desktop (done: the configuration check, installers, crash reports, the versioned
   Sen interface and its ICD).
2. **IG control over Sen**: IG modes and status (to agree with the hosts), commit-time dead reckoning, MSL heights in
   requests (done: time of day from `ig_interface.CelestialSphere`).
3. **Scale**: an entity-count benchmark, dead reckoning in C++, compressed textures on the GPU, a performance budget
   checked per release.
4. **What the trainee sees**: external models for the common entity types, entity state (damage, lights,
   afterburner, attached parts), ground clamping, the weather of a single place (done: weather from NETN-METOC,
   visibility, cloud layers, night lighting).
5. Later: terrain queries independent of the views, model hot parts in IR, KLV video metadata, weapon fire effects,
   multi-channel (sync, warping, blending), hardening and delivery.

Done recently (0.0.8): [debug mode](../features/debug-panel.md) with all operator UI off by default, the physical
thermal IR camera ([Sensors](../features/sensors.md)), [host views](../features/views.md) with gimbals and sensors,
persistent HAT/HOT requests, [line of sight](../features/terrain-queries.md), and both drawn in debug mode. Before
that: external models with articulated parts, effects and explosions, the orbit camera, the EO camera
simulation, and live video streaming.

Open decisions: IG control and status in the shared `ig_interface` or an Iris-only package; Windows first or Linux
too for the first release. Models need a licence that allows the intended use; Iris never bundles them.

## Known gaps

| Area | Gap |
|---|---|
| Sen | Munition fire events not shown; entity extension offsets tracked but not applied; no IG modes or status, no time of day from the host |
| Terrain queries | Answered from the tiles the views loaded (nothing where no view looks); trees and particles not hit by line of sight; entities hit as boxes |
| Sensors | Model hot parts in IR (signatures by class only), NVG halos, radar |
| Models | Attached parts, damage states (beyond effects), lights, model thermal signatures, LODs, skins |
| Configuration | Some quality levels not applied (`overallQuality`, `reflectionQuality`, `visualEffectQuality`, `foliageQuality`, `shadingQuality`); every super-resolution method maps to FSR 2 |
| Streaming | No audio; no KLV metadata (per-frame metadata goes as SEI); zero-copy GPU encoding not done |
