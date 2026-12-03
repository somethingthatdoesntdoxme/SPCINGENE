#!/usr/bin/env bash
# Space Invaders Infinity Gene - native Linux build (Steam Deck, Legion Go S, desktop Linux).
#
# Builds a self-contained SpaceInvadersIG-linux/ folder from YOUR copy of the XBLA package:
# the game, its libraries, your game data, DLC and saves all live inside it, so the folder
# can be copied to another x86-64 Linux machine (e.g. a Batocera box, see install-batocera.sh).
#
# Usage:
#   ./build-linux.sh --package /path/to/game.7z [--dlc dlc1.7z --dlc dlc2.7z] [options]
#
# Options:
#   --jobs N        parallel compile jobs (default: picked from your free RAM)
#   --container     always build inside a container (podman or docker)
#   --native        never use a container
#   --no-steam      don't add the game to Steam
#
# On SteamOS (or any system without Clang 20+), the build runs inside an Ubuntu 24.04
# container via podman (built into SteamOS) so nothing gets installed on the system itself.
# First run takes a while (it builds the ReXGlue SDK). Re-runs are quick.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEPS="$ROOT/deps"
SDK="$DEPS/rexglue-sdk"
TOOLS="$DEPS/360tools"
GAME="$ROOT/extracted"
PROJ="$ROOT/siig"
SDK_TAG="v0.8.0"
SDK_INSTALL="$SDK/out/install/linux-amd64"
SDK_PATCHES="$ROOT/patches/sdk"
DLC_DIR="$ROOT/dlc"
OUT="$ROOT/SpaceInvadersIG-linux"
IMAGE="spcingene-build:noble-1"

PACKAGE="" ; DLCS=() ; JOBS="" ; MODE="auto" ; ADD_STEAM=1 ; INSIDE=0
ORIG_ARGS=("$@")
while [[ $# -gt 0 ]]; do
  case "$1" in
    --package) PACKAGE="$2"; shift 2 ;;
    --dlc) DLCS+=("$2"); shift 2 ;;
    --jobs) JOBS="$2"; shift 2 ;;
    --container) MODE="container"; shift ;;
    --native) MODE="native"; shift ;;
    --no-steam) ADD_STEAM=0; shift ;;
    --inside-container) INSIDE=1; MODE="native"; shift ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1 (see --help)"; exit 1 ;;
  esac
done

step() { printf '\n=== %s ===\n' "$*"; }
die() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

[[ -n "$PACKAGE" || -f "$GAME/default.xex" ]] || die "Pass --package /path/to/the XBLA .7z (or the extracted package file)."
[[ -z "$PACKAGE" || -e "$PACKAGE" ]] || die "Package not found: $PACKAGE"

OS_ID="${SPCINGENE_HOST_OS:-$(. /etc/os-release 2>/dev/null; echo "${ID:-linux}")}"

# ---------------------------------------------------------------- toolchain
find_clang() {
  local c v
  for c in clang-22 clang-21 clang-20 clang; do
    command -v "$c" >/dev/null 2>&1 || continue
    v="$("$c" --version | sed -n 's/.*clang version \([0-9]*\).*/\1/p' | head -1)"
    if [[ -n "$v" && "$v" -ge 20 ]]; then echo "$c"; return 0; fi
  done
  return 1
}
have_toolchain() {
  find_clang >/dev/null && command -v cmake >/dev/null && command -v ninja >/dev/null &&
    command -v git >/dev/null && command -v python3 >/dev/null && command -v patchelf >/dev/null &&
    pkg-config --exists gtk+-3.0 x11 alsa libpulse 2>/dev/null
}

