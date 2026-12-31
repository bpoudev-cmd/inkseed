"""Run smoke tests on the packaged Lua code using a desktop KOReader runtime."""

import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("runtime", type=Path, help="KOReader directory containing luajit and setupkoenv.lua")
    runtime = parser.parse_args().runtime.resolve()
    if not all((runtime / f).is_file() for f in ("luajit", "setupkoenv.lua")):
        parser.error("Pass the directory containing KOReader's luajit and setupkoenv.lua")
    name = subprocess.check_output(
        [sys.executable, str(ROOT / "tools/package.py")], text=True
    ).strip()
    with tempfile.TemporaryDirectory(prefix="inkseed-tests-") as home:
        with ZipFile(ROOT / "dist" / name) as archive:
            archive.extractall(home)
        env = dict(os.environ, HOME=home, KO_HOME=home, LC_ALL="C")
        for phase in ("create", "resume"):
            subprocess.run(
                [str(runtime / "luajit"), str(ROOT / "tests/check.lua"), str(ROOT), home, phase],
                cwd=runtime, env=env, check=True,
            )
        env.update(SDL_VIDEO_DRIVER="dummy", SDL_RENDER_DRIVER="software",
                   EMULATE_READER_W="1404", EMULATE_READER_H="1872")
        subprocess.run(
            [str(runtime / "luajit"), str(ROOT / "tests/canvas.lua"), home],
            cwd=runtime, env=env, check=True,
        )
    print("Package, draft and canvas tests passed for", name)


if __name__ == "__main__":
    main()
