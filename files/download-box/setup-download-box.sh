#!/bin/sh
#
# setup-download-box: configure Transmission and aria2 (+ AriaNg) on the JCOW414
#
# Usage (on the router):  setup-download-box [/mnt/<drive>]   (default: /mnt/External_Drive)
#                         setup-download-box --patch-jail      (only patch the init scripts; run at first boot)
# On images before 1.3.0 copy it to the router and run: sh setup-download-box.sh [/mnt/<drive>]
#
# - Downloads go to <drive>/Downloads/{Transmission,aria2}
# - Program state (torrent resume data, aria2 session) is kept on the drive in
#   <drive>/.downloadbox/, so it survives reboots and never wears out the router's flash
# - Both services are disabled at boot; the hot-plug script (10-automount) starts them when
#   the drive appears and stops them before it is unmounted
# - Web UIs are password-protected. When run in a terminal, the script asks for the passwords;
#   otherwise it leaves existing passwords unchanged.
#
# Safe to run again: it only (re)sets the options listed below.

set -e

die() { echo "ERROR: $*" >&2; exit 1; }

# Both services run in a procd jail that only exposes their configured download folder. Patch their
# init scripts (once, marked "jail_rw_dirs") to also expose the folders listed in the jail_rw_dirs
# option, so downloads can be saved anywhere on the drive. Package upgrades replace the init
# scripts: run this script again afterwards.
patch_jail() { # $1 = init script, $2 = line to insert after, $3 = section variable name
  [ -f "$1" ] || return 0
  grep -q "jail_rw_dirs" "$1" && return 0
  grep -qF "$2" "$1" || die "can't find the jail setup in $1 (package changed?)"
  sed -i "\|$2|a\\
\t# jail_rw_dirs: extra folders visible inside the jail (added by setup-download-box)\\
\tconfig_get jail_rw_dirs \"\$$3\" jail_rw_dirs\\
\tfor d in \$jail_rw_dirs; do [ -d \"\$d\" ] \&\& procd_add_jail_mount_rw \"\$d\"; done" "$1"
}
patch_all_jails() {
  patch_jail /etc/init.d/transmission 'procd_add_jail_mount_rw "$download_dir"' cfg
  patch_jail /etc/init.d/aria2 'procd_add_jail_mount_rw "$dir" "$config_dir" "$log"' section
}

if [ "$1" = "--patch-jail" ]; then
  patch_all_jails
  exit 0
fi

DRIVE="${1:-/mnt/External_Drive}"
DL="$DRIVE/Downloads"
STATE="$DRIVE/.downloadbox"

mount | grep -q " $DRIVE " || die "$DRIVE is not mounted. Plug in the drive first."
[ -x /etc/init.d/transmission ] || die "transmission-daemon is not installed."
[ -x /etc/init.d/aria2 ] || die "aria2 is not installed."

ask_password() { # $1 = prompt; prints the password (empty if not interactive or left blank)
  [ -t 0 ] || return 0
  printf '%s (leave empty to keep the current one): ' "$1" >&2
  read -rs pw; echo >&2       # -s: don't echo (BusyBox ash supports it; there's no stty)
  printf '%s' "$pw"
}

echo "== Folders on $DRIVE"
mkdir -p "$DL/Transmission" "$DL/aria2" "$STATE/transmission" "$STATE/aria2"
chmod 777 "$DL" "$DL/Transmission" "$DL/aria2" "$STATE" "$STATE/transmission" "$STATE/aria2"

echo "== Sandbox: let both services see all of $DRIVE"
patch_all_jails

echo "== Transmission"
T=transmission.@transmission[0]
uci set $T.enabled='1'
uci set $T.config_dir="$STATE/transmission"
uci set $T.download_dir="$DL/Transmission"
uci set $T.incomplete_dir_enabled='false'
uci set $T.rename_partial_files='true'          # unfinished files end in .part
uci set $T.cache_size_mb='16'                   # fewer, larger disk writes (512 MB RAM)
uci set $T.umask='0'                            # files readable/writable by your SMB/FTP user
uci set $T.utp_enabled='false'                  # uTP throttles itself on this CPU: 1.95 -> 7.1 MB/s without it
uci set $T.preallocation='0'                    # don't write out whole files first (blocks the web UI for minutes)
uci set $T.jail_rw_dirs="$DRIVE"               # allow saving anywhere on the drive
uci set $T.rpc_enabled='true'
uci set $T.rpc_port='9091'
uci set $T.rpc_authentication_required='true'
[ -n "$(uci -q get $T.rpc_username)" ] || uci set $T.rpc_username='admin'
uci set $T.rpc_whitelist_enabled='true'         # LAN only
uci set $T.rpc_whitelist='127.0.0.1,192.168.*.*,10.*.*.*,172.16.*.*'
PW=$(ask_password "Transmission web UI password for user '$(uci get $T.rpc_username)'")
[ -n "$PW" ] && uci set $T.rpc_password="$PW"
[ -n "$(uci -q get $T.rpc_password)" ] || echo "   NOTE: no Transmission password set yet (LuCI: Services -> Transmission)."
uci commit transmission

echo "== aria2"
A=aria2.main
uci set $A.enabled='1'
uci set $A.user='aria2'
uci set $A.dir="$DL/aria2"
uci set $A.config_dir="$STATE/aria2"
uci set $A.jail_rw_dirs="$DRIVE"               # allow saving anywhere on the drive
uci set $A.file_allocation='none'
uci set $A.save_session_interval='30'
uci set $A.rpc_auth_method='token'
uci set $A.rpc_listen_port='6800'
uci -q delete $A.extra_settings || true
uci add_list $A.extra_settings='continue=true'
uci add_list $A.extra_settings='max-concurrent-downloads=3'
uci add_list $A.extra_settings='disk-cache=32M'
# aria2 isn't built with the CA bundle location; without this every https:// download fails
# with "unable to get local issuer certificate". Use the ca_certificate option (not
# extra_settings): the init script only mounts the file into aria2's jail via this option.
uci set $A.ca_certificate='/etc/ssl/certs/ca-certificates.crt'
PW=$(ask_password "aria2 RPC secret (entered in AriaNg)")
[ -n "$PW" ] && uci set $A.rpc_secret="$PW"
[ -n "$(uci -q get $A.rpc_secret)" ] || echo "   NOTE: no aria2 RPC secret set yet (LuCI: Services -> Aria2)."
uci commit aria2

echo "== Services: off at boot, started by the hot-plug script with the drive"
/etc/init.d/transmission disable 2>/dev/null || true
/etc/init.d/aria2 disable 2>/dev/null || true
/etc/init.d/transmission restart
/etc/init.d/aria2 restart

IP=$(uci -q get network.lan.ipaddr || true)
[ -n "$IP" ] || IP=$(ip -4 -o addr show br-lan 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | head -n 1)
echo
echo "Done. Web UIs (from your LAN):"
echo "  Transmission: http://$IP:9091/transmission/web/   (user: $(uci get $T.rpc_username))"
echo "  aria2 (AriaNg): http://$IP/ariang   -> AriaNg Settings -> RPC: $IP:6800, secret = your aria2 RPC secret"
echo "Downloads: $DL (also visible over SMB/FTP)"
