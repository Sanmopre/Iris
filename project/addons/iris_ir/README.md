# iris_ir: physical thermal infrared cameras for Godot

A self-contained module: an `IRSensor` node turns any `Camera3D` into an LWIR (8–12 µm) or MWIR (3–5 µm)
camera. The image is computed from physics rather than painted:

- what each surface is made of comes from the scene (3D Tiles material ids, a land-cover class map);
- its temperature comes from a heat-conduction model of the day: sun, shade, air, sky, wind, evaporation;
- the radiance it sends to the camera, in band, includes the reflected sky and the sun's glint;
- the air between attenuates it and adds its own radiance;
- a real sensor then forms the image: optics, detector, AGC and palette.

Iris uses it through `scripts/iris/iris_ir.gd` (IrisIr). The module does not depend on Iris; it
needs `iris_sensor` (`SensorCamera`, `SensorEffect`: what it shares with the EO camera).

## Use

```gdscript
var ir := IRSensor.new()
ir.camera = $Camera3D
add_child(ir)
ir.load_profile("mwir_cooled_640")   # profiles/*.json, or a path
ir.enable()                          # disable() restores the camera
```

The first sensor enabled creates the shared `IRScene` under the root.

## Files

| File | What it does |
|---|---|
| `ir_materials.gd` (IRMaterials) | Surface materials. For each: emissivity in LWIR and MWIR, solar albedo and transmittance, conductivity, density, heat capacity, layer thickness, backing (ground, indoor, air, water, body), evaporation, roughness. The built-in table is overridden by the tileset's `materials.json` and `landcover_classes.json`. |
| `ir_environment.gd` (IREnvironment) | Place, time and weather. Solar position (NOAA); clear-sky direct and diffuse irradiance with cloud attenuation; Parton–Logan diurnal air temperature; Magnus humidity; Brutsaert/Bolz long-wave sky radiation; an Iberian climatology for anything the host leaves unset. |
| `ir_thermal_model.gd` (IRThermalModel) | 1D implicit heat conduction, 10 nodes per column. One column per material × 17 orientations × sun or shade. Linearised surface energy balance: short-wave, long-wave, convection, latent heat, dew, rain. Spins up 36 h on a worker thread (~0.5 s), then advances in real time. |
| `ir_band.gd` (IRBand) | In-band Planck radiance and its inverse, solar in-band irradiance, the sky's zenith emissivity, extinction (water vapour, aerosols after Kim et al., rain). |
| `ir_scene.gd` (IRScene) | Makes thermal twins of every mesh and multimesh on layer bit 24, which no other camera draws. Runs the model, publishes the global shader uniforms, and reads the weather from the scene. |
| `ir_twin_shader.gd` (IRTwinShader) | The twins' shader. It writes the surface radiance minus a reference (R), emissivity (G) and temperature (B). The sun term goes through `light()`, so the renderer's own shadow maps decide what is sunlit. It also holds the emitter and plume shaders for hot parts. |
| `shaders/ir_common.gdshaderinc`, `shaders/ir_seen.gdshaderinc` | What the twins and the effects share (band, sky, temperatures), and the one line with which an effect's own shader draws for infrared cameras. |
| `shaders/*.comp`, `ir_effect.gd` (IRCompositorEffect) | GPU chain: radiance at the aperture (slant-path transmission, path radiance, cloud layer) → PSF → detector (lag, FPN, drift, NETD, column noise, defects, ADC) → plateau histogram + linear AGC (its white end at most 3.5 times the span of most of the picture, so that a fire does not take the greys from the land) → DDE → palette. |
| `ir_profile.gd` + `profiles/*.json` | Sensor definitions: uncooled LWIR 640, cooled MWIR 640, long-range MWIR 1280, legacy LWIR 320 at 9 Hz. |
| `ir_sensor.gd` (IRSensor) | Turns a camera on and off (saving and restoring its state), stage switches, NUC shutter events, frame-rate hold, status. |

## Scene requirements

- The sun is a `DirectionalLight3D` with shadows; its `layers` gain bit 24 while an IR camera is on.
- Materials are read from the meta `surface_material` and `landcover_class_texture`, which cesium_godot sets
  from the glTF extras. Water shaders are recognised by their path. Entities set the meta `ir_signature`; its `lying` names a shader include that says where snow, water and dust lie on them.
- Twins are internal children, so `get_children()` does not show them.

## Smoke, flames and other effects

Translucent things have no twin: their own shader draws them for both kinds of camera. A new effect needs two things:

1. In its shader, `#include "res://addons/iris_ir/shaders/ir_seen.gdshaderinc"` and one of these as the last line of `fragment()`:
   - `INFRARED(at, lwir, mwir, kelvin)` for what is mixed in: how thick it is in the two bands against what the eye sees (smoke 0.06 and 0.16, dust
     0.5 and 0.6, drops of water 0.8 and 1), and how much warmer than the air;
   - `INFRARED_FLAME(at, cover, kelvin)`, or `INFRARED_FLAME_PREMUL` for `blend_premul_alpha`, for what glows;
   - `INFRARED_SURFACE(row, kelvin)` for solid things that only their shader knows (grass, falling water);
   - `INFRARED_NOTHING` for lamps and glare.
2. Its node's `layers` are `IrisFx.EFFECT_LAYERS`. A surface of the tiles that its own shader draws gets the meta `ir_seen` on its material instead.

`tests/test_ir_effects.gd` fails for a shader of an effect without such a line. What a visible shader does to the shape or the holes of a solid thing (wind,
motion, falling leaves, fire) goes into `IRTwinShader.twin()` too.
