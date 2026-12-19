#!/usr/bin/env bash
# ==============================================================================
# audio-latency-doctor.sh
# Universal diagnostic & verification tool for Linux gaming audio & display latency
# Usage: ./scripts/audio-latency-doctor.sh [optional_process_name]
# ==============================================================================

set -u

TARGET_PROC="${1:-osu!}"

BOLD="\033[1m"
GREEN="\033[32m"
YELLOW="\033[33m"
RED="\033[31m"
BLUE="\033[34m"
RESET="\033[0m"

echo -e "${BOLD}${BLUE}=== Linux Low-Latency Gaming Audio & Display Doctor ===${RESET}\n"

# 1. Realtime & Nice Scheduling Limits
echo -e "${BOLD}[1] Checking Realtime & Nice Scheduling Limits...${RESET}"
rt_limit=$(ulimit -r 2>/dev/null || echo 0)
nice_limit=$(ulimit -e 2>/dev/null || echo 0)
if [ "$rt_limit" -ge 75 ] 2>/dev/null; then
    echo -e "  ${GREEN}✓ Realtime priority limit (ulimit -r):${RESET} $rt_limit (>= 75, OK)"
else
    echo -e "  ${YELLOW}⚠ Realtime limit is $rt_limit.${RESET} Install system/99-realtime.conf (or distro realtime-privileges package)."
fi
if [ "$nice_limit" -ge 31 ] 2>/dev/null; then
    echo -e "  ${GREEN}✓ Nice priority limit (ulimit -e):${RESET} $nice_limit (Allows Nice <= -11, OK)"
else
    echo -e "  ${YELLOW}ℹ Nice limit is $nice_limit.${RESET} Negative renice (-11) requires limits.d configuration (nice -15)."
fi

# 2. PipeWire & WirePlumber Status
echo -e "\n${BOLD}[2] Checking PipeWire & WirePlumber Status...${RESET}"
fquant=0
if command -v pw-metadata >/dev/null 2>&1; then
    meta=$(pw-metadata -n settings 2>/dev/null || true)
    rate=$(printf '%s\n' "$meta" | sed -n "s/.*key:'clock\.force-rate' value:'\([^']*\)'.*/\1/p" | head -1)
    default_rate=$(printf '%s\n' "$meta" | sed -n "s/.*key:'clock\.rate' value:'\([^']*\)'.*/\1/p" | head -1)
    allowed=$(printf '%s\n' "$meta" | sed -n "s/.*key:'clock\.allowed-rates' value:'\([^']*\)'.*/\1/p" | head -1)
    fquant=$(printf '%s\n' "$meta" | sed -n "s/.*key:'clock\.force-quantum' value:'\([^']*\)'.*/\1/p" | head -1)
    quantum=$(printf '%s\n' "$meta" | sed -n "s/.*key:'clock\.quantum' value:'\([^']*\)'.*/\1/p" | head -1)
    min_quant=$(printf '%s\n' "$meta" | sed -n "s/.*key:'clock\.min-quantum' value:'\([^']*\)'.*/\1/p" | head -1)
    echo -e "  ${GREEN}✓ PipeWire settings:${RESET} default-rate=${default_rate:-48000}, force-rate=${rate:-0 (auto)}, force-quantum=${fquant:-0 (auto)}, default-quantum=${quantum:-1024}, min-quantum=${min_quant:-32}"
    echo -e "  ${BLUE}ℹ Allowed rates:${RESET} ${allowed:-unknown}"
    if [ -n "$allowed" ] && ! printf '%s\n' "$allowed" | grep -q '44100'; then
        echo -e "  ${YELLOW}⚠ 44100 Hz is not in clock.allowed-rates.${RESET} Install pipewire/10-rates.conf so 44.1kHz games (like osu!) avoid resampling."
    fi
else
    echo -e "  ${RED}✗ pw-metadata not found (is PipeWire installed?).${RESET}"
fi

