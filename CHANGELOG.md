# Inkseed changes

## 1.2.0

- Start drawing on Marker contact with KOReader's stylus callback. Keep touch controls available and ignore finger strokes on Wacom tablets in this mode.
- Combine pen samples into regional screen updates, with a final grayscale refresh after a pause.
- Protect QR patterns with a precomputed mask shared by live drawing and stroke replay.
- Keep the 1.1 draft format, undo/redo history and PDF export. Use the updated installer to include the new rendering module.

## 1.1.0

- Save multiple named drawings and continue editing after restarting KOReader.
- Restore the QR pattern, drawing settings, strokes, eraser marks and undo/redo history.
- Keep the previous save as a backup and recover it when a draft is unreadable.
- Choose whether to save changes when closing the canvas.
- Export PDFs independently of editable drafts.

**Upgrading from 1.0** — Export unfinished artwork as a PDF before quitting. Version 1.0 has no saved stroke data to migrate.

## 1.0.0

- Generate high-error-correction QR stencils with selectable center size, shape and white-center guides.
- Draw on protected QR patterns with three pen widths, an eraser, undo and redo.
- Export a blank stencil or finished drawing as a portrait PDF.
