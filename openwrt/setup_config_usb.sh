#!/bin/bash
# ==============================================================================
# OpenWrt Build Configuration for Sercomm JioFiber JCOW414 — USB File Server
# Based on setup_config.sh by Anand (@Asjohn720)
# Adds: USB storage, ext4, block-mount, vsftpd, Samba4, disk utilities
# ==============================================================================

set -e

echo "=== Configuring OpenWrt for JioFiber JCOW414 (USB file server build) ==="

cat << 'EOF' > .config
# Target architecture & device
CONFIG_TARGET_econet=y
CONFIG_TARGET_econet_en7528=y
CONFIG_TARGET_econet_en7528_DEVICE_jiofiber_jcow414=y

# Web UI (LuCI) with SSL and Bootstrap theme
CONFIG_PACKAGE_luci=y
CONFIG_PACKAGE_luci-ssl=y
CONFIG_PACKAGE_luci-theme-bootstrap=y

# Custom distribution branding
CONFIG_IMAGEOPT=y
CONFIG_VERSIONOPT=y
CONFIG_VERSION_DIST="OpenWrt-Asjohn720"
CONFIG_VERSION_NUMBER="1.3-usb-dlbox"
CONFIG_VERSION_CODE="JCOW414"

# --- USB storage support ---
CONFIG_PACKAGE_kmod-usb-storage=y
CONFIG_PACKAGE_kmod-usb-storage-uas=y

# --- Filesystem support ---
CONFIG_PACKAGE_kmod-fs-ext4=y
CONFIG_PACKAGE_kmod-fs-ntfs3=y
CONFIG_PACKAGE_kmod-fs-exfat=y

# --- Block device / mount ---
CONFIG_PACKAGE_block-mount=y

# --- Disk utilities ---
CONFIG_PACKAGE_e2fsprogs=y
CONFIG_PACKAGE_blkid=y
CONFIG_PACKAGE_lsblk=y
CONFIG_PACKAGE_fdisk=y

# --- FTP server ---
CONFIG_PACKAGE_vsftpd=y

# --- Samba4 (read-write from macOS Finder) ---
# Kept as a fallback; disable its service when ksmbd is in use (both use port 445).
CONFIG_PACKAGE_luci-app-samba4=y

# --- ksmbd (in-kernel SMB server): NOT recommended, stopping it can crash the kernel (see docs/DEV-NOTES.md) ---
# luci-app-ksmbd pulls in ksmbd-server (ksmbd.adduser/addshare/control) and kmod-fs-ksmbd.
# ksmbd-hotplug is deliberately NOT included: it auto-shares drives read-only with guest access.
CONFIG_PACKAGE_kmod-fs-ksmbd=y
CONFIG_PACKAGE_ksmbd-server=y
CONFIG_PACKAGE_luci-app-ksmbd=y

# --- Download box: Transmission (BitTorrent) ---
# Web UI at http://<router>:9091/transmission/web/ and a LuCI page (Services -> Transmission).
CONFIG_PACKAGE_transmission-daemon=y
CONFIG_PACKAGE_transmission-web=y
CONFIG_PACKAGE_luci-app-transmission=y

# --- Download box: aria2 (HTTP/HTTPS/FTP/BitTorrent/magnet) ---
# AriaNg web UI served by uhttpd at http://<router>/ariang, plus a LuCI page (Services -> Aria2).
# aria2 defaults: OpenSSL TLS, BitTorrent and JSON-RPC over WebSocket enabled.
CONFIG_PACKAGE_aria2=y
CONFIG_PACKAGE_ariang=y
CONFIG_PACKAGE_luci-app-aria2=y

# --- User management ---
CONFIG_PACKAGE_shadow-useradd=y
EOF

make defconfig

echo ""
echo "=== Configuration generated (USB file server) ==="
echo "Verify with: grep -cE 'kmod-usb-storage|kmod-fs-ext4|block-mount|vsftpd|samba4' .config"
echo "You can now run: make download -j8 && make -j\$(nproc)"