if command -v wpctl >/dev/null 2>&1; then
    duck=$(wpctl settings 2>/dev/null | awk '
        /^- Id: linking\.role-based\.duck-level$/ { in_blk=1; next }
        in_blk && /^$/ { exit }
        in_blk && /^[[:space:]]*Value:/ { val=$2 }
        in_blk && /^[[:space:]]*Default:/ { def=$2 }
        END { if (val != "") print val; else if (def != "") print def }
    ')
    if [ -n "$duck" ]; then
        if awk "BEGIN {exit !($duck >= 0.99)}" 2>/dev/null; then
            echo -e "  ${GREEN}✓ WirePlumber call ducking:${RESET} disabled (duck-level=$duck)"
        else
            echo -e "  ${YELLOW}⚠ WirePlumber call ducking active (duck-level=$duck).${RESET} Discord/voice calls lower game volume. Install wireplumber/52-disable-ducking.conf."
        fi
    fi
fi

# 3. CPU Power Mode & Kernel Scheduler
echo -e "\n${BOLD}[3] Checking CPU Power Mode & Kernel Scheduler...${RESET}"
if command -v powerprofilesctl >/dev/null 2>&1; then
    profile=$(powerprofilesctl get 2>/dev/null || echo "unknown")
    if [ "$profile" = "performance" ]; then
        echo -e "  ${GREEN}✓ CPU Profile:${RESET} performance (C-state latency minimized)"
    else
        echo -e "  ${YELLOW}ℹ CPU Profile:${RESET} $profile (Wrapper switches to 'performance' while gaming)"
    fi
elif [ -r /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference ]; then
    epp=$(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null || echo "unknown")
    echo -e "  ${BLUE}ℹ CPU EPP:${RESET} $epp"
elif [ -r /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor ]; then
    gov=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo "unknown")
    echo -e "  ${BLUE}ℹ CPU Governor:${RESET} $gov"
fi

if [ -r /sys/kernel/sched_ext/state ] && [ "$(cat /sys/kernel/sched_ext/state 2>/dev/null)" = "enabled" ]; then
    scx_ops=$(cat /sys/kernel/sched_ext/root/ops 2>/dev/null || echo "enabled")
    echo -e "  ${GREEN}✓ sched-ext scheduler:${RESET} ${scx_ops} (Active)"
else
    echo -e "  ${BLUE}ℹ Kernel scheduler:${RESET} Standard EEVDF / BORE (sched-ext not active)"
fi

# 4. ALSA Hardware Ring Buffer Delay (Distinguishes Onboard PCIe HDA vs USB Audio)
echo -e "\n${BOLD}[4] Inspecting ALSA Hardware Ring Buffer Delay...${RESET}"
found_card=0
has_hda_active=0
has_usb_audio=0

for card_sys in /sys/class/sound/card[0-9]*; do
    [ -e "$card_sys/device/driver" ] || continue
    drv=$(basename "$(readlink -f "$card_sys/device/driver" 2>/dev/null)" 2>/dev/null || true)
    [ "$drv" = "snd-usb-audio" ] && has_usb_audio=1
done

