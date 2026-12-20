#!/usr/bin/env bash
# Solaar's tray icon as the laptop's XP battery cell (the same
# xp-charge-*-symbolic frames power-applet.sh uses, at the same 16px)
# with the device it belongs to drawn beside it. Stock Solaar asked for
# battery-good etc. at 48px, which came out twice the laptop icon's size.
#
#   sudo bash solaar-tray.sh           apply
#   sudo bash solaar-tray.sh --revert  undo
#
# The composites are cached in ~/.cache/linux-xp/solaar/; if anything
# goes wrong Solaar falls back to its own icon.
set -euo pipefail

F=/usr/share/solaar/lib/solaar/ui/tray.py
[ "$(id -u)" -eq 0 ] || { echo "Must run as root (use sudo)." >&2; exit 1; }
[ -f "$F" ] || { echo "Solaar not installed ($F)." >&2; exit 0; }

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

def rep(old, new, count=1):
    global s
    if s.count(old) < count:
        raise SystemExit("not found: %r; nothing changed." % old[:60])
    s = s.replace(old, new, count)

rep('_TRAY_ICON_SIZE = 48\n', '''_TRAY_ICON_SIZE = 48

# linux-xp: device name -> kind, for the tray badge (the info tuples lack it)
_xp_kinds = {}


def _xp_tray_file(picked):
    """The laptop's XP battery cell with the device's icon beside it, as a
    cached 24px PNG; the device alone, faded, while it has no level.
    None when there is no peripheral or something fails."""
    try:
        from gi.repository import GdkPixbuf
        if not picked:
            return None
        _ignore, _ignore, name, status = picked
        level = status.get(_K.BATTERY_LEVEL)
        # offline or asleep: no level, so the device alone, faded
        frame = None if level is None or int(level) < 0 else \
            '%03d' % (min(5, max(0, int(round(int(level) / 20.0)))) * 20)
        theme = Gtk.IconTheme.get_default()
        kind = _xp_kinds.get(name)
        # the pack's input-mouse is a mouse in a hand, unreadable at 16px;
        # linux-xp ships its own small one (assets/icons, 95-symbolic-icons)
        dev_name = 'xp-device-%s' % kind
        if not theme.has_icon(dev_name):
            dev_name = _icons.device_icon_name(name, kind) or 'input-mouse'
        out_dir = os.path.join(GLib.get_user_cache_dir(), 'linux-xp', 'solaar')
        out = os.path.join(out_dir, '%s-%s.png' % (frame or 'offline', dev_name))
        if not os.path.isfile(out):
            force = Gtk.IconLookupFlags.FORCE_SIZE
            dev = theme.load_icon(dev_name, 16, force)
            canvas = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, True, 8, 24, 24)
            canvas.fill(0)
            if frame:
                cell = theme.load_icon('xp-charge-%s-symbolic' % frame, 16, force)
                # the cell art is centred in its 16px square; nudge it left to make room
                cell.composite(canvas, 0, 4, 13, 16, -3, 4, 1, 1, GdkPixbuf.InterpType.BILINEAR, 255)
                x, y, alpha = 24 - dev.get_width(), (24 - dev.get_height()) // 2 + 2, 255
            else:
                x, y, alpha = (24 - dev.get_width()) // 2, (24 - dev.get_height()) // 2, 110
            dev.composite(canvas, x, y, dev.get_width(), dev.get_height(), x, y, 1, 1, GdkPixbuf.InterpType.BILINEAR, alpha)
            os.makedirs(out_dir, exist_ok=True)
            canvas.savev(out, 'png', [], [])
        return out
    except Exception as e:
        logger.warning('linux-xp tray icon failed: %s', e)
        return None
''')

rep('''    new_device_info = (receiver_path, device.number, device.name, device.status)''',
'''    _xp_kinds[device.name] = device.kind
    new_device_info = (receiver_path, device.number, device.name, device.status)''')

# AppIndicator branch
rep('''        _icon.set_icon_full(_icon_file(tray_icon_name), description)''',
'''        xp = _xp_tray_file(_picked_device or next((i for i in _devices_info if i[1]), None)) if _devices_info and gtk.battery_icons_style != 'solaar' else None
        _icon.set_icon_full(xp or _icon_file(tray_icon_name), description)''')

# Gtk.StatusIcon branch
rep('''        _icon.set_from_icon_name(tray_icon_name)''',
'''        xp = _xp_tray_file(_picked_device or next((i for i in _devices_info if i[1]), None)) if _devices_info and gtk.battery_icons_style != 'solaar' else None
        if xp:
            _icon.set_from_file(xp)
        else:
            _icon.set_from_icon_name(tray_icon_name)''')

io.open(path, "w", encoding="utf-8").write(s)
print("patched", path)
PY
echo "Restart Solaar to load it: pkill -f /usr/bin/solaar; solaar --window=hide &"
