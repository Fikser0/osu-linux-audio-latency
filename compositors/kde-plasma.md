# KDE Plasma 6 (KWin Wayland) Low-Latency Setup

KDE Plasma 6 natively supports both **fullscreen direct scanout** and **Wayland tearing (`wp_tearing_control_v1`)**.

## 1. Enable Fullscreen Tearing

**Option A — System Settings (GUI):**
1. Open **System Settings -> Display & Monitor -> Display Configuration**.
2. Set **Allow tearing in fullscreen windows** (or **Latency -> Allow tearing** depending on Plasma 6 point release).
3. Set **Adaptive Sync** to **Never** if you want pure tearing for rhythm games (or **Automatic** for VRR in variable-FPS games).

**Option B — Config file (`~/.config/kwinrc`):**
```ini
[Compositing]
AllowTearing=true
```
Apply live without logging out:
```bash
qdbus6 org.kde.KWin /KWin reconfigure
```

> [!NOTE]
> Under KWin Wayland, tearing activates when the fullscreen game itself requests immediate presentation (e.g., VSync off / Vulkan `IMMEDIATE` / SDL tearing hint). For games that do not emit the Wayland tearing hint on their own, wrap them with [Gamescope](gamescope.md) (`--immediate-flips`).

## 2. Fullscreen Direct Scanout
- **Enabled by default** in KDE Plasma 6 for unoccluded fullscreen windows.
- **Tips to ensure it engages:**
  - Run the game in true **Fullscreen** (not Borderless Windowed if overlays/panels overlap).
  - Avoid **Night Light**, **HDR**, or non-integer **fractional scaling** if you observe extra latency or black-screen flicker on Alt+Tab.

## 3. Raw 1:1 Mouse Input (Disable Acceleration)
1. Open **System Settings -> Mouse & Touchpad -> Mouse**.
2. Select your mouse device.
3. Set **Pointer acceleration profile** to **None** (KDE's label for libinput's `flat` profile).
4. Keep **Pointer speed** at `0` (middle).
