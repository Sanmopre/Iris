# Getting started

Iris comes as a ready-to-run release for Windows and Linux, or you can build it from this repository.

1. **[Install a release](install.md)**: download, unpack, check the requirements.
2. **[Build from source](build.md)**: clone with submodules, build the native addons, open the Godot project.
3. **[First run](running.md)**: point Iris at a tileset and a models folder, start a Sen producer, run Iris.
4. **[Operator controls](controls.md)**: the keys for the free camera, the orbit camera, sensors, the debug panel.

!!! info "What Iris does not ship"
    Iris ships no terrain, and of 3D models only road vehicles and people. You give it a 3D Tiles tileset (`tileset` in
    `config/sen_configuration.yaml`) and, optionally, a folder of glTF models (`modelsPath`). Without a tileset it
    runs with an empty globe: sky, clouds and entities, but no ground.
