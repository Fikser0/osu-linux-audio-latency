# Linux Low-Latency Audio & Display Guide (osu! & Competitive Gaming)

[![Linux](https://img.shields.io/badge/Platform-Linux-blue?logo=linux)](https://kernel.org)
[![PipeWire](https://img.shields.io/badge/Audio-PipeWire%201.0%2B-red)](https://pipewire.org)
[![WirePlumber](https://img.shields.io/badge/Session-WirePlumber%200.5%2B-green)](https://pipewire.pages.freedesktop.org/wireplumber/)
[![Display](https://img.shields.io/badge/Display-Wayland%20%7C%20X11%20%7C%20Gamescope-cyan)](compositors/README.md)
[![CI](https://img.shields.io/github/actions/workflow/status/Fikser0/osu-linux-audio-latency/lint.yml?label=ShellCheck)](https://github.com/Fikser0/osu-linux-audio-latency/actions)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

Cut stock Linux PipeWire/ALSA audio latency from **~27ms down to ~2–6ms**—for **onboard sound cards, USB DACs, and USB headsets**—while keeping Discord, browsers, and desktop audio working together without crackling or offset drift.

Built originally for **osu!lazer**, this toolkit also works universally for **Steam / Proton / Wine, CS2, FPS titles, and other rhythm games** across **Hyprland, KDE Plasma 6, GNOME, Sway, Niri, X11, and Gamescope**.

---

## Hardware Expectations: What Latency Can You Expect?

Stock Linux PipeWire typically leaves ALSA hardware buffers at **~25–30ms** (and Proton/Wine PulseAudio streams often add another 30–60ms on top).

| Audio Hardware | Driver | Stock Linux Delay | Safe Preset (`64` frames) | Ultra Preset (`32` frames) | Notes |
|---|---|---|---|---|---|
| **Onboard PCIe Audio** (Realtek ALC897/ALC1220, Intel/AMD HDA, laptops) | `snd_hda_intel` | ~25–30 ms | **~3.5 – 5.0 ms** | **~2.0 – 3.5 ms** | No USB URB FIFO! Often lower physical delay than USB |
| **External USB DAC / Interface** (Focusrite, Motu, Schiit, Topping, ALC4080) | `snd-usb-audio` | ~27–30 ms | **~6.5 – 8.0 ms** | **~5.1 – 5.5 ms** | Requires `disable-batch = true` (included) |
| **USB Gaming Headset** (HyperX, Logitech, SteelSeries, etc.) | `snd-usb-audio` | ~27–35 ms | **~6.5 – 9.0 ms** | **~5.5 – 7.0 ms** | Stick to `safe` (`64`) if headset is 48kHz-only |
| **Bluetooth Headphones** | `bluez` | ~80–250 ms | Not fixable | Not fixable | Wireless codec latency cannot be removed by ALSA tuning |

*Values above are physical ALSA hardware delay (`/proc/asound/.../status` `delay`). End-to-end software + hardware delay adds ~1.5–3ms.*

---

## Quick Start

### 1. Prerequisites
Ensure `pipewire`, `pipewire-alsa`, `pipewire-pulse`, and `wireplumber` are installed:
- **Arch / CachyOS:** `sudo pacman -S pipewire pipewire-alsa pipewire-pulse wireplumber`
- **Fedora:** `sudo dnf install pipewire pipewire-alsa pipewire-pulseaudio wireplumber`
- **Ubuntu / Debian:** `sudo apt install pipewire pipewire-alsa pipewire-pulse wireplumber`

### 2. Install (Option A: Interactive Installer — Recommended)
```bash
git clone https://github.com/Fikser0/osu-linux-audio-latency.git
cd osu-linux-audio-latency
./install.sh
```
The installer auto-detects your audio hardware and desktop compositor, lets you choose **`safe` (`64` frames, recommended default)** or **`ultra` (`32` frames)**, optionally disables Discord/voice call volume ducking, creates backups of existing files, and supports clean removal via `./install.sh --uninstall`.

Non-interactive examples:
```bash
./install.sh --preset safe --yes    # 64 frames (onboard HDA, laptops, general gaming)
./install.sh --preset ultra --yes   # 32 frames (competitive rhythm games / desktop CPUs)
./install.sh --uninstall            # Cleanly remove installed files
```

<details>
<summary><strong>Option B: Manual Installation (Copy Files Yourself)</strong></summary>

```bash
git clone https://github.com/Fikser0/osu-linux-audio-latency.git
cd osu-linux-audio-latency

# 1. Keep 48kHz desktop default while allowing 44.1kHz for games like osu!
mkdir -p ~/.config/pipewire/pipewire.conf.d/
cp pipewire/10-rates.conf ~/.config/pipewire/pipewire.conf.d/

# 2. WirePlumber low-latency rules (onboard HDA + USB DACs + input clock-master fix)
#    Defaults to Safe preset (period-size = 64). Change to 32 inside the file for Ultra.
mkdir -p ~/.config/wireplumber/wireplumber.conf.d/
cp wireplumber/51-low-latency-audio.conf ~/.config/wireplumber/wireplumber.conf.d/

# 3. (Recommended) Prevent Discord/voice calls from lowering game volume by 70%
cp wireplumber/52-disable-ducking.conf ~/.config/wireplumber/wireplumber.conf.d/

# 4. Restart audio stack
systemctl --user restart pipewire pipewire-pulse wireplumber

# 5. Install launch wrappers
mkdir -p ~/.local/bin/
cp scripts/game-latency-run.sh ~/.local/bin/game-latency-run
cp scripts/osu-lazer-wrapper.sh ~/.local/bin/osu-lazer-wrapper
chmod +x ~/.local/bin/game-latency-run ~/.local/bin/osu-lazer-wrapper
```

</details>

---

## Launching Games

### Any Game (Steam / Proton / Wine / Lutris / Native)
Use the universal **`game-latency-run`** wrapper. It temporarily locks PipeWire quantum, sets `PULSE_LATENCY_MSEC`, `PIPEWIRE_LATENCY`, and `PIPEWIRE_ALSA`, switches CPU power mode to `performance` (and restores your previous mode on exit), and safely resets everything when the game closes.

- **Steam Launch Options:**
  ```bash
  ~/.local/bin/game-latency-run %command%
  ```
- **Combine with Gamescope (for tearing on any compositor):**
  ```bash
  ~/.local/bin/game-latency-run gamescope -f -W 2560 -H 1440 -r 240 --immediate-flips --force-grab-cursor -- %command%
  ```
- **One-off Ultra override (`32` frames):**
  ```bash
  LATENCY_QUANTUM=32 ~/.local/bin/game-latency-run %command%
  ```

### osu!lazer (Dedicated Wrapper with BASS & `.NET`-Safe RT Boost)
Launch with `~/.local/bin/osu-lazer-wrapper` (auto-detects system package, `~/.local/bin/osu.AppImage`, Flatpak `sh.ppy.osu`, or custom `OSU_BIN=/path/to/osu.AppImage`):
- Automatically calculates `OSU_TEMP_TESTING_BASS_CONFIG_DEV_PERIOD`, `PIPEWIRE_LATENCY`, and `PIPEWIRE_ALSA` (`period-bytes` / `buffer-bytes`) from a single `LATENCY_QUANTUM` value (`64` default, `32` for Ultra).
- Boosts **only** native audio threads (`Audio*:RR`, `alsa-pipewire`) to `SCHED_FIFO` while keeping `.NET` managed threads at `Nice -11` (`SCHED_OTHER`) to prevent `.NET` GC deadlocks.
- **In-game osu!lazer settings:** Audio Device = **`PipeWire Sound Server`** (or `Default`), Screen Mode = **`Fullscreen`**, Frame Limiter = **`Unlimited`**, Threading Mode = **`MultiThreaded`**, then recalibrate **Audio Offset** with the Offset Wizard.

For game-specific settings (**osu!stable/Wine, Etterna, Quaver, StepMania, CS2, Proton FPS**), see **[`doc/GAMES.md`](doc/GAMES.md)**.

### Verify Live While Playing
While a game is actively playing audio, run the diagnostic doctor (optionally pass a process name, e.g. `cs2`):
```bash
./scripts/audio-latency-doctor.sh
./scripts/audio-latency-doctor.sh cs2
```
*(Running while idle reports stock ~25–30ms because wrappers release `clock.force-quantum` back to `0` on exit—this is expected).*

---

## Display Latency & Raw Input (All Compositors)

Audio is half the pipeline—disable compositor VSync buffering and pointer acceleration for your desktop environment. Full matrix and guides live in **[`compositors/README.md`](compositors/README.md)**:

| Compositor / DE | Tearing | Direct Scanout | Raw Mouse | Config / Guide |
|---|---|---|---|---|
| **Hyprland (>= 0.53)** | `allow_tearing = true` + `immediate yes` | `direct_scanout = true` | `accel_profile = flat` | [`compositors/hyprland.conf`](compositors/hyprland.conf) / [Lua](compositors/hyprland-caelestia.lua) |
| **KDE Plasma 6 (KWin)** | `AllowTearing=true` / GUI toggle | Automatic (fullscreen) | Acceleration -> None | [`compositors/kde-plasma.md`](compositors/kde-plasma.md) |
| **GNOME (Mutter)** | Upstream MR !3797 (use VRR / Gamescope) | Automatic (fullscreen) | `gsettings` `'flat'` | [`compositors/gnome.md`](compositors/gnome.md) |
| **Sway (>= 1.9)** | `output * allow_tearing yes` + `for_window` | Automatic | `accel_profile flat` | [`compositors/sway.conf`](compositors/sway.conf) |
| **Niri** | Client-driven | Automatic | `accel-profile "flat"` | [`compositors/niri.kdl`](compositors/niri.kdl) |
| **X11 (i3, bspwm, XFCE...)** | Unredirect/disable compositor + `TearFree false` | Native | `libinput` `flat` | [`compositors/x11.md`](compositors/x11.md) |
| **Gamescope (Universal)** | `--immediate-flips` | Yes | `--force-grab-cursor` | [`compositors/gamescope.md`](compositors/gamescope.md) |

---

## Common Fixes & Troubleshooting

### Crackling or pops at `32` frames (`ultra` preset)
`32` frames (`~0.7ms`) is aggressive on weaker CPUs, laptops, or some onboard HDA codecs. Switch back to **`64` frames** (`~1.4ms`, adds less than 1ms while doubling headroom):
```bash
./install.sh --preset safe --yes
# Or test temporarily without changing configs:
LATENCY_QUANTUM=64 ~/.local/bin/osu-lazer-wrapper
```

### Pops, clicks, or wake-up delay on onboard Realtek / Intel / AMD HDA audio
Many distros enable `snd_hda_intel power_save=1`, putting the onboard codec to sleep after 1 second of silence. Install the optional modprobe template and reboot:
```bash
sudo cp system/99-hda-no-powersave.conf /etc/modprobe.d/
```

### `audio-latency-doctor.sh` warns about Realtime or Nice limits
Grant realtime and negative-nice permissions (or install `realtime-privileges` on Arch), then log out and back in:
```bash
sudo cp system/99-realtime.conf /etc/security/limits.d/
sudo usermod -aG audio "$USER"
```

### USB headset or laptop fails to switch to `44100 Hz` in osu!lazer
Some USB headsets and laptop SOF DSPs only support `48000 Hz`. Override the wrapper rate:
```bash
LATENCY_RATE=48000 ~/.local/bin/osu-lazer-wrapper
```

### `osu.AppImage` fails to start when AppImageLauncher is installed
Static `musl` AppImage runtimes conflict with `appimagelauncher`'s `binfmt_misc` handler. Mask it if needed:
```bash
sudo ln -sf /dev/null /etc/binfmt.d/appimagelauncher.conf
systemctl --user disable --now appimagelauncherd.service
```

---

## Further Reading & Repo Layout

- **[`doc/GAMES.md`](doc/GAMES.md)** — Per-game tuning for osu!lazer, osu!stable (Wine), Etterna/Quaver/StepMania, CS2, and Steam/Proton FPS games.
- **[`doc/ARCHITECTURE.md`](doc/ARCHITECTURE.md)** — Deep-dive signal chain (PipeWire-ALSA & PipeWire-Pulse, PCIe HDA vs USB DAC) and the 9 Linux audio/input traps.
- **[`doc/ADVANCED.md`](doc/ADVANCED.md)** — Optional extreme tweaks (`88.2/96/176.4 kHz`, `16`-frame quantum, exclusive ALSA `hw:X,0`, `/dev/cpu_dma_latency`, USB xHCI isolation, `scx_lavd`, AMD VR power profile).

```text
osu-linux-audio-latency/
├── README.md                          # Main guide & quick start
├── install.sh                         # Interactive & CLI installer/uninstaller (safe 64 / ultra 32)
├── pipewire/
│   └── 10-rates.conf                  # 48kHz desktop default + 44.1kHz allowed
├── wireplumber/
│   ├── 51-low-latency-audio.conf      # Universal rules: onboard PCIe HDA + USB DAC + input demotion
│   └── 52-disable-ducking.conf        # Disables 70% Discord/voice call volume ducking
├── compositors/                       # Hyprland (conf/Lua), KDE Plasma 6, GNOME, Sway, Niri, X11, Gamescope
├── system/                            # Optional limits.d, HDA no-powersave, AMD GPU udev templates
├── scripts/
│   ├── game-latency-run.sh            # Universal launcher (`game-latency-run %command%` for any game)
│   ├── osu-lazer-wrapper.sh           # osu!lazer launcher (BASS + PipeWire + .NET-safe RT boost)
│   └── audio-latency-doctor.sh        # Live diagnostics (HDA/USB, ducking, compositor, any game PID)
└── doc/
    ├── GAMES.md                       # Per-game notes (osu!, rhythm games, Steam/Proton/FPS)
    ├── ARCHITECTURE.md                # Signal chain & the 9 Linux audio/input traps
    └── ADVANCED.md                    # Optional extreme tuning tweaks
```