# ---------------------------------------------------------------- container mode
run_in_container() {
  local rt=""
  if command -v podman >/dev/null; then rt=podman; elif command -v docker >/dev/null; then rt=docker; fi
  [[ -n "$rt" ]] || die "No Clang 20+ toolchain here and no podman/docker to build in a container.
On Debian/Ubuntu:  sudo apt install clang-20 cmake ninja-build git python3-venv patchelf pkg-config \\
                   libgtk-3-dev libx11-dev libx11-xcb-dev libasound2-dev libpulse-dev libvulkan-dev
On Arch:           sudo pacman -S clang cmake ninja git python patchelf pkgconf gtk3 libx11 alsa-lib libpulse vulkan-headers"
  step "Building inside a container ($rt, Ubuntu 24.04)"
  if ! $rt image exists "$IMAGE" 2>/dev/null && ! $rt image inspect "$IMAGE" >/dev/null 2>&1; then
    echo "Preparing the build container (first time only, downloads ~1.5 GB)..."
    $rt build -t "$IMAGE" -f "$ROOT/tools/linux/Containerfile" "$ROOT/tools/linux"
  fi
  # Mount the repo and every input file's folder at the same paths inside.
  local mounts=(-v "$ROOT:$ROOT")
  local f d
  for f in "$PACKAGE" "${DLCS[@]}"; do
    [[ -n "$f" ]] || continue
    d="$(cd "$(dirname "$f")" && pwd)"
    [[ "$d" == "$ROOT"* ]] || mounts+=(-v "$d:$d:ro")
  done
  local user=()
  if [[ $rt == podman ]]; then user=(--userns=keep-id); else user=(-u "$(id -u):$(id -g)"); fi
  local args=() a
  for a in "${ORIG_ARGS[@]}"; do [[ "$a" == "--container" ]] || args+=("$a"); done
  $rt run --rm -i "${user[@]}" "${mounts[@]}" -w "$ROOT" -e HOME=/tmp -e SPCINGENE_HOST_OS="$OS_ID" "$IMAGE" \
    "$ROOT/build-linux.sh" "${args[@]}" --inside-container --no-steam
  post_build_host
  exit 0
}

# Steam shortcut + desktop entry (on the host, after a container build too).
post_build_host() {
  [[ -x "$OUT/play-controller.sh" ]] || return 0
  local apps="$HOME/.local/share/applications"
  mkdir -p "$apps"
  cat > "$apps/spcingene.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Space Invaders Infinity Gene
Comment=Native PC port (SPCINGENE)
Exec="$OUT/play-controller.sh"
Path=$OUT
Terminal=false
Categories=Game;
EOF
  echo "Added a menu entry (Games > Space Invaders Infinity Gene)."
  if [[ $ADD_STEAM == 1 ]] && command -v steamos-add-to-steam >/dev/null; then
    steamos-add-to-steam "$apps/spcingene.desktop" >/dev/null 2>&1 &&
      echo "Added to Steam - it shows up under Non-Steam in Game Mode." ||
      echo "Couldn't add to Steam automatically; add $OUT/play-controller.sh as a Non-Steam game."
  fi
}

if [[ $INSIDE == 0 ]]; then
  if [[ $MODE == container ]] || { [[ $MODE == auto ]] && { [[ $OS_ID == steamos ]] || ! have_toolchain; }; }; then
    run_in_container
  fi
fi

# ---------------------------------------------------------------- native build
step "Checking tools"
CC_BIN="$(find_clang)" || die "Clang 20 or newer not found (or use --container)."
CXX_BIN="${CC_BIN/clang/clang++}"
for t in cmake ninja git python3 patchelf; do command -v $t >/dev/null || die "$t not found."; done
"$CC_BIN" --version | head -1

# Parallel jobs: the generated C++ files are huge, so allow ~2.5 GB of RAM per compile job.
if [[ -z "$JOBS" ]]; then
  mem_kb="$(awk '/MemAvailable/ {print $2}' /proc/meminfo)"
  JOBS=$(( mem_kb / 2500000 ))
  cpus="$(nproc)"
  (( JOBS > cpus )) && JOBS=$cpus
  (( JOBS < 1 )) && JOBS=1
fi
echo "Using $JOBS parallel compile jobs (change with --jobs N)."
export CMAKE_BUILD_PARALLEL_LEVEL="$JOBS"

# Python tools in a private venv (no system pip changes).
VENV="$DEPS/venv"
if [[ ! -x "$VENV/bin/python" ]]; then
  mkdir -p "$DEPS"
  python3 -m venv "$VENV" || die "python3 venv module missing (Debian/Ubuntu: apt install python3-venv)."
fi
PY="$VENV/bin/python"

# ---------------------------------------------------------------- SDK
if [[ ! -d "$SDK/.git" ]]; then
  step "Fetching ReXGlue SDK $SDK_TAG"
  git clone --branch "$SDK_TAG" --depth 1 --no-recurse-submodules https://github.com/rexglue/rexglue-sdk.git "$SDK"
