#!/bin/bash
# ==============================================================================
# Build OpenWrt for JCOW414 inside Docker (macOS-safe, named volume)
#
# Usage:  bash build_in_docker.sh
# Output: The .trx file is copied to ./output/ when the build finishes.
# ==============================================================================

set -e

VOLUME_NAME="openwrt-jcow414-build"
CONTAINER_NAME="jcow414-builder"
IMAGE="ubuntu:22.04"
OUTPUT_DIR="$(cd "$(dirname "$0")" && pwd)/output"

echo "=== JioFiber JCOW414 OpenWrt Docker Build ==="
echo ""

# Create the named volume (case-sensitive, unlike macOS filesystem)
docker volume inspect "$VOLUME_NAME" >/dev/null 2>&1 \
  && echo "Volume '$VOLUME_NAME' already exists (reusing)." \
  || { docker volume create "$VOLUME_NAME"; echo "Created volume '$VOLUME_NAME'."; }

echo ""
echo "Starting build container... (this will take a while on the first run)"
echo ""

# Remove stale container if it exists
docker rm -f "$CONTAINER_NAME" 2>/dev/null || true

# Copy local files into the container via a temp path
# We mount the named volume at /build and the repo at /repo (read-only)
docker run \
  --name "$CONTAINER_NAME" \
  --platform linux/amd64 \
  -v "$VOLUME_NAME":/build \
  -v "$(cd "$(dirname "$0")" && pwd)":/repo:ro \
  "$IMAGE" \
  bash -c '
set -e

echo ">>> Installing build dependencies..."
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq \
  build-essential clang flex bison g++ gawk gettext git \
  libncurses-dev libssl-dev python3 python3-distutils \
  rsync unzip zlib1g-dev file wget ca-certificates \
  > /dev/null 2>&1
echo "    Done."

# Create a non-root build user (OpenWrt refuses to build as root)
if ! id builder >/dev/null 2>&1; then
  useradd -m -s /bin/bash builder
fi
chown -R builder:builder /build

su - builder -c '\''
set -e
cd /build

# Clone OpenWrt source (Airoha/EcoNet branch) if not already present
if [ ! -d "openwrt-jcow414/.git" ]; then
  echo ">>> Cloning OpenWrt source (airoha branch)..."
  git clone --depth=1 -b airoha https://github.com/Sirherobrine23/openwrt.git openwrt-jcow414
else
  echo ">>> OpenWrt source already cloned (reusing)."
fi

cd openwrt-jcow414

# Update and install feeds.
# Feeds are only updated on the first build (or when /repo/.force-feeds-update exists),
# so rebuilds only compile what changed instead of pulling new package versions.
if [ ! -d feeds/packages ] || [ -f /repo/.force-feeds-update ]; then
  echo ">>> Updating feeds..."
  ./scripts/feeds update -a
else
  echo ">>> Feeds already present (skipping update; create .force-feeds-update to force)."
fi
./scripts/feeds install -a

# Copy in the JCOW414 device tree
echo ">>> Installing JCOW414 device tree..."
cp /repo/openwrt/en7528-sercomm-jcow414.dts target/linux/econet/dts/

# Run the USB file-server config
echo ">>> Applying build configuration (OpenWrt-Vynex)..."
cp /repo/openwrt/setup_config_usb.sh .
bash setup_config_usb.sh

# Assemble the files baked into the image (OpenWrt copies ./files over the root filesystem):
# static overlay from openwrt/files, plus scripts kept in one place under files/.
echo ">>> Assembling image overlay (files/)..."
rm -rf files
cp -a /repo/openwrt/files files
mkdir -p files/etc/hotplug.d/block files/usr/sbin
install -m 0755 /repo/files/usb-fileserver/10-automount files/etc/hotplug.d/block/10-automount
install -m 0644 /repo/files/usb-fileserver/vsftpd.conf files/etc/vsftpd.conf
install -m 0755 /repo/files/download-box/setup-download-box.sh files/usr/sbin/setup-download-box
find files -type f | sort

# Verify key packages are enabled
echo ""
echo ">>> Config verification:"
grep -E "CONFIG_PACKAGE_(kmod-usb-storage|kmod-fs-ext4|block-mount|vsftpd|luci-app-samba4|kmod-fs-ksmbd|ksmbd-server|luci-app-ksmbd|transmission-daemon|transmission-web|luci-app-transmission|aria2|ariang|luci-app-aria2)=" .config || true
grep -E "^CONFIG_VERSION_(DIST|NUMBER)=" .config
echo ""

# Download sources
echo ">>> Downloading source tarballs..."
make download -j8 V=s 2>&1 | tail -5

# Build (use all cores)
NPROC=$(nproc)
echo ">>> Building with $NPROC cores... (this takes 1-3 hours)"
make -j"$NPROC" V=s 2>&1 | tee /build/make.log | tail -20

# Parallel builds occasionally hit a race; one more parallel attempt usually gets past it.
if [ ${PIPESTATUS[0]} -ne 0 ]; then
  echo ">>> Parallel build failed — retrying in parallel once..."
  make -j"$NPROC" V=s 2>&1 | tee /build/make.log | tail -20
  # Still failing: retry with -j1 for a clear error
  if [ ${PIPESTATUS[0]} -ne 0 ]; then
    echo ">>> Parallel build failed again — retrying single-threaded for diagnostics..."
    make -j1 V=s 2>&1 | tee /build/make.log | tail -50
  fi
fi

echo ""
echo ">>> Build complete. Listing output images:"
ls -lh bin/targets/econet/en7528/openwrt-*-jiofiber_jcow414-squashfs-* 2>/dev/null || echo "No images found (build may have failed)."
'\''
'

# Copy output images to the host
mkdir -p "$OUTPUT_DIR"
echo ""
echo ">>> Extracting images from container..."
docker cp "$CONTAINER_NAME":/build/openwrt-jcow414/bin/targets/econet/en7528/. "$OUTPUT_DIR/" 2>/dev/null \
  && echo "Images copied to: $OUTPUT_DIR/" \
  || echo "Could not copy images — check the build log above for errors."

echo ""
echo "=== Done ==="
