#!/usr/bin/env bash
# ==============================================================================
# game-latency-run.sh
# Universal low-latency audio & system launch wrapper for Linux games
# Works with Steam (`game-latency-run %command%`), Lutris, Heroic, Wine/Proton,
# and native Linux games (FPS, rhythm games, emulators).
# ==============================================================================

set -u

usage() {
    cat <<'EOF'
Usage: game-latency-run [OPTIONS] -- <command> [args...]
       game-latency-run <command> [args...]

Steam Launch Options example:
  ~/.local/bin/game-latency-run %command%
  LATENCY_QUANTUM=32 ~/.local/bin/game-latency-run %command%

Environment overrides (also configurable in ~/.config/linux-audio-latency.conf):
  LATENCY_QUANTUM   PipeWire quantum in frames (default: 64; ultra: 32)
  LATENCY_RATE      Optional sample rate in Hz (default: auto/keep native, e.g. 48000 or 44100)
  LATENCY_NICE      Process nice value if permitted by limits.d (default: -11; set 0 to disable)
  LATENCY_POWER     Switch powerprofilesctl to performance while running (1=on, 0=off; default: 1)
  LATENCY_AMD_VR    Switch discrete AMD GPU to VR profile if writable via udev (1=on, 0=off; default: 1)
  LACT_GPU_ID       Optional LACT GPU ID (from `lact cli list`) to detach/reattach around AMD DPM switch
  AMD_DRM_DEV       Optional sysfs path override (e.g. /sys/class/drm/card1/device)
EOF
}

if [ "$#" -eq 0 ] || [ "$1" = "-h" ] || [ "$1" = "--help" ]; then
    usage
    exit 0
fi

if [ "$1" = "--" ]; then
    shift
fi

if [ "$#" -eq 0 ]; then
    echo "Error: missing game command." >&2
    usage >&2
    exit 1
fi

# 1. Preserve CLI environment overrides before sourcing optional user config
_CLI_QUANTUM="${LATENCY_QUANTUM-}"
_CLI_RATE="${LATENCY_RATE-}"
_CLI_NICE="${LATENCY_NICE-}"
_CLI_POWER="${LATENCY_POWER-}"
_CLI_AMD_VR="${LATENCY_AMD_VR-}"
_CLI_LACT_GPU_ID="${LACT_GPU_ID-}"
_CLI_AMD_DRM_DEV="${AMD_DRM_DEV-}"
_CLI_PW_LATENCY="${PIPEWIRE_LATENCY-}"
_CLI_PULSE_LATENCY="${PULSE_LATENCY_MSEC-}"
_CLI_PW_ALSA="${PIPEWIRE_ALSA-}"

CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/linux-audio-latency.conf"
if [ -r "$CONFIG_FILE" ]; then
    # shellcheck source=/dev/null
    . "$CONFIG_FILE"
fi

[ -n "$_CLI_QUANTUM" ] && LATENCY_QUANTUM="$_CLI_QUANTUM"
[ -n "$_CLI_RATE" ] && LATENCY_RATE="$_CLI_RATE"
[ -n "$_CLI_NICE" ] && LATENCY_NICE="$_CLI_NICE"
[ -n "$_CLI_POWER" ] && LATENCY_POWER="$_CLI_POWER"
[ -n "$_CLI_AMD_VR" ] && LATENCY_AMD_VR="$_CLI_AMD_VR"
[ -n "$_CLI_LACT_GPU_ID" ] && LACT_GPU_ID="$_CLI_LACT_GPU_ID"
[ -n "$_CLI_AMD_DRM_DEV" ] && AMD_DRM_DEV="$_CLI_AMD_DRM_DEV"

LATENCY_QUANTUM="${LATENCY_QUANTUM:-64}"
LATENCY_RATE="${LATENCY_RATE:-}"
LATENCY_NICE="${LATENCY_NICE:--11}"
LATENCY_POWER="${LATENCY_POWER:-1}"
LATENCY_AMD_VR="${LATENCY_AMD_VR:-1}"
LACT_GPU_ID="${LACT_GPU_ID:-}"
AMD_DRM_DEV="${AMD_DRM_DEV:-}"

