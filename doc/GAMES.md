# Game-Specific Low-Latency Notes

While PipeWire + WirePlumber rules (`51-low-latency-audio.conf`) improve **every** audio application automatically, different game engines talk to Linux audio through different backends (`pipewire-alsa`, `pipewire-pulse`, or native `PipeWire`).

---

## 1. osu!lazer (Native Linux / AppImage / Flatpak)

- **Audio backend:** BASS -> `pipewire-alsa` -> PipeWire.
- **Launch command:**
  ```bash
  ~/.local/bin/osu-lazer-wrapper
  ```
  *(Uses preset from `~/.config/linux-audio-latency.conf`, or override with `LATENCY_QUANTUM=32` / `LATENCY_QUANTUM=64`.)*
- **Recommended in-game settings (`framework.ini` / `game.ini`):**
  | Setting | Value | Why |
  |---|---|---|
  | **Audio Device** | `PipeWire Sound Server` (or `Default`) | Keeps Discord & desktop audio mixed while honoring `PIPEWIRE_ALSA` / `PIPEWIRE_LATENCY` |
  | **Threading Mode** | `MultiThreaded` | Separates Input, Update, Draw, and Audio threads |
  | **Frame Limiter** | `Unlimited` | Lowest frame presentation delay (especially with Wayland tearing) |
  | **Screen Mode** | `Fullscreen` | Allows compositor direct scanout & tearing |
  | **Universal Audio Offset** | Recalibrate via Offset Wizard | Reducing audio latency by ~20ms shifts perceived audio earlier |
- **OpenTabletDriver:** Keep `otd-daemon` in `SCHED_OTHER` (`Nice=-11`), **never** `SCHED_FIFO` (it runs on `.NET`). See [`doc/ADVANCED.md`](ADVANCED.md#opentabletdriver-priority).

---

## 2. osu!stable (Wine / Lutris / osu-winello)

- **Audio backend:** Wine `winepulse.drv` -> `pipewire-pulse` -> PipeWire (or `winealsa.drv` -> `pipewire-alsa`).
- **Launch:** Wrap your `osu-winello` or Wine launch command with `game-latency-run`:
  ```bash
  LATENCY_QUANTUM=32 LATENCY_RATE=44100 ~/.local/bin/game-latency-run osu-wine
  ```
- **Wine audio tips:**
  - `game-latency-run` automatically sets `PULSE_LATENCY_MSEC` (~5–6ms) and locks PipeWire quantum.
  - Avoid setting `PULSE_LATENCY_MSEC=1` under Wine—values below `5` frequently cause severe crackling in `winepulse`.
  - In `osu!.<user>.cfg`, set `CompatibilityContext = 0` and `FrameSync = Unlimited`.

---

## 3. Other Rhythm Games (Etterna, Quaver, StepMania / ITGmania, Clone Hero, Rhythm Doctor)

- **Steam / Native / AppImage launch:**
  ```bash
  ~/.local/bin/game-latency-run %command%
  ```
  Or for ultra-low `32` frames:
  ```bash
  LATENCY_QUANTUM=32 ~/.local/bin/game-latency-run %command%
  ```
- **StepMania / ITGmania / Etterna:** If using ALSA output (`SoundDrivers=ALSA` in `Preferences.ini`), `game-latency-run` automatically sets `PIPEWIRE_ALSA` matching your quantum. If using PulseAudio/PipeWire, `PULSE_LATENCY_MSEC` + `clock.force-quantum` handle it.
- **Clone Hero / Quaver (Unity / FMOD / MonoGame):** Typically route via `pipewire-pulse` at `48000 Hz`—keep `LATENCY_RATE` unset (default auto 48kHz) so no resampling occurs.

---

## 4. Competitive FPS & Steam / Proton Games (CS2, Apex Legends, Quake, Overwatch 2, etc.)

- **Audio backend:** Native SDL3/SDL2/OpenAL (`PipeWire` or `pipewire-pulse`) or Proton `winepulse` (`48000 Hz`).
- **Steam Launch Options:**
  ```bash
  ~/.local/bin/game-latency-run %command%
  ```
- **Combining with Feral GameMode and/or Gamescope:**
  `game-latency-run` stacks cleanly with both tools:
  ```bash
  # With Gamescope (tearing + cursor grab)
  ~/.local/bin/game-latency-run gamescope -f -W 2560 -H 1440 -r 240 --immediate-flips --force-grab-cursor -- %command%

  # With GameMode (disable duplicate powerprofile switching in game-latency-run)
  LATENCY_POWER=0 ~/.local/bin/game-latency-run gamemoderun %command%
  ```
- **Recommended quantum for heavy AAA / Proton games:** Keep **`64` frames** (`safe` preset). Heavy 3D shader compilation or CPU spikes in AAA titles can cause brief audio pops at `32` frames, whereas `64` frames (`~1.33ms` at 48kHz) stays completely clean while still eliminating ~20–50ms of stock PipeWire + Pulse buffer bloat.
- **Anti-cheat safety:** `game-latency-run` only sets standard audio environment variables, PipeWire metadata, power profiles, and optional `nice`. It does **not** inject libraries (`LD_PRELOAD`), modify memory, or force `SCHED_FIFO` onto game processes.
