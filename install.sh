#!/usr/bin/env bash
# ==============================================================================
# install.sh
# Interactive & CLI installer/uninstaller for osu-linux-audio-latency
# Supports both Safe (64 frames, universal default) and Ultra (32 frames) presets.
# ==============================================================================

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
CONFIG_ROOT="${XDG_CONFIG_HOME:-$HOME/.config}"
BIN_DIR="$HOME/.local/bin"

PW_DIR="$CONFIG_ROOT/pipewire/pipewire.conf.d"
WP_DIR="$CONFIG_ROOT/wireplumber/wireplumber.conf.d"
USER_CONF="$CONFIG_ROOT/linux-audio-latency.conf"

BOLD="\033[1m"
GREEN="\033[32m"
YELLOW="\033[33m"
BLUE="\033[34m"
RED="\033[31m"
RESET="\033[0m"

PRESET=""
INSTALL_DUCKING="yes"
INSTALL_OSU_WRAPPER="yes"
NON_INTERACTIVE=0
UNINSTALL=0

usage() {
    cat <<'EOF'
Usage: ./install.sh [OPTIONS]

Options:
  --preset safe|ultra   safe = 64 frames (default, works on ~99% onboard HDA/laptops/USB)
                        ultra = 32 frames (lowest latency for desktop CPUs & dedicated DACs)
  --no-ducking          Skip installing WirePlumber 52-disable-ducking.conf
  --no-osu-wrapper      Install only universal game-latency-run (skip osu-lazer-wrapper)
  -y, --yes             Non-interactive mode (accept defaults; implies --preset safe if unset)
  --uninstall           Remove installed configs and wrappers cleanly
  -h, --help            Show this help message
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --preset)
            [ "$#" -ge 2 ] || { echo "Error: --preset requires 'safe' or 'ultra'." >&2; exit 1; }
            PRESET="$2"
            shift 2
            ;;
        --preset=*)
            PRESET="${1#*=}"
            shift
            ;;
        --no-ducking)
            INSTALL_DUCKING="no"
            shift
            ;;
        --no-osu-wrapper)
            INSTALL_OSU_WRAPPER="no"
            shift
            ;;
        -y|--yes)
            NON_INTERACTIVE=1
            shift
            ;;
        --uninstall)
            UNINSTALL=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

backup_if_exists() {
    local target="$1"
    if [ -e "$target" ] && [ ! -L "$target" ]; then
        local bak
        bak="${target}.bak.$(date +%Y%m%d%H%M%S)"
        cp -a "$target" "$bak"
        echo -e "  ${YELLOW}Backed up existing file:${RESET} $bak"
    fi
}

restart_audio_stack() {
    if command -v systemctl >/dev/null 2>&1 && systemctl --user is-active pipewire >/dev/null 2>&1; then
        echo -e "${BLUE}Restarting PipeWire & WirePlumber user services...${RESET}"
        systemctl --user restart pipewire pipewire-pulse wireplumber 2>/dev/null || \
            systemctl --user restart pipewire wireplumber 2>/dev/null || true
        if [ "$INSTALL_DUCKING" = "yes" ] && [ "$UNINSTALL" -eq 0 ] && command -v wpctl >/dev/null 2>&1; then
            wpctl settings linking.role-based.duck-level 1.0 >/dev/null 2>&1 || true
        fi
    else
        echo -e "${YELLOW}Note:${RESET} Could not auto-restart PipeWire (not running under systemd --user). Restart PipeWire/WirePlumber manually."
    fi
}

do_uninstall() {
    echo -e "${BOLD}${BLUE}=== Uninstalling Linux Low-Latency Audio Configs & Wrappers ===${RESET}"
    local files=(
        "$PW_DIR/10-rates.conf"
        "$WP_DIR/51-low-latency-audio.conf"
        "$WP_DIR/52-disable-ducking.conf"
        "$USER_CONF"
        "$BIN_DIR/game-latency-run"
        "$BIN_DIR/osu-lazer-wrapper"
    )
    for f in "${files[@]}"; do
        if [ -e "$f" ] || [ -L "$f" ]; then
            rm -f "$f"
            echo -e "  ${GREEN}Removed:${RESET} $f"
        fi
    done
    restart_audio_stack
    echo -e "\n${GREEN}Uninstall complete.${RESET} Any timestamped *.bak.* files were preserved."
}

