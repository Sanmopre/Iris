"""Links the addons of the submodules into the Iris Godot project.

    project/addons/cesium_godot -> submodules/godot_twin/godot_digital_twin/addons/cesium_godot
    project/addons/godot_sen    -> submodules/sen_gdscript/project/addons/godot_sen

Junctions on Windows, symlinks elsewhere, so the project always uses the addons (and the
binaries built into them) at the commits the submodules are pinned to. Run once after
cloning (git clone --recurse-submodules), from any folder:

    python tools/link_addons.py

With --copy the addons are copied instead (CI exports: a plain folder, no links):

    python tools/link_addons.py --copy
"""
import os
import shutil
import subprocess
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
ADDONS = {
    "cesium_godot": os.path.join(ROOT, "submodules", "godot_twin", "godot_digital_twin", "addons", "cesium_godot"),
    "godot_sen": os.path.join(ROOT, "submodules", "sen_gdscript", "project", "addons", "godot_sen"),
}


def main() -> int:
    copy = "--copy" in sys.argv[1:]
    addons_dir = os.path.join(ROOT, "project", "addons")
    os.makedirs(addons_dir, exist_ok=True)
    failed = False
    for name, target in ADDONS.items():
        link = os.path.join(addons_dir, name)
        if not os.path.isdir(target):
            print(f"Missing {target}: run git submodule update --init first")
            failed = True
            continue
        if os.path.lexists(link):
            print(f"Already there: {link}")
            continue
        if copy:
            shutil.copytree(target, link, symlinks=False)
            print(f"Copied {target} -> {link}")
            continue
        if os.name == "nt":
            subprocess.run(["cmd", "/c", "mklink", "/J", link, target], check=True, stdout=subprocess.DEVNULL)
        else:
            os.symlink(target, link, target_is_directory=True)
        print(f"Linked {link} -> {target}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