# If caller explicitly passed PIPEWIRE_LATENCY="Q/R", derive quantum/rate from it
if [ -n "$_CLI_PW_LATENCY" ] && [[ "$_CLI_PW_LATENCY" == */* ]]; then
    [ -z "$_CLI_QUANTUM" ] && LATENCY_QUANTUM="${_CLI_PW_LATENCY%%/*}"
    [ -z "$_CLI_RATE" ] && LATENCY_RATE="${_CLI_PW_LATENCY##*/}"
fi

# Determine effective sample rate for env calculations (fall back to current PipeWire default or 48000)
detect_pw_rate() {
    local meta rate
    if command -v pw-metadata >/dev/null 2>&1; then
        meta=$(pw-metadata -n settings 2>/dev/null)
        rate=$(printf '%s\n' "$meta" | sed -n "s/.*key:'clock\.rate' value:'\([0-9]*\)'.*/\1/p" | head -1)
        if [ -n "$rate" ] && [ "$rate" -gt 0 ] 2>/dev/null; then
            printf '%s\n' "$rate"
            return
        fi
    fi
    printf '48000\n'
}

EFFECTIVE_RATE="${LATENCY_RATE:-$(detect_pw_rate)}"

# Auto-compute audio backend latency hints unless explicitly provided by caller
if [ -n "$_CLI_PW_LATENCY" ]; then
    export PIPEWIRE_LATENCY="$_CLI_PW_LATENCY"
else
    export PIPEWIRE_LATENCY="${LATENCY_QUANTUM}/${EFFECTIVE_RATE}"
fi

if [ -n "$_CLI_PULSE_LATENCY" ]; then
    export PULSE_LATENCY_MSEC="$_CLI_PULSE_LATENCY"
else
    # ~4 quantums in ms (min 5ms) keeps pipewire-pulse / Proton / Wine / SDL glitch-free yet responsive
    _calc_ms=$(( (LATENCY_QUANTUM * 4000 + EFFECTIVE_RATE - 1) / EFFECTIVE_RATE ))
    [ "$_calc_ms" -lt 5 ] && _calc_ms=5
    export PULSE_LATENCY_MSEC="$_calc_ms"
fi

if [ -n "$_CLI_PW_ALSA" ]; then
    export PIPEWIRE_ALSA="$_CLI_PW_ALSA"
else
    # S32_LE stereo = 8 bytes/frame -> period-bytes = quantum * 8, buffer-bytes = quantum * 16
    _period_bytes=$(( LATENCY_QUANTUM * 8 ))
    _buffer_bytes=$(( LATENCY_QUANTUM * 16 ))
    export PIPEWIRE_ALSA="{ alsa.format=S32_LE alsa.channels=2 alsa.buffer-bytes=${_buffer_bytes} alsa.period-bytes=${_period_bytes} }"
fi

# 2. Save current PipeWire metadata & apply temporary quantum/rate lock
PREV_FORCE_QUANTUM="0"
PREV_FORCE_RATE="0"
PW_LOCKED=0

if command -v pw-metadata >/dev/null 2>&1; then
    _pw_meta=$(pw-metadata -n settings 2>/dev/null)
    _q=$(printf '%s\n' "$_pw_meta" | sed -n "s/.*key:'clock\.force-quantum' value:'\([0-9]*\)'.*/\1/p" | head -1)
    _r=$(printf '%s\n' "$_pw_meta" | sed -n "s/.*key:'clock\.force-rate' value:'\([0-9]*\)'.*/\1/p" | head -1)
    [ -n "$_q" ] && PREV_FORCE_QUANTUM="$_q"
    [ -n "$_r" ] && PREV_FORCE_RATE="$_r"

    pw-metadata -n settings 0 clock.force-quantum "$LATENCY_QUANTUM" >/dev/null 2>&1
    if [ -n "$LATENCY_RATE" ]; then
        pw-metadata -n settings 0 clock.force-rate "$LATENCY_RATE" >/dev/null 2>&1
    fi
    PW_LOCKED=1
fi

# 3. CPU power profile (save previous profile instead of assuming 'balanced')
PREV_POWER_PROFILE=""
if [ "$LATENCY_POWER" = "1" ] && command -v powerprofilesctl >/dev/null 2>&1; then
    PREV_POWER_PROFILE=$(powerprofilesctl get 2>/dev/null || true)
    if [ -n "$PREV_POWER_PROFILE" ] && [ "$PREV_POWER_PROFILE" != "performance" ]; then
        powerprofilesctl set performance >/dev/null 2>&1 || true
    fi
fi

# 4. Optional discrete AMD GPU VR low-latency profile (picks largest-VRAM amdgpu card to skip iGPU)
select_amd_drm_dev() {
    local best_dev="" best_vram=-1 dev drv vram
    for dev in /sys/class/drm/card[0-9]*/device; do
        [ -d "$dev" ] || continue
        drv=$(basename "$(readlink -f "$dev/driver" 2>/dev/null)" 2>/dev/null || true)
        [ "$drv" = "amdgpu" ] || continue
        vram=0
        if [ -r "$dev/mem_info_vram_total" ]; then
            vram=$(cat "$dev/mem_info_vram_total" 2>/dev/null || echo 0)
        fi
        if [ "$vram" -gt "$best_vram" ] 2>/dev/null; then
            best_vram="$vram"
            best_dev="$dev"
        fi
    done
    printf '%s\n' "$best_dev"
}

AMD_CHANGED=0
if [ "$LATENCY_AMD_VR" = "1" ]; then
    [ -z "$AMD_DRM_DEV" ] && AMD_DRM_DEV=$(select_amd_drm_dev)
    if [ -n "$AMD_DRM_DEV" ] && [ -w "$AMD_DRM_DEV/power_dpm_force_performance_level" ]; then
        if [ -n "$LACT_GPU_ID" ] && command -v lact >/dev/null 2>&1; then
            lact cli --gpu-id "$LACT_GPU_ID" detach >/dev/null 2>&1 || true
        fi
        echo manual > "$AMD_DRM_DEV/power_dpm_force_performance_level" 2>/dev/null && \
            echo 4 > "$AMD_DRM_DEV/pp_power_profile_mode" 2>/dev/null && \
            AMD_CHANGED=1
    fi
fi

cleanup() {
    if [ "$PW_LOCKED" = "1" ]; then
        pw-metadata -n settings 0 clock.force-quantum "$PREV_FORCE_QUANTUM" >/dev/null 2>&1 || true
        if [ -n "$LATENCY_RATE" ]; then
            pw-metadata -n settings 0 clock.force-rate "$PREV_FORCE_RATE" >/dev/null 2>&1 || true
        fi
    fi
    if [ -n "$PREV_POWER_PROFILE" ] && [ "$PREV_POWER_PROFILE" != "performance" ]; then
        powerprofilesctl set "$PREV_POWER_PROFILE" >/dev/null 2>&1 || true
    fi
    if [ "$AMD_CHANGED" = "1" ] && [ -w "$AMD_DRM_DEV/power_dpm_force_performance_level" ]; then
        echo auto > "$AMD_DRM_DEV/power_dpm_force_performance_level" 2>/dev/null || true
        if [ -n "$LACT_GPU_ID" ] && command -v lact >/dev/null 2>&1; then
            lact cli --gpu-id "$LACT_GPU_ID" reattach >/dev/null 2>&1 || true
        fi
    fi
}
trap cleanup EXIT

# 5. Launch game (with optional negative nice via silent renice; never forces SCHED_FIFO on generic games)
if [ "$LATENCY_NICE" != "0" ] && command -v renice >/dev/null 2>&1; then
    (
        renice -n "$LATENCY_NICE" -p "$BASHPID" >/dev/null 2>&1 || true
        exec "$@"
    )
    exit $?
fi

"$@"
