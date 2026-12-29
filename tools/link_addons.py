"""Links the addons of the submodules into the Iris Godot project.

    project/addons/cesium_godot -> submodules/godot_twin/godot_digital_twin/addons/cesium_godot
    project/addons/godot_sen    -> submodules/sen_gdscript/project/addons/godot_sen
    project/addons/talos_style  -> submodules/talos-style/godot/addons/talos_style   (the look of the interface)
    project/addons/godot_streaming -> submodules/godot_streaming/project/addons/godot_streaming   (optional: only
                                   once it is built: submodules/godot_streaming/build.bat or build.sh; video streaming)
    project/scripts/performance/report/talos.css <- submodules/talos-style/web/talos.css   (a copy: the look of the
                                   performance report)
    submodules/godot_twin/test_project/addons/cesium_godot -> the same cesium_godot (godot_twin's own tests)

Junctions on Windows, symlinks elsewhere, so the project always uses the addons (and the
binaries built into them) at the commits the submodules are pinned to. A link that points
somewhere else (e.g. after a submodule moved) is re-created. Run once after cloning
(git clone --recurse-submodules), from any folder:

    python tools/link_addons.py

With --copy the addons of the Iris project are copied instead (CI exports: a plain folder, no links):

    python tools/link_addons.py --copy
"""
import os
import shutil
import subprocess
import sys

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
CESIUM = os.path.join(ROOT, "submodules", "godot_twin", "godot_digital_twin", "addons", "cesium_godot")
SEN = os.path.join(ROOT, "submodules", "sen_gdscript", "project", "addons", "godot_sen")
STYLE = os.path.join(ROOT, "submodules", "talos-style", "godot", "addons", "talos_style")
STREAMING = os.path.join(ROOT, "submodules", "godot_streaming", "project", "addons", "godot_streaming")
# (link, target, copied with --copy)
LINKS = [
    (os.path.join(ROOT, "project", "addons", "cesium_godot"), CESIUM, True),
    (os.path.join(ROOT, "project", "addons", "godot_sen"), SEN, True),
    (os.path.join(ROOT, "project", "addons", "talos_style"), STYLE, True),
    (os.path.join(ROOT, "submodules", "godot_twin", "test_project", "addons", "cesium_godot"), CESIUM, False),
]
# Single files that go into the project (source, copy): copied again at every run
FILES = [
    (os.path.join(ROOT, "submodules", "talos-style", "web", "talos.css"),
     os.path.join(ROOT, "project", "scripts", "performance", "report", "talos.css")),   # the look of the performance report
]
# Linked only when built (an extension whose library is missing makes Godot report errors at every start):
# (link, target, the folder of its library, the library's name without prefix and extension)
OPTIONAL = [
    (os.path.join(ROOT, "project", "addons", "godot_streaming"), STREAMING, os.path.join(STREAMING, "bin"),
     "godot_streaming"),
]


def _built(lib_dir: str, lib: str) -> bool:
    if not os.path.isdir(lib_dir):
        return False
    ext = ".dll" if os.name == "nt" else ".so"
    return any(f.startswith((lib + ".", "lib" + lib + ".")) and f.endswith(ext) for f in os.listdir(lib_dir))


def _is_link(path: str) -> bool:
    return os.path.islink(path) or (hasattr(os.path, "isjunction") and os.path.isjunction(path))


def _remove_link(path: str) -> None:
    if os.name == "nt":
        subprocess.run(["cmd", "/c", "rmdir", path], check=True)  # removes the junction, not the target
    else:
        os.unlink(path)


def main() -> int:
    copy = "--copy" in sys.argv[1:]
    failed = False
    links = list(LINKS)
    for link, target, lib_dir, lib in OPTIONAL:
        if _built(lib_dir, lib):
            links.append((link, target, True))
        elif os.path.lexists(link):
            print(f"Not built: {target} (left as it is: {link})")
        else:
            print(f"Not built, skipped: {target}")
    for link, target, copied in links:
        if copy and not copied:
            continue
        if not os.path.isdir(target):
            print(f"Missing {target}: run git submodule update --init first")
            failed = True
            continue
        os.makedirs(os.path.dirname(link), exist_ok=True)
        if os.path.lexists(link):
            if _is_link(link) and os.path.normcase(os.path.realpath(link)) != os.path.normcase(os.path.realpath(target)):
                print(f"Stale link (points to {os.path.realpath(link)}): re-creating {link}")
                _remove_link(link)
            else:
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
    for source, target in FILES:
        if not os.path.isfile(source):
            print(f"Missing {source}: run git submodule update --init first")
            failed = True
            continue
        shutil.copyfile(source, target)
        print(f"Copied {source} -> {target}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