for status_file in /proc/asound/card*/pcm*p/sub*/status; do
    [ -r "$status_file" ] || continue
    state=$(awk '/^state:/ {print $2; exit}' "$status_file" 2>/dev/null || true)
    [ "$state" = "RUNNING" ] || continue

    card_dir=$(dirname "$status_file")
    card_num=$(printf '%s\n' "$status_file" | sed -n 's|.*/card\([0-9]*\)/.*|\1|p')
    card_drv="unknown"
    if [ -n "$card_num" ] && [ -e "/sys/class/sound/card${card_num}/device/driver" ]; then
        card_drv=$(basename "$(readlink -f "/sys/class/sound/card${card_num}/device/driver" 2>/dev/null)" 2>/dev/null || echo "unknown")
    fi
    card_label="$card_drv"
    case "$card_drv" in
        snd-usb-audio) card_label="USB Audio (snd-usb-audio)"; has_usb_audio=1 ;;
        snd_hda_intel|snd-hda-intel) card_label="Onboard PCIe HDA (snd_hda_intel)"; has_hda_active=1 ;;
        sof-*) card_label="Onboard SOF Audio ($card_drv)" ;;
    esac

    delay=$(awk '/^delay/ {print $NF; exit}' "$status_file" 2>/dev/null || true)
    appl_ptr=$(awk '/^appl_ptr/ {print $NF; exit}' "$status_file" 2>/dev/null || true)
    hw_ptr=$(awk '/^hw_ptr/ {print $NF; exit}' "$status_file" 2>/dev/null || true)
    rate=$(awk '/^rate:/ {sub(/\(.*/, "", $2); print $2; exit}' "$card_dir/hw_params" 2>/dev/null || true)
    period=$(awk '/^period_size:/ {print $2; exit}' "$card_dir/hw_params" 2>/dev/null || true)
    buf_size=$(awk '/^buffer_size:/ {print $2; exit}' "$card_dir/hw_params" 2>/dev/null || true)

    if [ -n "$delay" ] && [ -n "$rate" ] && [ "$rate" -gt 0 ] 2>/dev/null; then
        delay_ms=$(awk "BEGIN {printf \"%.2f\", $delay / ($rate / 1000)}")
        ring_fill=$(( appl_ptr - hw_ptr ))
        found_card=1
        echo -e "  ${BLUE}Device:${RESET} $card_dir  [${card_label}]"
        echo -e "  Rate: ${rate}Hz | Period: ${period:-?} | Buffer: ${buf_size:-?} | Ring Fill (appl-hw): ${ring_fill} samples"

        if [ "$card_drv" = "snd-usb-audio" ]; then
            if awk "BEGIN {exit !($delay_ms <= 6.5)}"; then
                echo -e "  ${GREEN}✓ Hardware Delay:${RESET} ${delay} samples (~${delay_ms}ms) [ULTRA-LOW USB LATENCY]"
            elif awk "BEGIN {exit !($delay_ms <= 12.0)}"; then
                echo -e "  ${GREEN}✓ Hardware Delay:${RESET} ${delay} samples (~${delay_ms}ms) [LOW-LATENCY USB LOCKED]"
            elif [ "${fquant:-0}" -eq 0 ] 2>/dev/null; then
                echo -e "  ${YELLOW}ℹ Hardware Delay:${RESET} ${delay} samples (~${delay_ms}ms) [Expected while idle / wrapper inactive (force-quantum=0)]"
            else
                echo -e "  ${YELLOW}⚠ Hardware Delay:${RESET} ${delay} samples (~${delay_ms}ms) [HIGH USB BUFFER BLOAT]"
                echo -e "    ${YELLOW}Hint: Install wireplumber/51-low-latency-audio.conf and restart wireplumber.${RESET}"
            fi
        else
            if awk "BEGIN {exit !($delay_ms <= 4.5)}"; then
                echo -e "  ${GREEN}✓ Hardware Delay:${RESET} ${delay} samples (~${delay_ms}ms) [ULTRA-LOW ONBOARD HDA LATENCY]"
            elif awk "BEGIN {exit !($delay_ms <= 10.0)}"; then
                echo -e "  ${GREEN}✓ Hardware Delay:${RESET} ${delay} samples (~${delay_ms}ms) [LOW-LATENCY ONBOARD LOCKED]"
            elif [ "${fquant:-0}" -eq 0 ] 2>/dev/null; then
                echo -e "  ${YELLOW}ℹ Hardware Delay:${RESET} ${delay} samples (~${delay_ms}ms) [Expected while idle / wrapper inactive (force-quantum=0)]"
            else
                echo -e "  ${YELLOW}⚠ Hardware Delay:${RESET} ${delay} samples (~${delay_ms}ms) [HIGH HARDWARE BUFFER BLOAT]"
                echo -e "    ${YELLOW}Hint: Install wireplumber/51-low-latency-audio.conf and restart wireplumber.${RESET}"
            fi
        fi
    fi
