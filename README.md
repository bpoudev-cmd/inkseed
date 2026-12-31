# Inkseed for KOReader

Draw a QR code by hand on your reMarkable 2. Inkseed turns a message or link into a field of dots, protects the parts a scanner needs, and lets you save an editable draft or export a PDF. Everything runs offline in KOReader.

| Blank stencil with guides | Drawing exported without guides |
| :---: | :---: |
| ![QR stencil with dots and pale rings](docs/stencil.png) | ![The same QR code decorated with leaves and flowers](docs/artwork.png) |

Both examples encode **Draw me in ink**. Scan either one to try it.

## Install

You need a working copy of [KOReader](https://github.com/koreader/koreader/releases) with external plugins enabled. If you haven't installed it yet, start with [KOReader's reMarkable guide](https://github.com/koreader/koreader/wiki/Installation-on-Remarkable). Inkseed uses the QR encoder, keyboard and drawing input that come with KOReader.

For direct Marker input, use KOReader 2026.07.1 or a build with the stylus callback. When upgrading from Inkseed 1.1, use the new ZIP's installer or copy the entire plugin folder. Version 1.2 adds a required file, `inkseed_ink.lua`. Existing drafts need no conversion.

Quit KOReader completely and extract the Inkseed ZIP on your computer. Choose one of the methods below. After installation, start KOReader, tap the top of the screen and choose **Tools → Inkseed · QR drawing**.

### Python installer over USB

Connect your reMarkable by USB. You need Python 3.9 or newer and the OpenSSH client on your computer. Open a terminal in the extracted folder containing `install.py` and `inkseed.koplugin`, then run

```sh
python3 install.py
```

On Windows, use `py -3 install.py`. The installer connects to `root@10.11.99.1`. If SSH asks for a password, use the SSH password shown under **Settings → Help → Copyrights and licenses** on the tablet. Python is only needed on your computer.

The installer checks `/home/root/xovi/exthome/appload/koreader`, `/home/root/koreader` and `/opt/koreader` in order. If you have multiple copies or use another location, specify the tablet folder containing `reader.lua` and `plugins`. You can also change the SSH destination with `--device`.

```sh
python3 install.py --koreader-dir /home/root/koreader
```

To upgrade, save your work and quit KOReader first. Run `python3 install.py --update` with the same connection and path options. The installer prints the backup location of the previous plugin. Your drafts and PDFs stay in place.

### Manual installation

Copy **inkseed.koplugin** from the extracted ZIP into the **plugins** folder of the KOReader installation you launch. Check that the resulting path ends in `koreader/plugins/inkseed.koplugin/main.lua`. Only the plugin folder is needed on the tablet.

<details>
<summary>Optional USB transfer using SSH</summary>

If you already use SSH over USB and KOReader is installed at `/home/root/koreader`, connect the tablet and run the following command on your computer from the folder containing this README. Adjust the destination for your installation.

```sh
scp -O -r inkseed.koplugin root@10.11.99.1:/home/root/koreader/plugins/
```

You only need to transfer the plugin once. You can draw, save and export with the cable disconnected.

</details>

## Make your first drawing

1. Open Inkseed. If you already have drafts, tap **New drawing**.
2. Enter a short message or a complete link such as `https://example.com`. Tap **Create**. The limit is 250 UTF-8 bytes. Short messages leave larger cells to draw in.
3. Start with **55%** round centers and **Guides** on. Scan the blank pattern with a phone and check the result.
4. Choose **Fine** and try joining adjacent black dots into stems. Add leaves between the dots. The pale rings show where the paper should stay white.
5. Tap **Save draft** to keep editing later. Tap **Save PDF** to share a finished drawing or print a stencil. You can do both.

| Control | What it does |
| --- | --- |
| **35% · 45% · 55% · 70%** | Sets the width of the black center as a percentage of one cell. Larger centers are usually easier to scan. |
| **Round** / **Square** | Tap the current shape to switch to the other one. |
| **Guides** | Shows or hides faint rings around white centers. The centers stay protected either way. |
| **Fine · Pen · Bold · Eraser** | Selects a drawing tool. Drag with your pen or a finger. The eraser removes your ink and preserves the QR pattern. |
| **Undo** / **Redo** | Steps through your strokes, including eraser strokes. |
| **Edit text** | Changing the message starts a new pattern. Save your current draft first. |

On a reMarkable with direct pen input, draw with the Marker. Fingers can tap the controls but cannot draw on the stencil. Inkseed groups nearby pen samples into one screen update and refreshes the affected area in grayscale after you pause. The saved drawing keeps the full path.

Inkseed keeps dark centers, white centers, the square patterns and the outer margin intact. The code uses high error correction, but dense artwork can still make a scan fail. Test as you go and scan the final PDF at the size you plan to use.

## Save a draft and resume after a restart

**Saves are manual.** Tap **Save draft**, enter a name or leave it blank for a timestamp, then tap **Save**. Later saves update that draft. If you close a drawing with changes, you can save, discard the changes or keep drawing.

After restarting KOReader, open **Tools → Inkseed · QR drawing** and select the draft by name. The most recent saves appear first. Inkseed restores the exact pattern, pen, center size and shape, guides, strokes, eraser marks and undo/redo history.

## Export and find your files

**Save PDF** creates a new portrait PDF each time. Before you draw, it saves a blank stencil. After you draw, choose **Artwork** to include your strokes without guide rings, or **Blank stencil** to omit the ink and use the current guide setting.

All paths below are relative to your **KOReader home folder**. On reMarkable this is usually `/home/root` unless you have changed it.

| File | Location | Use |
| --- | --- | --- |
| Editable drawing | `Inkseed/Drafts/<name>.inkseed.json` | Reopen in Inkseed. The file contains your message in plain text. |
| Previous save | `Inkseed/Drafts/<name>.inkseed.json.bak` | Inkseed tries this copy if the current file is unreadable. |
| Vector PDF | `Inkseed/Inkseed-…-art.pdf` or `Inkseed/Inkseed-…-stencil.pdf` | Share, print or import into reMarkable. A PDF cannot restore editable Inkseed strokes. |

To use reMarkable's usual pen tools, transfer the stencil PDF to your computer and import it through the reMarkable app. KOReader exports do not automatically appear in **My files**. Outside Inkseed, take care to keep the white centers and border clear.

## Update or remove

- **Update** — Save your drafts and quit KOReader. Replace only the old `inkseed.koplugin` folder, then restart KOReader. If upgrading from 1.0, export any unfinished drawing as a PDF before quitting. Version 1.0 kept strokes in memory only.
- **Back up** — Copy the entire `Inkseed` folder from your KOReader home folder, including `Drafts`. A draft can be up to 32 MB.
- **Remove** — Quit KOReader and remove `inkseed.koplugin` from the plugins folder. Saved drawings and PDFs remain in your home folder.

## Troubleshooting

| Problem | What to check |
| --- | --- |
| Inkseed is missing from Tools | Check the path under Manual installation. Remove any extra enclosing folder. Check the plugin manager and external plugin setting, then restart KOReader. |
| Ink trails behind the Marker | Check your KOReader version and try **Refresh speed/fidelity → Level 2** if available. Restart KOReader after changing the setting. Lower levels can slow fast refreshes. |
| The code won't scan | Try 70% centers, a shorter message, less ink or better lighting. Confirm the blank pattern scans first. |
| A draft is missing | Check which folder KOReader uses as home. Inkseed looks for drafts in its `Inkseed/Drafts` subfolder. |
| Inkseed recovered a previous save | Inspect the recovered drawing. Tap **Save draft** to keep that version. |
| Saving failed | Check free space and write access to your KOReader home folder. Keep the canvas open until you can save. |

## Compatibility

Inkseed 1.2.0 was tested in KOReader 2026.07.1 on Linux with simulated Wacom input at 1404 × 1872. Physical Marker latency, refresh quality and palm rejection on reMarkable 2 remain unverified. If the stylus callback is unavailable or already in use, Inkseed falls back to KOReader gestures. In that mode fingers can also draw, and the first part of a moving stroke can still be delayed.
