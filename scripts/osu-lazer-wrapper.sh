#!/usr/bin/env bash
# ==============================================================================
# osu-lazer-wrapper.sh
# Low-latency launch wrapper for osu!lazer on Linux (PipeWire + BASS + safe RT)
# ==============================================================================

set -u

# 1. Preserve CLI overrides before loading optional ~/.config/linux-audio-latency.conf
_CLI_QUANTUM="${LATENCY_QUANTUM-}"
_CLI_RATE="${LATENCY_RATE-}"
_CLI_POWER="${LATENCY_POWER-}"
_CLI_AMD_VR="${LATENCY_AMD_VR-}"
_CLI_LACT_GPU_ID="${LACT_GPU_ID-}"
_CLI_AMD_DRM_DEV="${AMD_DRM_DEV-}"
_CLI_PW_LATENCY="${PIPEWIRE_LATENCY-}"
_CLI_PW_ALSA="${PIPEWIRE_ALSA-}"
_CLI_BASS_PERIOD="${OSU_TEMP_TESTING_BASS_CONFIG_DEV_PERIOD-}"

CONFIG_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/linux-audio-latency.conf"
if [ -r "$CONFIG_FILE" ]; then
    # shellcheck source=/dev/null
    . "$CONFIG_FILE"
fi

[ -n "$_CLI_QUANTUM" ] && LATENCY_QUANTUM="$_CLI_QUANTUM"
[ -n "$_CLI_RATE" ] && LATENCY_RATE="$_CLI_RATE"
[ -n "$_CLI_POWER" ] && LATENCY_POWER="$_CLI_POWER"
[ -n "$_CLI_AMD_VR" ] && LATENCY_AMD_VR="$_CLI_AMD_VR"
[ -n "$_CLI_LACT_GPU_ID" ] && LACT_GPU_ID="$_CLI_LACT_GPU_ID"
[ -n "$_CLI_AMD_DRM_DEV" ] && AMD_DRM_DEV="$_CLI_AMD_DRM_DEV"

# Safe universal default is 64 frames (zero crackling on onboard HDA & laptops).
# Set LATENCY_QUANTUM=32 (or install with `--preset ultra`) for ~5.1ms USB / ~2-3ms HDA.
LATENCY_QUANTUM="${LATENCY_QUANTUM:-64}"
LATENCY_RATE="${LATENCY_RATE:-44100}"
LATENCY_POWER="${LATENCY_POWER:-1}"
LATENCY_AMD_VR="${LATENCY_AMD_VR:-1}"
LACT_GPU_ID="${LACT_GPU_ID:-}"
AMD_DRM_DEV="${AMD_DRM_DEV:-}"
OSU_BIN="${OSU_BIN:-}"
OSU_RT_PRIO="${OSU_RT_PRIO:-75}"

