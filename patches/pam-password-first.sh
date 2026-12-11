#!/usr/bin/env bash
# Password first, fingerprint second: type the password straight away,
# or press Enter on an empty field to hand over to the reader.
# (pam_fprintd's timeout cannot go below 10 s, so waiting it out first
# was the slow path.)
#
#   sudo bash ~/linux-xp/patches/pam-password-first.sh          apply
#   sudo bash ~/linux-xp/patches/pam-password-first.sh --revert  undo
#
# common-auth (sudo, polkit/UAC, everything else): a pam-auth-update
# profile "fprintd-last" ranks pam_fprintd below pam_unix, replacing the
# stock "fprintd" profile. Survives package updates; pam-auth-update
# remembers which profiles are disabled.
#
# /etc/pam.d/lightdm (login + lock screen): the stack is inlined so the
# PIN file and pam_unix share one prompt, then the reader gets its turn.
set -euo pipefail

F=/etc/pam.d/lightdm
B=$F.bak-xp
P=/usr/share/pam-configs/fprintd-last
[ "$(id -u)" -eq 0 ] || { echo "Must run as root (use sudo)." >&2; exit 1; }

if [ "${1:-}" = "--revert" ]; then
    pam-auth-update --disable fprintd-last --enable fprintd
    rm -f "$P"
    [ -f "$B" ] && cp -p "$B" "$F" && echo "restored $F"
    exit 0
fi

cat > "$P" <<'PROFILE'
Name: Fingerprint authentication, after the password (linux-xp)
Default: no
Priority: 250
Auth-Type: Primary
Auth:
	[success=end default=ignore]	pam_fprintd.so max-tries=1 timeout=10
PROFILE
pam-auth-update --disable fprintd --enable fprintd-last

[ -f "$B" ] || { cp -p "$F" "$B"; echo "backed up $F -> $B"; }
cp -p "$B" "$F"

python3 - "$F" <<'PY'
import io, sys
path = sys.argv[1]
s = io.open(path, encoding="utf-8").read()

pin = "auth    sufficient  pam_pwdfile.so pwdfile=/etc/custompinfile\n"
if pin not in s:
    raise SystemExit("PIN line not found; nothing changed.")
s = s.replace(pin, "", 1)

inc = "@include common-auth\n"
if inc not in s:
    raise SystemExit("@include common-auth not found; nothing changed.")

block = (
    "# PIN file, then the password, then the fingerprint reader (empty\n"
    "# Enter skips to it). common-auth is inlined so the PIN and password\n"
    "# share one prompt. See ~/linux-xp/patches/pam-password-first.sh\n"
    "auth    sufficient  pam_pwdfile.so pwdfile=/etc/custompinfile\n"
    "auth    [success=2 default=ignore]   pam_unix.so nullok try_first_pass\n"
    "auth    [success=1 default=ignore]   pam_fprintd.so max-tries=1 timeout=10\n"
    "auth    requisite                    pam_deny.so\n"
    "auth    required                     pam_permit.so\n"
    "auth    required    pam_ecryptfs.so unwrap\n"
    "auth    optional    pam_cap.so\n"
)
s = s.replace(inc, block, 1)
io.open(path, "w", encoding="utf-8").write(s)
print("rewrote", path)
PY

echo
echo "--- common-auth ---"
grep -E '^\s*auth' /etc/pam.d/common-auth
echo "--- lightdm ---"
grep -E '^\s*(auth|@include)' "$F"
echo
echo "Keep a root shell open until sudo and the lock screen both work."
echo "Undo: sudo bash ~/linux-xp/patches/pam-password-first.sh --revert"
