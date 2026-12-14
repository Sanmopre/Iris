# Roadmap

The architecture and the phases are in [Iris_IG_Architecture_and_Roadmap.pdf](../Iris_IG_Architecture_and_Roadmap.pdf)
(built by `docs/src/make_roadmap_pdf.py`). Next steps, in order:

1. **Release 0.1.0**: logs to file, the operator UI (debug panel, Esc quit) off by default in releases, licences and
   attributions, a run on a clean Windows PC and a Linux desktop.
2. **IG control over Sen**: commit-time dead reckoning, line of sight on the `RequestManager`, time of day from
   `ig_interface.CelestialSphere`, IG modes and status (to agree with the hosts).
3. **What the trainee sees**: external models for the common entity types, entity state (damage, lights, attached
   parts), ground clamping, weather from NETN-METOC, a performance budget checked per release.
4. Later: terrain queries independent of the views, weapon effects and lighting, multi-channel (sync, warping,
   blending), more sensors, hardening and delivery.

Done recently: external models with articulated parts, effects and explosions, road traffic, the orbit camera, the
EO camera simulation, and live video streaming of the window, the free camera and every view.

Open decisions: IG control and status in the shared `ig_interface` or an Iris-only package; the operator UI in
production. Models need a licence that allows the intended use; Iris never bundles them.

## Known gaps

| Area | Gap |
|---|---|
| Sen | Line of sight not implemented; munition fire events not shown; entity extensions tracked but not applied |
| Models | Attached parts, damage states (beyond effects), lights, model thermal signatures, LODs, skins |
| Configuration | Some quality levels not applied (`overallQuality`, `reflectionQuality`, `visualEffectQuality`, `foliageQuality`, `shadingQuality`); every super-resolution method maps to FSR 2 |
| Streaming | No audio; no KLV metadata (per-frame metadata goes as SEI); zero-copy GPU encoding not done |
