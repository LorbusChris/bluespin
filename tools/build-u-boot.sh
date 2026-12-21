#!/usr/bin/env bash
# Build a device's U-Boot boot image from devices/<device>/build-aux/u-boot.env.
#
#   tools/build-u-boot.sh <device> <output.img>
#
# Needs an aarch64 C toolchain (native, or a cross compiler through
# CROSS_COMPILE, aarch64-linux-gnu- by default on other hosts), make, bison,
# flex, GnuTLS headers, xxd, python3-cryptography and mkbootimg; on Fedora:
#   dnf install git make bison flex gcc gnutls-devel openssl-devel xxd \
#       python3-cryptography android-tools
# (plus gcc-aarch64-linux-gnu binutils-aarch64-linux-gnu when cross-building).
set -euo pipefail

device=$1
output=$(realpath -m "$2")
repo=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=devices/fairphone-fp5/build-aux/u-boot.env
source "$repo/devices/$device/build-aux/u-boot.env"

if [ "$(uname -m)" != aarch64 ]; then
    export CROSS_COMPILE="${CROSS_COMPILE:-aarch64-linux-gnu-}"
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
git init -q "$work/u-boot"
cd "$work/u-boot"
git fetch -q --depth 1 https://github.com/u-boot/u-boot.git "$UBOOT_COMMIT"
git checkout -q FETCH_HEAD

# The build date U-Boot embeds is the commit's, so a rebuild of the same pin
# produces the same image.
SOURCE_DATE_EPOCH=$(git log -1 --format=%ct)
export SOURCE_DATE_EPOCH

# shellcheck disable=SC2086  # UBOOT_CONFIG is a list of config targets
make $UBOOT_CONFIG
# Host mkimage only needs OpenSSL to sign FIT images (and for Marvell's
# kwbimage, which selects it), neither of which this image uses, and it still
# links OpenSSL's ENGINE API, which current Fedora no longer ships. The
# target U-Boot is unaffected.
scripts/config --disable TOOLS_KWBIMAGE --disable TOOLS_LIBCRYPTO
make olddefconfig
make -j"$(nproc)"
gzip -n -c u-boot-nodtb.bin >u-boot-nodtb.bin.gz

# Android boot image v2 with the device tree beside the gzipped U-Boot, at
# the offsets the FP5's ABL expects (as pocketblue/u-boot-builder lays it
# out).
mkdir -p "$(dirname "$output")"
mkbootimg \
    --kernel u-boot-nodtb.bin.gz \
    --dtb "dts/upstream/src/arm64/${UBOOT_DEVICE_TREE}.dtb" \
    --pagesize 4096 --base 0x0 --kernel_offset 0x8000 \
    --ramdisk_offset 0x1000000 --tags_offset 0x100 --dtb_offset 0x1f00000 \
    --header_version 2 \
    -o "$output"

echo "U-Boot ${UBOOT_REF} (${UBOOT_COMMIT:0:12}) -> ${output}"