# Honor direct PIPEWIRE_LATENCY="Q/R" overrides (e.g. PIPEWIRE_LATENCY="32/88200")
if [ -n "$_CLI_PW_LATENCY" ] && [[ "$_CLI_PW_LATENCY" == */* ]]; then
    [ -z "$_CLI_QUANTUM" ] && LATENCY_QUANTUM="${_CLI_PW_LATENCY%%/*}"
    [ -z "$_CLI_RATE" ] && LATENCY_RATE="${_CLI_PW_LATENCY##*/}"
fi

# Auto-compute BASS, PipeWire, and pipewire-alsa byte sizing from quantum/rate
export OSU_TEMP_TESTING_BASS_CONFIG_DEV_PERIOD="${_CLI_BASS_PERIOD:--${LATENCY_QUANTUM}}"
export PIPEWIRE_LATENCY="${_CLI_PW_LATENCY:-${LATENCY_QUANTUM}/${LATENCY_RATE}}"

if [ -n "$_CLI_PW_ALSA" ]; then
    export PIPEWIRE_ALSA="$_CLI_PW_ALSA"
else
    # S32_LE stereo = 8 bytes/frame -> 1:1 period with quantum, 2x double-buffer
    _period_bytes=$(( LATENCY_QUANTUM * 8 ))
    _buffer_bytes=$(( LATENCY_QUANTUM * 16 ))
    export PIPEWIRE_ALSA="{ alsa.format=S32_LE alsa.channels=2 alsa.buffer-bytes=${_buffer_bytes} alsa.period-bytes=${_period_bytes} }"
fi

SELF_REAL=$(readlink -f "$0" 2>/dev/null || printf '%s' "$0")

# Find real `osu-lazer` binary in PATH while skipping symlinks to this wrapper (prevents infinite recursion)
find_path_osu_lazer() {
    local dir cand cand_real
    local IFS=':'
    for dir in $PATH; do
        cand="${dir}/osu-lazer"
        if [ -x "$cand" ] && [ ! -d "$cand" ]; then
            cand_real=$(readlink -f "$cand" 2>/dev/null || printf '%s' "$cand")
            if [ "$cand_real" != "$SELF_REAL" ]; then
                printf '%s\n' "$cand"
                return 0
            fi
        fi
    done
    return 1
}

launch_osu() {
    local sys_bin=""
    if [ -n "$OSU_BIN" ]; then
        exec "$OSU_BIN" "$@"
    elif sys_bin=$(find_path_osu_lazer); then
        exec "$sys_bin" "$@"
    elif [ -x "$HOME/.local/bin/osu.AppImage" ]; then
        exec "$HOME/.local/bin/osu.AppImage" "$@"
    elif command -v flatpak >/dev/null 2>&1 && flatpak info sh.ppy.osu >/dev/null 2>&1; then
        exec flatpak run \
            --env=OSU_TEMP_TESTING_BASS_CONFIG_DEV_PERIOD="$OSU_TEMP_TESTING_BASS_CONFIG_DEV_PERIOD" \
            --env=PIPEWIRE_LATENCY="$PIPEWIRE_LATENCY" \
            --env=PIPEWIRE_ALSA="$PIPEWIRE_ALSA" \
            sh.ppy.osu "$@"
    else
        echo "Error: osu!lazer binary not found. Set OSU_BIN=/path/to/osu.AppImage" >&2
        return 1
    fi
}

# 2. If osu! is already running, forward URI/beatmap args directly without touching active hooks
if pgrep -x 'osu!' >/dev/null 2>&1; then
    launch_osu "$@"
fi

# 3. OpenTabletDriver Auto-Management (Optional)
# Uncomment to start OpenTabletDriver on launch and stop it on exit if it was inactive:
# was_otd_active=$(systemctl --user is-active opentabletdriver.service 2>/dev/null || true)
# systemctl --user start opentabletdriver.service >/dev/null 2>&1 || true

# 4. Save & lock PipeWire Graph Clock Rate & Quantum
# Requires 44100 (or target rate) in PipeWire allowed-rates (see pipewire/10-rates.conf)
PREV_FORCE_QUANTUM="0"
PREV_FORCE_RATE="0"
PW_LOCKED=0

if command -v pw-metadata >/dev/null 2>&1; then
    _pw_meta=$(pw-metadata -n settings 2>/dev/null)
    _q=$(printf '%s\n' "$_pw_meta" | sed -n "s/.*key:'clock\.force-quantum' value:'\([0-9]*\)'.*/\1/p" | head -1)
    _r=$(printf '%s\n' "$_pw_meta" | sed -n "s/.*key:'clock\.force-rate' value:'\([0-9]*\)'.*/\1/p" | head -1)
    [ -n "$_q" ] && PREV_FORCE_QUANTUM="$_q"
    [ -n "$_r" ] && PREV_FORCE_RATE="$_r"

    pw-metadata -n settings 0 clock.force-rate "$LATENCY_RATE" >/dev/null 2>&1 || true
    pw-metadata -n settings 0 clock.force-quantum "$LATENCY_QUANTUM" >/dev/null 2>&1 || true
    PW_LOCKED=1
fi

# 5. CPU & Discrete AMD GPU Low-Latency Power Profile Automation
PREV_POWER_PROFILE=""
if [ "$LATENCY_POWER" = "1" ] && command -v powerprofilesctl >/dev/null 2>&1; then
    PREV_POWER_PROFILE=$(powerprofilesctl get 2>/dev/null || true)
    if [ -n "$PREV_POWER_PROFILE" ] && [ "$PREV_POWER_PROFILE" != "performance" ]; then
        powerprofilesctl set performance >/dev/null 2>&1 || true
    fi
fi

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

RT_PID=""
cleanup() {
    [ -n "$RT_PID" ] && kill "$RT_PID" 2>/dev/null || true
    if [ "$PW_LOCKED" = "1" ]; then
        pw-metadata -n settings 0 clock.force-quantum "$PREV_FORCE_QUANTUM" >/dev/null 2>&1 || true
        pw-metadata -n settings 0 clock.force-rate "$PREV_FORCE_RATE" >/dev/null 2>&1 || true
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
    # if [ "${was_otd_active:-}" != "active" ]; then
    #     systemctl --user stop opentabletdriver.service >/dev/null 2>&1 || true
    # fi
}
trap cleanup EXIT

# 6. Realtime Audio Thread Boosting & Process Nice Priority
# Target for SCHED_FIFO: Native C BASS audio (Audio*:RR) and alsa-pipewire driver threads.
# Target for Nice -11: Whole osu! process (keeps managed .NET Update/Draw & GC threads balanced).
# CRITICAL: '-R' (SCHED_RESET_ON_FORK) is mandatory; NEVER boost managed .NET threads to SCHED_FIFO.
rt_boost() {
    local pid="" tid cls comm
    for _ in $(seq 60); do
        pid=$(pgrep -x 'osu!' | head -1)
        [ -n "$pid" ] && break
        sleep 1
    done
    [ -z "$pid" ] && return

    renice -n -11 -p "$pid" >/dev/null 2>&1 || true

    while kill -0 "$pid" 2>/dev/null; do
        while read -r tid cls comm; do
            case "$comm:$cls" in
                Audio*:RR|alsa-pipewire:*)
                    chrt -f -R -p "$OSU_RT_PRIO" "$tid" 2>/dev/null || true
                    ;;
            esac
        done < <(ps -L -o tid=,cls=,comm= -p "$pid" 2>/dev/null)
        sleep 5
    done
}
rt_boost &
RT_PID=$!

# 7. Launch osu!lazer in subshell so cleanup trap always runs on exit
( launch_osu "$@" )
