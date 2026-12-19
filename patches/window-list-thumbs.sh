#!/usr/bin/env bash
# Taskbar hover previews sized to each window's shape. Stock Cinnamon makes
# every slot the monitor's shape, so a half-screen (portrait) window sat in
# a wide slot with empty space on both sides.
#
#   sudo bash window-list-thumbs.sh           apply
#   sudo bash window-list-thumbs.sh --revert  undo
set -euo pipefail

F=/usr/share/cinnamon/applets/grouped-window-list@cinnamon.org/menus.js
[ "$(id -u)" -eq 0 ] || { echo "Must run as root (use sudo)." >&2; exit 1; }

if [ "${1:-}" = "--revert" ]; then
    [ -f "$F.orig-xp" ] || { echo "No backup at $F.orig-xp" >&2; exit 1; }
    cp -p "$F.orig-xp" "$F"
    echo "restored $F"
    exit 0
fi

if [ ! -f "$F.orig-xp" ]; then
    cp -p "$F" "$F.orig-xp"
    echo "backed up $F -> $F.orig-xp"
else
    cp -p "$F.orig-xp" "$F"
fi

python3 - "$F" <<'PY'
import io, sys
path = sys.argv[1]
s = io.open(path, encoding="utf-8").read()
old = '''        this.thumbnailActor.width = thumbnailWidth * global.ui_scale;
        this.container.style = `width: ${Math.floor(thumbnailWidth - 16)}px;`;'''
new = '''        // linux-xp: narrow the slot to the window's own shape.
        const xpActor = this.metaWindow.get_compositor_private();
        if (xpActor && !xpActor.is_finalized()) {
            const [ww, wh] = xpActor.get_size();
            if (ww > 0 && wh > 0)
                thumbnailWidth = Math.min(thumbnailWidth, Math.max(96, Math.round(thumbnailHeight * ww / wh)));
        }
''' + old
if s.count(old) != 1:
    raise SystemExit("thumbnail width block not found; nothing changed.")
io.open(path, "w", encoding="utf-8").write(s.replace(old, new, 1))
print("patched", path)
PY
echo "Restart Cinnamon (Ctrl+Alt+Esc) to load it."
