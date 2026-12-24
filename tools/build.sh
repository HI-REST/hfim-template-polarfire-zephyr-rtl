#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 HI-REST and the HFIM contributors
# SPDX-License-Identifier: MIT
#
# Build a Zephyr SMP application of this template for rocket4: Zephyr's own
# mpfs_icicle/polarfire/smp board, as the QEMU template
# (hfim-template-polarfire-zephyr-qemu) builds it, with the same 4-CPU
# config fragment, plus ../zephyr/rocket4.overlay (Rocket's harts 0 to 3,
# the console UART at 0x60000000, the board's other controllers off) and
# ../zephyr/rocket4.conf (boot hart 0, no GPIO, no I2C). The QEMU
# template's build is its tools/build_all.sh step 1 with this file's two
# extra inputs, and nothing of the HSS: rocket4's boot ROM sends every
# hart to 0x80000000, where this board links Zephyr's reset vector, so no
# firmware and no boot jump run before Zephyr. Output: build/<app>/zephyr.elf.
#
# It needs Zephyr 3.7.2 and the Zephyr SDK 0.16.8. With ZEPHYR_BASE unset
# it builds them into a Docker image (tools/Dockerfile.build, the QEMU
# template's file byte for byte, so the two templates share one image and
# one compiler; its comments name the QEMU template's build_all.sh and the
# HSS's xPack compiler, which this build does not use) and runs itself there. hfim run and hfim build call it that
# way, through `build:` in ../hfim.yaml.
#
# Usage:
#   ./build.sh [APP_DIR] [WORKDIR]
# or, with a toolchain of your own instead of the image:
#   ZEPHYR_BASE=<path to a zephyr checkout at v3.7.2> \
#   ZEPHYR_PYTHON=<python3 with west+pyelftools+pyyaml installed> \
#   ZEPHYR_SDK_INSTALL_DIR=<zephyr-sdk-0.16.8> \
#     ./build.sh [APP_DIR] [WORKDIR]
#
# With no arguments it builds benchmarks/zephyr_pi into build/zephyr_pi/.
# APP_DIR builds that Zephyr application into build/<its name>/, or into
# WORKDIR when given, with the same board, fragment, overlay and conf.
# In the Docker image only this repository is mounted, so APP_DIR and
# WORKDIR must be inside it there (a native build takes any path).
# HFIM_BUILD_CONTAINER names the build's container (default
# hfim_zephyr_build_<pid>).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"

