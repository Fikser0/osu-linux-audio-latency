# Gamescope (Compositor-Agnostic Low-Latency Microcompositor)

[Gamescope](https://github.com/ValveSoftware/gamescope) runs a dedicated Wayland microcompositor around a single game. It works on **almost any desktop environment** (KDE, GNOME, Hyprland, Sway, X11) and is especially useful when:
- Your desktop compositor does not force tearing for a specific game.
- You want consistent fullscreen scaling, cursor grabbing, and `--immediate-flips` across Steam/Proton games.

## Install Gamescope
- **Arch / CachyOS:** `sudo pacman -S gamescope`
- **Fedora:** `sudo dnf install gamescope`
- **Ubuntu / Debian:** `sudo apt install gamescope`

## Recommended Launch Command (Combined with `game-latency-run`)

### Steam Launch Options (Example: 2560x1440 @ 240Hz with Tearing)
```bash
~/.local/bin/game-latency-run gamescope -f -W 2560 -H 1440 -r 240 --immediate-flips --force-grab-cursor -- %command%
```

### Flags Explained
| Flag | Purpose |
|---|---|
| `-f` | Fullscreen mode (enables direct scanout on supported compositors) |
| `-W 2560 -H 1440` | Output resolution (match your native monitor resolution) |
| `-r 240` | Target refresh rate in Hz (match your monitor's max refresh rate) |
| `--immediate-flips` | Enables tearing / immediate frame flips for minimum display latency |
| `--force-grab-cursor` | Prevents mouse cursor from escaping to a second monitor in FPS/rhythm games |
| `--adaptive-sync` | Use **instead of** `--immediate-flips` if you prefer VRR over tearing |

## Note for `osu!lazer`
Native `osu!lazer` running directly under Wayland (`SDL_VIDEODRIVER=wayland` or XWayland with compositor tearing) usually does **not** need Gamescope—running directly avoids an extra nested compositor hop. Use Gamescope mainly for Steam/Proton titles or compositors without native tearing.