if [ "$UNINSTALL" -eq 1 ]; then
    do_uninstall
    exit 0
fi

# Detect hardware & compositor for helpful summary
detect_audio_summary() {
    local has_usb=0 has_hda=0 drv card_sys
    for card_sys in /sys/class/sound/card[0-9]*; do
        [ -e "$card_sys/device/driver" ] || continue
        drv=$(basename "$(readlink -f "$card_sys/device/driver" 2>/dev/null)" 2>/dev/null || true)
        case "$drv" in
            snd-usb-audio) has_usb=1 ;;
            snd_hda_intel|snd-hda-intel|sof-*) has_hda=1 ;;
        esac
    done
    if [ "$has_usb" -eq 1 ] && [ "$has_hda" -eq 1 ]; then
        echo "USB Audio + Onboard PCIe HDA"
    elif [ "$has_usb" -eq 1 ]; then
        echo "USB Audio (DAC / Interface / Headset / ALC4080)"
    elif [ "$has_hda" -eq 1 ]; then
        echo "Onboard PCIe HDA / Laptop Audio"
    else
        echo "Generic ALSA / PipeWire"
    fi
}

compositor_hint() {
    case "${XDG_CURRENT_DESKTOP:-unknown}" in
        *Hyprland*|*hyprland*) echo "compositors/hyprland.conf (or compositors/hyprland-caelestia.lua)" ;;
        *KDE*|*kde*|*Plasma*|*plasma*) echo "compositors/kde-plasma.md" ;;
        *GNOME*|*gnome*) echo "compositors/gnome.md" ;;
        *sway*|*Sway*) echo "compositors/sway.conf" ;;
        *niri*|*Niri*) echo "compositors/niri.kdl" ;;
        *)
            if [ "${XDG_SESSION_TYPE:-}" = "x11" ]; then
                echo "compositors/x11.md"
            else
                echo "compositors/README.md"
            fi
            ;;
    esac
}

echo -e "${BOLD}${BLUE}=== Linux Low-Latency Gaming Audio Installer ===${RESET}"
echo -e "  Detected Audio:      ${GREEN}$(detect_audio_summary)${RESET}"
echo -e "  Detected Desktop:    ${GREEN}${XDG_CURRENT_DESKTOP:-unknown} (${XDG_SESSION_TYPE:-unknown})${RESET}"
echo -e "  Compositor Guide:    ${BLUE}$(compositor_hint)${RESET}\n"

# Choose preset
if [ -z "$PRESET" ]; then
    if [ "$NON_INTERACTIVE" -eq 1 ]; then
        PRESET="safe"
    else
        echo -e "${BOLD}Choose latency preset:${RESET}"
        echo "  1) safe  - 64 frames (~1.33-1.45ms quantum) [Recommended default: onboard HDA, laptops, USB, all games]"
        echo "  2) ultra - 32 frames (~0.67-0.73ms quantum) [Competitive rhythm games / desktop CPUs & dedicated DACs]"
        read -r -p "Select [1/2] (default: 1): " choice
        case "${choice:-1}" in
            2|ultra|32) PRESET="ultra" ;;
            *) PRESET="safe" ;;
        esac

        read -r -p "Disable WirePlumber 70% call volume ducking (Discord/voice calls)? [Y/n]: " ans_duck
        case "${ans_duck:-Y}" in
            n|N|no|NO) INSTALL_DUCKING="no" ;;
            *) INSTALL_DUCKING="yes" ;;
        esac

        read -r -p "Install osu!lazer wrapper alongside universal game-latency-run? [Y/n]: " ans_osu
        case "${ans_osu:-Y}" in
            n|N|no|NO) INSTALL_OSU_WRAPPER="no" ;;
            *) INSTALL_OSU_WRAPPER="yes" ;;
        esac
    fi