done

if [ "$found_card" -eq 0 ]; then
    echo -e "  ${YELLOW}ℹ No active ALSA playback stream right now. Play audio or launch a game and re-run.${RESET}"
fi

# Check snd_hda_intel power_save for onboard HDA users
if [ -r /sys/module/snd_hda_intel/parameters/power_save ]; then
    hda_ps=$(cat /sys/module/snd_hda_intel/parameters/power_save 2>/dev/null || echo 0)
    if [ "$hda_ps" -gt 0 ] 2>/dev/null && { [ "$has_hda_active" -eq 1 ] || [ "$has_usb_audio" -eq 0 ]; }; then
        echo -e "  ${YELLOW}ℹ Onboard HDA power_save=${hda_ps}s:${RESET} May cause pops/wake-up lag after silence. Optional fix: system/99-hda-no-powersave.conf"
    fi
fi

# 5. USB xHCI Controller Topology Check (Smart: tailored to USB Audio vs Onboard Audio)
echo -e "\n${BOLD}[5] Checking USB Audio vs. High-Polling Input Topology...${RESET}"
if [ "$has_usb_audio" -eq 0 ]; then
    echo -e "  ${GREEN}✓ No USB Audio playback device detected (onboard audio in use).${RESET} USB xHCI audio isolation not needed."
