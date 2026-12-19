# Low-Latency Display & Raw Input by Compositor

Reducing audio latency is only half the story—compositor frame buffering (forced VSync / mailbox presentation) and pointer acceleration add noticeable display and input delay. Choose your desktop environment or window manager below.

## Compositor Feature Matrix

| Compositor / DE | Wayland Tearing (`wp_tearing_control_v1`) | Fullscreen Direct Scanout | Flat Mouse Accel | Guide / Config |
|---|---|---|---|---|
| **Hyprland (>= 0.53)** | Yes (`allow_tearing = true` + `immediate yes`) | Yes (`direct_scanout = true`) | `accel_profile = flat` | [`hyprland.conf`](hyprland.conf) / [`hyprland-caelestia.lua`](hyprland-caelestia.lua) |
| **KDE Plasma 6 (KWin)** | Yes (`AllowTearing=true` / GUI toggle) | Automatic in fullscreen | GUI: Acceleration -> None | [`kde-plasma.md`](kde-plasma.md) |
| **GNOME (Mutter)** | Pending upstream (MR !3797; patched in CachyOS) | Automatic in fullscreen | `gsettings` (`'flat'`) | [`gnome.md`](gnome.md) |
| **Sway (>= 1.9)** | Yes (`output * allow_tearing yes` + `for_window`) | Automatic (wlroots) | `accel_profile flat` | [`sway.conf`](sway.conf) |
| **Niri** | Dynamic per client request (driver-dependent) | Automatic by default | `accel-profile "flat"` | [`niri.kdl`](niri.kdl) |
| **X11 (i3, bspwm, XFCE, Openbox)** | Yes (unredirect/disable compositor + `TearFree false`) | Native (uncomposited) | `libinput` `AccelProfile "flat"` | [`x11.md`](x11.md) |
| **Gamescope (Universal)** | Yes (`--immediate-flips`) | Yes | `--force-grab-cursor` | [`gamescope.md`](gamescope.md) |

## General Display Rules (All Compositors)

1. **Use true Fullscreen** inside the game (`Fullscreen` / exclusive fullscreen) so direct scanout and tearing can engage.
2. **Keep 8-bit SDR (`XRGB8888`)** when using direct scanout on high-refresh monitors if 10-bit/HDR causes 1-second modeset blackouts on Alt+Tab.
3. **VRR vs Tearing:**
   - **Rhythm games / ultra-high FPS (e.g. osu! at 1000+ FPS on 240/360Hz):** Disable VRR and enable **tearing (`immediate`)** with an **Unlimited** frame limiter.
   - **Variable-FPS AAA / FPS games (60–240 FPS):** Either use **tearing** (lowest latency, visible tear line) or **VRR + frame cap ~3–5 FPS below max refresh rate** (smooth, no tearing, near-zero VSync penalty).
4. **Disable Night Light / software color filters / fractional scaling** on your gaming display if direct scanout refuses to engage.