fi

case "$PRESET" in
    safe|64)
        QUANTUM=64
        PRESET_LABEL="safe (64 frames)"
        ;;
    ultra|32)
        QUANTUM=32
        PRESET_LABEL="ultra (32 frames)"
        ;;
    *)
        echo -e "${RED}Error:${RESET} Invalid preset '$PRESET'. Use 'safe' or 'ultra'." >&2
        exit 1
        ;;
esac

echo -e "\n${BOLD}Installing preset:${RESET} ${GREEN}${PRESET_LABEL}${RESET}"

mkdir -p "$PW_DIR" "$WP_DIR" "$BIN_DIR"

# 1. PipeWire sample rates config
backup_if_exists "$PW_DIR/10-rates.conf"
cp "$SCRIPT_DIR/pipewire/10-rates.conf" "$PW_DIR/10-rates.conf"
echo -e "  ${GREEN}✓ Installed:${RESET} $PW_DIR/10-rates.conf"

# 2. WirePlumber low-latency audio rules (patching period-size to chosen preset)
backup_if_exists "$WP_DIR/51-low-latency-audio.conf"
sed "s/api\.alsa\.period-size    = 64/api.alsa.period-size    = ${QUANTUM}/g" \
    "$SCRIPT_DIR/wireplumber/51-low-latency-audio.conf" > "$WP_DIR/51-low-latency-audio.conf"
echo -e "  ${GREEN}✓ Installed:${RESET} $WP_DIR/51-low-latency-audio.conf (period-size=${QUANTUM})"

# 3. Optional ducking disable
if [ "$INSTALL_DUCKING" = "yes" ]; then
    backup_if_exists "$WP_DIR/52-disable-ducking.conf"
    cp "$SCRIPT_DIR/wireplumber/52-disable-ducking.conf" "$WP_DIR/52-disable-ducking.conf"
    echo -e "  ${GREEN}✓ Installed:${RESET} $WP_DIR/52-disable-ducking.conf"
fi

# 4. User preset config read by both wrappers
backup_if_exists "$USER_CONF"
cat > "$USER_CONF" <<EOF
# Managed by osu-linux-audio-latency/install.sh (preset: ${PRESET_LABEL})
# CLI environment variables (e.g. LATENCY_QUANTUM=32) always override values here.
LATENCY_QUANTUM=${QUANTUM}
EOF
echo -e "  ${GREEN}✓ Installed:${RESET} $USER_CONF"

# 5. Launch wrappers
install -m 755 "$SCRIPT_DIR/scripts/game-latency-run.sh" "$BIN_DIR/game-latency-run"
echo -e "  ${GREEN}✓ Installed:${RESET} $BIN_DIR/game-latency-run"

if [ "$INSTALL_OSU_WRAPPER" = "yes" ]; then
    install -m 755 "$SCRIPT_DIR/scripts/osu-lazer-wrapper.sh" "$BIN_DIR/osu-lazer-wrapper"
    echo -e "  ${GREEN}✓ Installed:${RESET} $BIN_DIR/osu-lazer-wrapper"
fi

echo ""
restart_audio_stack

echo -e "\n${BOLD}${GREEN}Installation complete!${RESET}"
echo -e "Next steps:"
echo -e "  1. Steam / Proton / any game: set Launch Options to ${BOLD}$BIN_DIR/game-latency-run %command%${RESET}"
if [ "$INSTALL_OSU_WRAPPER" = "yes" ]; then
    echo -e "  2. osu!lazer: launch with ${BOLD}$BIN_DIR/osu-lazer-wrapper${RESET}"
fi
echo -e "  3. Display & raw input tuning: see ${BOLD}$(compositor_hint)${RESET}"
echo -e "  4. Verify live while playing: ${BOLD}./scripts/audio-latency-doctor.sh${RESET}"
echo -e "  5. Uninstall anytime: ${BOLD}./install.sh --uninstall${RESET}\n"
