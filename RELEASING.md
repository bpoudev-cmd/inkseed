# Maintaining Inkseed

## First GitHub upload

The directory containing this file is the repository root. Start with an empty GitHub repository. A suggested name is **inkseed-koreader** and a short description is **Draw on QR stencils in KOReader, save editable drafts and export PDFs.**

No license has been selected for this project. The source archive includes no Git history, user drafts, KOReader binaries or account configuration.

1. Extract the source archive and open the `inkseed` folder. The top level should contain `README.md`, `inkseed.koplugin`, `docs`, `tests` and `tools`.
2. From that folder, initialize a local repository and check what will be committed. Include the hidden `.gitignore` and `.gitattributes` files.

   ```sh
   git init -b main
   git add .gitattributes .gitignore README.md CHANGELOG.md RELEASING.md install.py docs inkseed.koplugin tests tools
   git diff --cached --check
   git status --short
   ```

3. After reviewing the staged files, commit and push. Replace `YOUR-REPOSITORY-URL` with the clone URL of your empty repository. Choose the visibility you want on GitHub before pushing.

   ```sh
   git commit -m "Add Inkseed 1.2.0 for KOReader"
   git remote add origin YOUR-REPOSITORY-URL
   git push -u origin main
   ```

For an existing repository, work in a checkout of that repository and use its normal review process. Keep the README at the repository root.

## Build the installation ZIP

Run the following command at the repository root with Python 3.9 or newer. It uses only the standard library.

```sh
python3 tools/package.py
```

The script reads the version from `inkseed.koplugin/_meta.lua`, builds the archive in `dist/` and checks each entry against the source. It includes the Python installer, user guide, two illustrated examples and six Lua files. If you add runtime modules, update the file lists in `tools/package.py` and `install.py` and the syntax checks in `tests/check.lua`.

## Test before release

On Linux or macOS, run `python3 tests/test_install.py` to test the packaged installer against temporary directories. The tests use a local shell in place of SSH and require no tablet.

With the extracted KOReader Linux bundle, point the test runner at the directory containing `luajit` and `setupkoenv.lua`. For example, when the bundle is in a sibling folder named `koreader-linux`, run

```sh
python3 tools/test.py ../koreader-linux/lib/koreader
```

This rebuilds the installation ZIP. Two LuaJIT processes test the packaged code against KOReader's libraries using an isolated temporary home. The checks cover Lua syntax, message length, sample PDF structure, editable strokes, duplicate names, reopening, matching PDF output and backup recovery. A third process runs the packaged canvas with SDL's dummy driver at 1404 × 1872. It simulates Wacom input, a burst of queued samples, a slow refresh, display rotation, suspend and fallback gestures. It checks regional blits against a full redraw and verifies that tools, palm suppression, undo/redo and callback cleanup work.

On a reMarkable 2, test short dots, slow curves, a ten-second continuous spiral and quick pen lifts. Rest a palm on the stencil and confirm it leaves no marks. Check whether the gap between the Marker and visible ink grows during the spiral. KOReader debug logging reports Inkseed's sample count, frame requests, requested pixel count and maximum software queue time after a pause. These counters exclude panel response time. Use high-frame-rate video with debugging off to measure physical latency.

For a device check, install the ZIP as described in the README. Create a stencil, draw and erase, undo one stroke, save a draft and restart KOReader. Reopen the draft and redo the stroke. Export both artwork and a blank stencil, then scan each PDF with a phone. Record the device, firmware and KOReader version when reporting issues.

## Publish a release

1. Confirm the version in `_meta.lua`, the README and the changelog agree. Commit the tested source.
2. Create the GitHub release from that commit with the corresponding tag, for example `v1.2.0`.
3. Use the matching changelog section for release notes. Attach `dist/Inkseed-KOReader-1.2.0.zip` for version 1.2.0. The archive is also supplied separately for this release.
4. Verify the downloadable ZIP extracts to a top-level README, `install.py`, `docs` and a single `inkseed.koplugin` folder. Only the plugin folder goes into KOReader's plugins directory.
