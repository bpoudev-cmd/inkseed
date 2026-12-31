"""Build the install ZIP from an explicit list of distributable files."""

from pathlib import Path
import re
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
PLUGIN = "inkseed.koplugin"
FILES = (
    "README.md",
    "install.py",
    "docs/stencil.png",
    "docs/artwork.png",
    f"{PLUGIN}/_meta.lua",
    f"{PLUGIN}/main.lua",
    f"{PLUGIN}/inkseed_page.lua",
    f"{PLUGIN}/inkseed_canvas.lua",
    f"{PLUGIN}/inkseed_ink.lua",
    f"{PLUGIN}/inkseed_drafts.lua",
)


def build():
    meta = (ROOT / PLUGIN / "_meta.lua").read_text(encoding="utf-8")
    match = re.search(r'\bversion\s*=\s*"(\d+\.\d+\.\d+)"', meta)
    if not match:
        raise ValueError("Missing version number in _meta.lua")
    version = match.group(1)
    output = ROOT / "dist" / f"Inkseed-KOReader-{version}.zip"
    output.parent.mkdir(exist_ok=True)
    tmp = output.with_suffix(".zip.part")
    with ZipFile(tmp, "w") as archive:
        for path in FILES:
            source = ROOT / path
            if source.is_symlink() or not source.is_file():
                raise ValueError(f"Expected a regular file at {path}")
            entry = ZipInfo(path, date_time=(2000, 1, 1, 0, 0, 0))
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, source.read_bytes(), compress_type=ZIP_DEFLATED)
    with ZipFile(tmp) as archive:
        if archive.testzip() or archive.namelist() != list(FILES):
            raise ValueError("Archive verification failed")
        for path in FILES:
            if archive.read(path) != (ROOT / path).read_bytes():
                raise ValueError(f"Content mismatch for {path}")
    tmp.replace(output)
    print(output.name)


if __name__ == "__main__":
    build()
