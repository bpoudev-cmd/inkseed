"""Install Inkseed on a reMarkable over USB using your computer's OpenSSH client."""

import argparse
import io
from pathlib import Path
import shlex
import shutil
import subprocess
import tarfile

PLUGIN = "inkseed.koplugin"
FILES = ("_meta.lua", "main.lua", "inkseed_page.lua", "inkseed_canvas.lua", "inkseed_ink.lua", "inkseed_drafts.lua")

# Only the computer needs Python. The tablet receives a tar stream on stdin.
INSTALL = r"""
set -eu
ko=$1
update=$2
shift 2
if [ -z "$ko" ]; then
    for path in /home/root/xovi/exthome/appload/koreader /home/root/koreader /opt/koreader; do
        if [ -f "$path/reader.lua" ] && [ -d "$path/plugins" ]; then
            ko=$path
            break
        fi
    done
fi
if [ -z "$ko" ] || [ ! -f "$ko/reader.lua" ] || [ ! -d "$ko/plugins" ]; then
    echo "KOReader not found. Use --koreader-dir with the tablet folder containing reader.lua and plugins." >&2
    exit 1
fi

plugins=$ko/plugins
dest=$plugins/inkseed.koplugin
lock=$plugins/.inkseed-install-lock
stage=$lock/stage
backup=
umask 077
mkdir "$lock" || {
    echo "Cannot lock $plugins. Check write access and whether another install is running." >&2
    exit 1
}
cleanup() {
    if [ -n "$backup" ] && [ -d "$backup/plugin" ] && [ ! -e "$dest" ]; then
        mv "$backup/plugin" "$dest" || echo "Restore the previous plugin from $backup/plugin" >&2
    fi
    rm -rf "$stage"
    rmdir "$lock"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

if [ -L "$dest" ] || [ -e "$dest" ]; then
    if [ -L "$dest" ] || [ ! -d "$dest" ] || [ ! -f "$dest/inkseed_canvas.lua" ]; then
        echo "Refusing to replace an unrecognized installation at $dest" >&2
        exit 1
    fi
    if [ "$update" != yes ]; then
        echo "Inkseed is already installed. Quit KOReader and rerun with --update to keep a backup and upgrade." >&2
        exit 1
    fi
fi

mkdir "$stage"
tar -xf - -C "$stage"
while [ "$#" -gt 0 ]; do
    if [ ! -f "$stage/$1" ] || [ "$(wc -c < "$stage/$1")" -ne "$2" ]; then
        echo "Incomplete upload: $1" >&2
        exit 1
    fi
    shift 2
done
chmod 755 "$stage"
if [ -d "$dest" ]; then
    backup=$(mktemp -d "$plugins/.inkseed-backup.XXXXXX")
    mv "$dest" "$backup/plugin"
fi
mv "$stage" "$dest"
echo "Installed $dest"
if [ -n "$backup" ]; then echo "Previous plugin saved in $backup/plugin"; fi
echo "Restart KOReader and open Tools > Inkseed."
"""


def payload():
    directory = Path(__file__).resolve().parent / PLUGIN
    if directory.is_symlink() or not directory.is_dir():
        raise ValueError(f"Extract the complete ZIP first. Expected a folder at {directory}")
    stream = io.BytesIO()
    manifest = []
    with tarfile.open(fileobj=stream, mode="w", format=tarfile.USTAR_FORMAT) as archive:
        for name in FILES:
            path = directory / name
            if path.is_symlink() or not path.is_file() or not path.stat().st_size:
                raise ValueError(f"Expected a non-empty regular file at {path}")
            data = path.read_bytes()
            entry = tarfile.TarInfo(name)
            entry.size = len(data)
            archive.addfile(entry, io.BytesIO(data))
            manifest.extend((name, str(entry.size)))
    return stream.getvalue(), manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--device", default="root@10.11.99.1", help="SSH destination (default: %(default)s)")
    parser.add_argument("--koreader-dir", default="", metavar="PATH", help="absolute KOReader path on the tablet")
    parser.add_argument("--update", action="store_true", help="back up and replace an existing Inkseed plugin")
    args = parser.parse_args()
    if not args.device or args.device.startswith("-"):
        parser.error("--device must be an SSH destination")
    if args.koreader_dir and not args.koreader_dir.startswith("/"):
        parser.error("--koreader-dir must be an absolute path on the tablet")
    if not shutil.which("ssh"):
        parser.exit(1, "Install the OpenSSH client on your computer and try again.\n")
    try:
        data, manifest = payload()
        command = shlex.join(["sh", "-c", INSTALL, "inkseed", args.koreader_dir,
                              "yes" if args.update else "no", *manifest])
        subprocess.run(["ssh", "-T", "-o", "ConnectTimeout=8", args.device, command],
                       input=data, check=True)
    except subprocess.CalledProcessError as error:
        if error.returncode == 255:
            parser.exit(1, "SSH failed. Check the USB connection, device address and SSH login.\n")
        parser.exit(1, "Inkseed installation failed. See the tablet message above.\n")
    except (OSError, ValueError) as error:
        parser.exit(1, f"Could not install Inkseed: {error}\n")


if __name__ == "__main__":
    main()