if [ -z "${ZEPHYR_BASE:-}" ]; then
    command -v docker >/dev/null || {
        echo "FAIL: no ZEPHYR_BASE and no docker. Install Docker, or set ZEPHYR_BASE," \
             "ZEPHYR_PYTHON and ZEPHYR_SDK_INSTALL_DIR to a toolchain of your own."; exit 1; }
    TAG="$( (sha256sum "$HERE/Dockerfile.build" 2>/dev/null || shasum -a 256 "$HERE/Dockerfile.build") | cut -c1-12)"
    IMAGE="hfim-polarfire-zephyr-build:$TAG"
    # linux/amd64 on every host, emulated on an arm64 one: the image is
    # identified by its Dockerfile alone, so its compiler must be the same
    # binary wherever it is built.
    PLATFORM=linux/amd64
    if [ "$(docker image inspect -f '{{.Os}}/{{.Architecture}}' "$IMAGE" 2>/dev/null)" != "$PLATFORM" ]; then
        echo "=== building the toolchain image $IMAGE for $PLATFORM (once; several minutes) ==="
        docker build --platform "$PLATFORM" -t "$IMAGE" -f "$HERE/Dockerfile.build" "$HERE"
    fi
    ARGS=()
    for a in "$@"; do
        p="$(cd "$(dirname "$a")" 2>/dev/null && pwd)/$(basename "$a")"
        case "$p" in
            "$ROOT"/*) ARGS+=("$p") ;;
            *) echo "FAIL: $a is outside $ROOT, the only directory the build image mounts;" \
                    "put it inside the repository, or build natively (ZEPHYR_BASE)"; exit 1 ;;
        esac
    done
    exec docker run --rm --name "${HFIM_BUILD_CONTAINER:-hfim_zephyr_build_$$}" \
        --platform "$PLATFORM" -u "$(id -u):$(id -g)" -e HOME=/tmp \
        -v "$ROOT:$ROOT" -w "$ROOT" "$IMAGE" "$HERE/build.sh" ${ARGS[@]+"${ARGS[@]}"}
fi

ZEPHYR_PYTHON="${ZEPHYR_PYTHON:?set ZEPHYR_PYTHON to a python3 with west+pyelftools+pyyaml}"
: "${ZEPHYR_SDK_INSTALL_DIR:?set ZEPHYR_SDK_INSTALL_DIR to the Zephyr SDK 0.16.8}"
export ZEPHYR_TOOLCHAIN_VARIANT=zephyr

SAMPLE_DIR="$(cd "${1:-$ROOT/benchmarks/zephyr_pi}" && pwd)"
WORKDIR="${2:-$ROOT/build/$(basename "$SAMPLE_DIR")}"
mkdir -p "$WORKDIR"

# The ELF must not depend on where this repository sits: hfim keys a
# Golden by its content, so a path written into it (DWARF, __FILE__) gives
# every checkout its own Golden of the same program. Every compile maps
# this repository's root to ".", the Zephyr tree to "zephyr" and the SDK
# to "zephyr-sdk" (a later map wins where trees nest); the assembler reads
# --debug-prefix-map, not gcc's -ffile-prefix-map. The same maps as the
# QEMU template's build, so the two ELFs differ only where the inputs do.
PREFIX_MAP="-ffile-prefix-map=$ROOT=. -Wa,--debug-prefix-map=$ROOT=."
_map_out() {  # _map_out <dir> <name>
    [ -n "$1" ] && [ -d "$1" ] || return 0
    local d; d="$(cd "$1" && pwd)"
    PREFIX_MAP="$PREFIX_MAP -ffile-prefix-map=$d=$2 -Wa,--debug-prefix-map=$d=$2"
}
_map_out "$ZEPHYR_BASE" zephyr
_map_out "${ZEPHYR_SDK_INSTALL_DIR:-}" zephyr-sdk
# Nothing time-dependent either: anything that stamps a date reads
# SOURCE_DATE_EPOCH, here the time of this repository's last commit.
export SOURCE_DATE_EPOCH="${SOURCE_DATE_EPOCH:-$(git -C "$ROOT" log -1 --format=%ct 2>/dev/null || echo 0)}"
export LC_ALL=C TZ=UTC

echo "=== Zephyr SMP build for rocket4 ($SAMPLE_DIR) ==="
ZEPHYR_BUILD="$WORKDIR/zephyr_build"
cmake -B "$ZEPHYR_BUILD" -S "$SAMPLE_DIR" -GNinja \
    -DBOARD=mpfs_icicle/polarfire/smp \
    -DPython3_EXECUTABLE="$ZEPHYR_PYTHON" \
    "-DEXTRA_CONF_FILE=$ROOT/zephyr/smp_4cpu.conf;$ROOT/zephyr/rocket4.conf" \
    -DEXTRA_DTC_OVERLAY_FILE="$ROOT/zephyr/rocket4.overlay" \
    -DEXTRA_CFLAGS="$PREFIX_MAP" -DEXTRA_AFLAGS="$PREFIX_MAP" \
    ${ZEPHYR_MODULES+"-DZEPHYR_MODULES=$ZEPHYR_MODULES"}
ninja -j"${HFIM_BUILD_JOBS:-$(nproc)}" -C "$ZEPHYR_BUILD"

ELF="$ZEPHYR_BUILD/zephyr/zephyr.elf"
ENTRY="$(LC_ALL=C readelf -h "$ELF" | awk '/Entry point/{print $NF}')"
[ "$ENTRY" = "0x80000000" ] || { echo "FAIL: unexpected Zephyr entry point $ENTRY (expected 0x80000000, where rocket4's boot ROM jumps)"; exit 1; }
# Zephyr's CPU i must be hart i (target_core i): the boot hart is 0.
grep -qx 'CONFIG_RV_BOOT_HART=0' "$ZEPHYR_BUILD/zephyr/.config" \
    || { echo "FAIL: CONFIG_RV_BOOT_HART is not 0 in $ZEPHYR_BUILD/zephyr/.config"; exit 1; }
cp "$ELF" "$WORKDIR/zephyr.elf"
# Zephyr leaves links into ZEPHYR_BASE (misc/generated/syscalls_links).
# Built in the image they point at its /opt/zephyr, which the host does
# not have; they serve only the compile.
find "$ZEPHYR_BUILD" -type l -lname "$ZEPHYR_BASE/*" -delete
echo "built: $WORKDIR/zephyr.elf (entry $ENTRY)"