fi
# Linux uses the Vulkan backend, which needs a few more than Windows.
for m in fmt spdlog snappy utfcpp xxHash simde tomlplusplus cli11 o1heap inja libmspack sdl3 tracy imgui FFmpeg \
         volk vulkan-headers vulkan-memory-allocator spirv-headers spirv-tools glslang; do
  [[ -e "$SDK/thirdparty/$m/.git" ]] || git -C "$SDK" submodule update --init --depth 1 "thirdparty/$m"
done

mapfile -t PATCH_FILES < <(ls "$SDK_PATCHES"/*.patch | sort)
WANT_STAMP="$(for p in "${PATCH_FILES[@]}"; do printf '%s %s\n' "$(sha256sum "$p" | cut -c1-16 | tr a-f A-F)" "$(basename "$p")"; done)"
APPLIED_STAMP="$SDK/spcingene-applied.txt"
if [[ "$(cat "$APPLIED_STAMP" 2>/dev/null)" != "$WANT_STAMP" ]]; then
  step "Patching ReXGlue SDK (${#PATCH_FILES[@]} patches)"
  git -C "$SDK" checkout -- .
  git -C "$SDK" clean -fdq -- src include cmake
  for p in "${PATCH_FILES[@]}"; do echo "  $(basename "$p")"; git -C "$SDK" apply --whitespace=nowarn "$p"; done
  printf '%s' "$WANT_STAMP" > "$APPLIED_STAMP"
fi
SDK_STAMP="$SDK_INSTALL/spcingene-patches.txt"
if [[ ! -x "$SDK_INSTALL/bin/rexglue" || "$(cat "$SDK_STAMP" 2>/dev/null)" != "$WANT_STAMP" ]]; then
  step "Building ReXGlue SDK (first time takes a while; updates are quicker)"
  ( cd "$SDK"
    cmake --preset linux-amd64 -DCMAKE_C_COMPILER="$CC_BIN" -DCMAKE_CXX_COMPILER="$CXX_BIN"
    cmake --build out/build/linux-amd64 --config Release
    cmake --install out/build/linux-amd64 --config Release )
  printf '%s' "$WANT_STAMP" > "$SDK_STAMP"
fi
REX="$SDK_INSTALL/bin/rexglue"

# ---------------------------------------------------------------- game files
if [[ ! -f "$GAME/default.xex" ]]; then
  step "Extracting game files"
  [[ -d "$TOOLS" ]] || git clone --depth 1 https://github.com/sp00nznet/360tools.git "$TOOLS"
  "$PY" -m pip install --quiet --disable-pip-version-check -r "$TOOLS/requirements.txt" py7zr
  STFS="$PACKAGE"
  if [[ "$PACKAGE" == *.7z ]]; then
    UNPACK="$DEPS/package"; rm -rf "$UNPACK"
    "$PY" -c "import py7zr,sys; py7zr.SevenZipFile(sys.argv[1]).extractall(sys.argv[2])" "$PACKAGE" "$UNPACK"
    STFS="$(find "$UNPACK" -type f -path '*/000D0000/*' | head -1)"
    [[ -n "$STFS" ]] || die "No XBLA package (.../000D0000/...) found inside $PACKAGE"
  fi
  "$PY" "$TOOLS/tools/extract_stfs.py" "$STFS" "$GAME"
  [[ -f "$GAME/default.xex" ]] || die "Extraction didn't produce default.xex - is this the right game package?"
fi

# ---------------------------------------------------------------- DLC
if [[ ${#DLCS[@]} -gt 0 ]]; then
  step "Adding DLC"
  mkdir -p "$DLC_DIR"
  "$PY" -m pip install --quiet --disable-pip-version-check py7zr
  for item in "${DLCS[@]}"; do
    [[ -e "$item" ]] || { echo "  skipping missing $item"; continue; }
    src="$item"
    if [[ "$item" == *.7z ]]; then
      src="$DEPS/dlc-unpack/$(basename "$item" .7z)"; rm -rf "$src"
      "$PY" -c "import py7zr,sys; py7zr.SevenZipFile(sys.argv[1]).extractall(sys.argv[2])" "$item" "$src"
    fi
    if [[ -f "$src" ]]; then pkgs=("$src"); else mapfile -t pkgs < <(find "$src" -type f -path '*/00000002/*'); fi
    for pkg in "${pkgs[@]}"; do cp -f "$pkg" "$DLC_DIR/"; echo "  added $(basename "$pkg")  (from $(basename "$item"))"; done
  done
  echo "DLC is installed into the game automatically the next time it starts."
fi

# ---------------------------------------------------------------- recompile + build
step "Recompiling PowerPC to C++"
( cd "$PROJ" && "$REX" codegen )

step "Building siig"
( cd "$PROJ"
  cmake --preset linux-amd64-release -DCMAKE_PREFIX_PATH="$SDK_INSTALL" \
    -DCMAKE_C_COMPILER="$CC_BIN" -DCMAKE_CXX_COMPILER="$CXX_BIN"
  cmake --build out/build/linux-amd64-release )

# ---------------------------------------------------------------- self-contained folder
step "Assembling SpaceInvadersIG-linux"
BUILD_DIR="$PROJ/out/build/linux-amd64-release"
mkdir -p "$OUT/lib" "$OUT/userdata"
cp -f "$BUILD_DIR/siig" "$OUT/siig"
cp -f "$SDK_INSTALL/lib/librexruntime.so" "$OUT/lib/"

# Bundle the libraries the game needs, except the ones that must come from the system:
# C/C++ runtime, graphics drivers, X11/Wayland, sound servers, D-Bus, fonts (same idea as
# AppImage's exclude list). This lets the folder run on other distros (SteamOS, Batocera).
EXCLUDE='^(linux-vdso|ld-linux|libc|libm|libdl|libpthread|librt|libresolv|libutil|libstdc\+\+|libgcc_s|libGL|libGLX|libGLdispatch|libEGL|libOpenGL|libvulkan|libdrm|libgbm|libX11|libX11-xcb|libxcb|libxcb-.*|libwayland-.*|libasound|libpulse|libpulse-simple|libpipewire-.*|libjack|libdbus-1|libsystemd|libudev|libfontconfig|libfreetype|libharfbuzz|libexpat|libz|libuuid|libgpg-error|libgcrypt|libcap|libselinux|libmount|libblkid)\.so'
bundle_deps() {
  ldd "$1" | awk '/=> \// {print $1, $3}' | while read -r name path; do
    [[ "$name" =~ $EXCLUDE ]] && continue
    [[ -e "$OUT/lib/$name" ]] && continue
    cp -fL "$path" "$OUT/lib/$name"
  done
}
LD_LIBRARY_PATH="$SDK_INSTALL/lib" bundle_deps "$OUT/siig"
patchelf --set-rpath '$ORIGIN/lib' "$OUT/siig"
for so in "$OUT"/lib/*.so*; do patchelf --set-rpath '$ORIGIN' "$so" 2>/dev/null || true; done
echo "  $(ls "$OUT/lib" | wc -l) libraries bundled ($(du -sh "$OUT/lib" | cut -f1))"

# Game data and DLC go inside the folder so it's portable.
rsync -a --delete "$GAME/" "$OUT/game/" 2>/dev/null || { rm -rf "$OUT/game"; cp -a "$GAME" "$OUT/game"; }
mkdir -p "$OUT/dlc"; [[ -d "$DLC_DIR" ]] && cp -f "$DLC_DIR"/* "$OUT/dlc/" 2>/dev/null || true
# Saves made by an earlier Windows/Linux build in this folder carry over.
[[ -d "$ROOT/userdata" && -z "$(ls -A "$OUT/userdata")" ]] && cp -a "$ROOT/userdata/." "$OUT/userdata/" || true

for f in play-controller.sh play-keyboard.sh install-batocera.sh; do
  install -m 755 "$ROOT/tools/linux/$f" "$OUT/$f"
done

# Default display settings: Handheld preset on SteamOS, Desktop elsewhere.
if [[ ! -f "$OUT/display.toml" ]]; then
  if [[ $OS_ID == steamos ]]; then
    PRESET=Handheld; RES=auto; MAX=1; FILTER=fsr; FAST=true; FULL=true
  else
    PRESET=Desktop; RES=auto; MAX=4; FILTER=cas; FAST=false; FULL=false
  fi
  cat > "$OUT/display.toml" <<EOF
# Written by the SPCINGENE Builder (Display settings). Edit here, or in game with F1 / Back+Start.
# preset = $PRESET
siig_resolution = "$RES"
siig_auto_scale_max = $MAX
present_effect = "$FILTER"
swap_post_effect = "none"
vsync = true
fullscreen = $FULL
siig_remember_window = true
siig_show_fps = false
siig_fast_render_targets = $FAST
readback_memexport = true
EOF
fi

step "Done"
echo "Run $OUT/play-controller.sh (or play-keyboard.sh)."
if [[ $INSIDE == 0 ]]; then post_build_host; fi