else
    for dev in /sys/bus/usb/devices/*; do
        [ -r "$dev/product" ] || continue
        prod=$(cat "$dev/product" 2>/dev/null || true)
        busnum=$(cat "$dev/busnum" 2>/dev/null || true)
        [ -n "$busnum" ] || continue
        # Skip generic root hubs to keep output readable
        case "$prod" in
            *"Host Controller"*|*"Root Hub"*) continue ;;
        esac
        pci_path=$(readlink -f "$dev" 2>/dev/null | grep -oE '0000:[0-9a-f]{2}:[0-9a-f]{2}\.[0-9]' | tail -1)
        printf '  Bus %03d (PCI %s): %s\n' "$busnum" "${pci_path:-unknown}" "$prod"
    done
    echo -e "  ${BLUE}ℹ Tip:${RESET} Keep USB DACs on a separate Bus/PCI controller from 1000Hz–8000Hz keypads/mice."
fi

# 6. Display / Compositor Quick Check
echo -e "\n${BOLD}[6] Checking Display Session & Compositor...${RESET}"
sess_type="${XDG_SESSION_TYPE:-unknown}"
desktop="${XDG_CURRENT_DESKTOP:-unknown}"
echo -e "  ${BLUE}ℹ Session:${RESET} ${sess_type} | Desktop/Compositor: ${desktop}"

case "${desktop,,}" in
    *hyprland*)
        if command -v hyprctl >/dev/null 2>&1; then
            tear=$(hyprctl getoption general:allow_tearing 2>/dev/null | awk '/^(int|bool):/ {print $2; exit}')
            ds=$(hyprctl getoption render:direct_scanout 2>/dev/null | awk '/^(int|bool):/ {print $2; exit}')
            echo -e "  Hyprland: allow_tearing=${tear:-?}, direct_scanout=${ds:-?} (Guide: compositors/hyprland.conf)"
        fi
        ;;
    *kde*|*plasma*)
        kwin_tear=$(awk -F= '/^AllowTearing=/ {print $2; exit}' "${XDG_CONFIG_HOME:-$HOME/.config}/kwinrc" 2>/dev/null || true)
        echo -e "  KDE Plasma: kwinrc AllowTearing=${kwin_tear:-not set (check Display Settings)} (Guide: compositors/kde-plasma.md)"
        ;;
    *gnome*)
        if command -v gsettings >/dev/null 2>&1; then
            g_accel=$(gsettings get org.gnome.desktop.peripherals.mouse accel-profile 2>/dev/null || echo "unknown")
            echo -e "  GNOME: mouse accel-profile=${g_accel} (Guide: compositors/gnome.md)"
        fi
        ;;
    *sway*)
        echo -e "  Sway detected. Check output/for_window allow_tearing & flat pointer accel (Guide: compositors/sway.conf)"
        ;;
    *niri*)
        echo -e "  Niri detected. Direct scanout is on by default; check mouse accel-profile (Guide: compositors/niri.kdl)"
        ;;
    *)
        if [ "$sess_type" = "x11" ]; then
            echo -e "  X11 session detected. Disable/unredirect compositor & use flat libinput accel (Guide: compositors/x11.md)"
        else
            echo -e "  See compositors/README.md (or compositors/gamescope.md for compositor-agnostic tearing)."
        fi
        ;;
esac

# 7. Process & Thread Priority Check
echo -e "\n${BOLD}[7] Checking Target Game Process Scheduling (${TARGET_PROC})...${RESET}"
game_pid=$(pgrep -x "$TARGET_PROC" 2>/dev/null | head -1 || true)
if [ -n "$game_pid" ]; then
    game_nice=$(ps -o ni= -p "$game_pid" 2>/dev/null | tr -d ' ')
    echo -e "  ${GREEN}✓ ${TARGET_PROC} is running (PID: $game_pid, Nice: ${game_nice:-?})${RESET}"
    if [ "$TARGET_PROC" = "osu!" ]; then
        echo -e "  Thread priorities:"
        while read -r tid cls prio ni comm; do
            case "$comm" in
                Audio*|alsa-pipewire)
                    if [ "$cls" = "FF" ] && [ "$prio" -ge 70 ] 2>/dev/null; then
                        echo -e "    ${GREEN}✓ TID $tid ($comm):${RESET} $cls $prio (Realtime)"
                    elif [ "$comm" = "Audio" ] && [ "$cls" = "TS" ]; then
                        echo -e "    ${GREEN}✓ TID $tid ($comm GameThread):${RESET} $cls Nice $ni (Managed .NET - safe from GC deadlock)"
                    else
                        echo -e "    ${YELLOW}⚠ TID $tid ($comm):${RESET} $cls $prio (Normal - launch via osu-lazer-wrapper for RT boost)"
                    fi
                    ;;
                Update*)
                    if [ "$cls" = "TS" ] || [ "$cls" = "B" ]; then
                        echo -e "    ${GREEN}✓ TID $tid ($comm):${RESET} $cls Nice $ni (Managed .NET - safe from GC deadlock)"
                    else
                        echo -e "    ${RED}✗ TID $tid ($comm):${RESET} $cls $prio (WARNING: Managed thread in RT causes .NET GC deadlock!)"
                    fi
                    ;;
            esac
        done < <(ps -L -o tid=,cls=,rtprio=,ni=,comm= -p "$game_pid" 2>/dev/null)
    fi
else
    echo -e "  ${YELLOW}ℹ Process '${TARGET_PROC}' is not running.${RESET} Pass another name via: $0 <process_name>"
fi

# 8. PipeWire Active Stream Snapshot (Generic — no hardcoded hardware/app names)
echo -e "\n${BOLD}[8] PipeWire Active Stream Snapshot (pw-top):${RESET}"
if command -v pw-top >/dev/null 2>&1; then
    pw_snap=$(pw-top -b -n 2 2>/dev/null | awk '/^S[[:space:]]+ID/{buf=$0"\n"; next} {buf=buf $0 "\n"} END{printf "%s", buf}')
    if [ -n "$pw_snap" ]; then
        printf '%s\n' "$pw_snap" | awk 'NR==1 || $1=="R" || /alsa_output/' | head -n 20
    fi
else
    echo -e "  ${YELLOW}ℹ pw-top not installed.${RESET}"
fi

echo -e "\n${BOLD}${BLUE}=== Inspection Complete ===${RESET}\n"
