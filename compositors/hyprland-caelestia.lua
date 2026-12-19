-- Hyprland Low-Latency Gaming Rules (Lua / Caelestia Rice Syntax)
-- Add to your ~/.config/caelestia/hypr-user.lua

hl.config({
  general = {
    allow_tearing = true, -- Allows `immediate = true` window rules to work
  },
  render = {
    direct_scanout = true, -- Bypass compositor for fullscreen games (keep display at 8-bit SDR)
  },
  cursor = {
    no_hardware_cursors = false,
    use_cpu_buffer = 0,
  },
  misc = {
    vrr = 0, -- Disable VRR when using tearing; set 2 for fullscreen-only VRR instead
  },
  input = {
    accel_profile = "flat", -- 1:1 raw input (avoid force_no_accel = true to prevent XWayland desync)
    sensitivity = 0.0,
    follow_mouse = 1,
  },
})

-- osu!lazer (native, AppImage, Flatpak)
hl.window_rule({ match = { class = "^(osu!)$" }, immediate = true, content = "game", idle_inhibit = "focus" })
hl.window_rule({ match = { class = "^(sh%.ppy%.osu)$" }, immediate = true, content = "game", idle_inhibit = "focus" })
hl.window_rule({ match = { class = "^(osu%-lazer)$" }, immediate = true, content = "game", idle_inhibit = "focus" })

-- Optional: Uncomment for all Steam/Proton games or Gamescope
-- hl.window_rule({ match = { class = "^(steam_app_.*)$" }, immediate = true, content = "game", idle_inhibit = "focus" })
-- hl.window_rule({ match = { class = "^(cs2)$" }, immediate = true, content = "game", idle_inhibit = "focus" })
-- hl.window_rule({ match = { class = "^(gamescope)$" }, immediate = true, content = "game", idle_inhibit = "focus" })
