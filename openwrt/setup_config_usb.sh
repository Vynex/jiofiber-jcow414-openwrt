#!/bin/bash
# ==============================================================================
# OpenWrt-Vynex build configuration for the Sercomm JioFiber JCOW414
# (USB NAS + download box). Maintained by @Vynex.
# Based on setup_config.sh from the original JCOW414 port by Anand (@Asjohn720).
# Adds: USB storage, NTFS/ext4/exFAT, block-mount, disk utilities, vsftpd, Samba4,
#       Transmission and aria2 (+ AriaNg).
# Files under openwrt/files/ (assembled by build_in_docker.sh) are baked into the image.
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

# Distribution branding and links (shown in LuCI, /etc/os-release, the login banner and image names).
# Version follows semver: MAJOR.MINOR.PATCH.
CONFIG_IMAGEOPT=y
CONFIG_VERSIONOPT=y
CONFIG_VERSION_DIST="OpenWrt-Vynex"
CONFIG_VERSION_NUMBER="1.3.0"
CONFIG_VERSION_CODE="JCOW414"
CONFIG_VERSION_HOME_URL="https://github.com/Vynex/jiofiber-jcow414-openwrt"
CONFIG_VERSION_SUPPORT_URL="https://github.com/Vynex/jiofiber-jcow414-openwrt/issues"
CONFIG_VERSION_BUG_URL="https://github.com/Vynex/jiofiber-jcow414-openwrt/issues"
CONFIG_VERSION_FIRMWARE_URL="https://github.com/Vynex/jiofiber-jcow414-openwrt/releases"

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

# --- Samba4 (SMB file sharing, works with macOS Finder and Windows) ---
# ksmbd was removed in 1.3.0: stopping it crashed the kernel (see docs/DEV-NOTES.md).
CONFIG_PACKAGE_luci-app-samba4=y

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
echo "=== Configuration generated (OpenWrt-Vynex) ==="
echo "Verify with: grep -cE 'kmod-usb-storage|kmod-fs-ext4|block-mount|vsftpd|samba4' .config"
echo "You can now run: make download -j8 && make -j\$(nproc)"
