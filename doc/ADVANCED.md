# Advanced & Optional Low-Latency Tuning

The default setup (`safe` `64` frames or `ultra` `32` frames) already hits the practical sweet spot with full desktop audio mixing and rock-solid stability.

The tweaks below can trim additional sub-millisecond latency or wakeup jitter—**at the cost of higher CPU/USB load, instability risk on some hardware, or losing simultaneous desktop audio**. Apply only what you need and verify with `./scripts/audio-latency-doctor.sh`.

---

## 1. Higher Sample Rate (`88200` / `96000` / `176400 Hz`)

If your DAC or onboard codec natively supports higher sample rates (check `cat /proc/asound/card*/stream0` or `codec#*`), keeping a `32`-frame quantum at `88200 Hz` (2x `44100`) or `96000 Hz` (2x `48000`) halves the time per quantum/headroom (`32 / 88200 = 0.36ms`) and can reduce USB URB queue time:

1. Add the target rate to `~/.config/pipewire/pipewire.conf.d/10-rates.conf`:
   ```ini
   context.properties = {
       default.clock.rate          = 48000
       default.clock.allowed-rates = [ 44100 48000 88200 96000 ]
   }
   ```
2. Restart PipeWire (`systemctl --user restart pipewire wireplumber`) and launch with an override:
   ```bash
   LATENCY_QUANTUM=32 LATENCY_RATE=88200 ~/.local/bin/osu-lazer-wrapper
   # Or for 48kHz games:
   LATENCY_QUANTUM=32 LATENCY_RATE=96000 ~/.local/bin/game-latency-run %command%
   ```
- **Tradeoff:** Higher CPU and USB bandwidth; integer multiples (`88200` for 44.1kHz games, `96000` for 48kHz games) avoid fractional resampling artifacts.

---

## 2. `16`-Frame Quantum & Buffer (`0.36ms` at 44.1kHz)

PipeWire defaults to `default.clock.min-quantum = 32`. Lowering it to `16` cuts another `~0.7–1.4ms`:
1. Add `default.clock.min-quantum = 16` inside `context.properties` in `~/.config/pipewire/pipewire.conf.d/10-rates.conf`.
2. Set `api.alsa.period-size = 16` and `api.alsa.headroom = 16` (or `0`) in `~/.config/wireplumber/wireplumber.conf.d/51-low-latency-audio.conf` and restart PipeWire + WirePlumber.
3. Launch with:
   ```bash
   LATENCY_QUANTUM=16 ~/.local/bin/osu-lazer-wrapper
   ```
- **Tradeoff:** Many USB DACs and onboard codecs enforce a higher hardware `period_size_min` or will crackle (xrun) when Discord, browsers, or OBS run concurrently.

---

## 3. Direct Exclusive ALSA (`hw:X,0`, Bypassing PipeWire)

Selecting your DAC's raw ALSA hardware device directly inside `osu!lazer` (keeping `OSU_TEMP_TESTING_BASS_CONFIG_DEV_PERIOD=-32`) bypasses `pipewire-alsa`, the PipeWire graph quantum, and PipeWire's ALSA headroom, cutting **~1.5–2.2ms**:
- **Tradeoff:** Exclusive hardware lock—Discord, browsers, music players, and desktop notifications cannot use that output while the game is open.

---

## 4. Isolate USB DAC from 8000Hz Keypads & Mice

An 8000Hz keypad generates 8,000 interrupts/sec. Plug your **USB DAC** into a **CPU-direct USB port** (usually the motherboard rear I/O ports wired straight to the CPU), and keep 8000Hz keypads, 1000Hz tablets, mice, and USB mics on **chipset USB ports**. Verify separate `Bus` / `PCI` controllers with `./scripts/audio-latency-doctor.sh` (Section 5).

*(Does not apply to onboard PCIe HDA audio.)*

---

## 5. Kernel Scheduler (`scx_lavd` / BORE)

Latency-oriented CPU schedulers prevent background tasks from delaying audio and frame threads:
- **CachyOS / `sched_ext`:** Set `default_sched = "scx_lavd"` in `/etc/scx_loader.toml` and enable `scx_loader.service`.
- **Other distros:** Consider a kernel with **BORE** or **`sched_ext`** (`linux-cachyos`, `linux-zen`, Fedora COPR kernels).

---

## 6. OpenTabletDriver Priority

Run `otd-daemon` at `Nice=-11` in `SCHED_OTHER` (**never** `SCHED_FIFO`, since OpenTabletDriver runs on `.NET` and can hit GC priority-inversion deadlocks):
```bash
mkdir -p ~/.config/systemd/user/opentabletdriver.service.d
printf "[Service]\nNice=-11\n" > ~/.config/systemd/user/opentabletdriver.service.d/override.conf
systemctl --user daemon-reload && systemctl --user restart opentabletdriver.service
```

---

## 7. AMD GPU VR Low-Latency Power Profile (`pp_power_profile_mode = 4`)

Both `game-latency-run.sh` and `osu-lazer-wrapper.sh` automatically switch your discrete AMD GPU to the VR low-latency power profile while gaming (and restore `auto` on exit) if sysfs permissions allow non-root writes:
```bash
sudo cp system/99-amdgpu-perf.rules /etc/udev/rules.d/
sudo usermod -aG video "$USER"
sudo udevadm control --reload-rules && sudo udevadm trigger
```
If you use the **LACT** daemon, export `LACT_GPU_ID` (from `lact cli list`) in `~/.config/linux-audio-latency.conf` so the wrapper temporarily detaches/reattaches LACT cleanly.

---

## 8. Eliminating Wakeup Jitter (`/dev/cpu_dma_latency` & PCIe xHCI PM)

Even with `powerprofilesctl performance`, deep CPU C-states (`C3`, ~350 µs exit latency) and USB host controller runtime PM (`power/control = auto`) can add rare wakeup jitter on aggressive `16`/`32`-frame buffers:
- Hold `/dev/cpu_dma_latency` open with binary `0` (requires write permission via udev/`realtime` group) while gaming to keep cores in `C0/C1`.
- Set `power/control` to `on` for your DAC's PCIe xHCI controller (`/sys/bus/pci/devices/<xhci_bdf>/power/control`).
- **Tradeoff:** Does **not** reduce average latency—under active high-FPS gameplay the CPU and USB bus rarely sleep anyway. Acts strictly as insurance against rare micro-xruns at ultra-low quantums.

---

## Reference Benchmark Testbed

The Ultra (`32`-frame) measurements in this repo (`~5.12ms` USB physical ALSA+USB delay, `~6.5–7.3ms` end-to-end) were verified on:
- **CPU / GPU:** AMD Ryzen 7 7700 + Radeon RX 9070 XT
- **Audio / Mic:** Focusrite Scarlett Solo 4th Gen (USB 2.0) + Fifine USB Mic
- **Input:** SayoDevice O3C (8000Hz) + Wacom CTL-480 (1000Hz, OpenTabletDriver `Nice -11`)
- **OS / Display:** Arch Linux (`linux-cachyos`, `scx_lavd`), Hyprland (`2560x1440 @ 360Hz OLED`, 8-bit SDR Direct Scanout + Tearing)
