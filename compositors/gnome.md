# GNOME (Mutter Wayland) Low-Latency Setup

GNOME's Mutter compositor supports **fullscreen direct scanout** out of the box and **Variable Refresh Rate (VRR)**, while native Wayland tearing (`wp_tearing_control_v1`) is still being finalized upstream.

## 1. Fullscreen Direct Scanout
- **Enabled by default** in GNOME Wayland for unredirected fullscreen windows.
- Run games in true **Fullscreen** and avoid overlapping GNOME Shell extensions/notifications while playing.

## 2. Variable Refresh Rate (VRR) & Tearing Status
- **Upstream tearing status:** Mutter's `wp_tearing_control_v1` implementation is tracked in [GNOME/mutter MR !3797](https://gitlab.gnome.org/GNOME/mutter/-/merge_requests/3797). Some gaming distros (e.g., CachyOS) ship patched Mutter builds with tearing support.
- **Recommended on stock GNOME:**
  - Enable **VRR** if your monitor supports FreeSync/G-Sync (caps latency close to tearing without screen tearing, especially when capping FPS 3–5 frames below max refresh rate):
    ```bash
    # Inspect existing experimental features first so you don't overwrite them:
    gsettings get org.gnome.mutter experimental-features

    # Add 'variable-refresh-rate' (keep any other flags you already use):
    gsettings set org.gnome.mutter experimental-features "['variable-refresh-rate']"
    ```
    Then log out and back in, and enable **Variable Refresh Rate** in **Settings -> Displays**.
  - For games where you want explicit immediate flips / custom refresh handling, pair with [Gamescope](gamescope.md).

## 3. Raw 1:1 Mouse Input (Flat Acceleration Profile)
Disable pointer acceleration via CLI (or **GNOME Tweaks -> Mouse & Touchpad -> Acceleration Profile -> Flat**):
```bash
gsettings set org.gnome.desktop.peripherals.mouse accel-profile 'flat'
gsettings set org.gnome.desktop.peripherals.mouse speed 0.0
```
