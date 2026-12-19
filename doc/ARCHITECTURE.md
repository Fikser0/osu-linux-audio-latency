# Linux Gaming Audio Architecture & Timing Breakdown

This document explains how audio flows from Linux games (**osu!lazer**, **Steam/Proton**, and native titles) to your headphones through PipeWire, WirePlumber, ALSA, and the kernel—covering both **onboard PCIe HDA sound cards** and **external USB DACs**.

---

## The Signal Chain

```mermaid
flowchart TD
    A1["osu!lazer / Native ALSA Game"] -->|"ALSA PCM API (PIPEWIRE_ALSA)"| B1["pipewire-alsa"]
    A2["Steam / Proton / SDL / CS2"] -->|"PulseAudio / PipeWire API (PULSE_LATENCY_MSEC)"| B2["pipewire-pulse / libpipewire"]
    B1 -->|"Shared Memory Ring"| C["PipeWire Graph (clock.force-quantum)"]
    B2 -->|"Shared Memory Ring"| C
    C -->|"SPA ALSA Plugin (period-size + headroom)"| D1["Onboard PCIe HDA (snd_hda_intel)"]
    C -->|"SPA ALSA Plugin (disable-batch = true)"| D2["USB DAC / Headset / ALC4080 (snd-usb-audio)"]
    D1 -->|"PCIe DMA Ring (~0.7-2.5ms)"| E1["Onboard Codec -> 3.5mm Analog Out"]
    D2 -->|"xHCI USB Isochronous URBs (~4.4ms FIFO)"| E2["External USB DAC -> Headphone Out"]
```

---

## Latency Components: Onboard PCIe HDA vs External USB DAC

| Stage | Mechanism | Onboard PCIe HDA (`snd_hda_intel`, 48kHz) | External USB DAC (`snd-usb-audio`, 44.1kHz) | Controlled By |
|---|---|---|---|---|
| **1. Game & Client Buffer** | BASS / `pipewire-alsa` or `pipewire-pulse` client ring | ~1.3–2.6 ms (64) / ~0.7–1.3 ms (32) | ~1.45–2.9 ms (64) / ~0.7–1.45 ms (32) | `PIPEWIRE_ALSA`, `PULSE_LATENCY_MSEC`, `OSU_TEMP_TESTING_BASS_CONFIG_DEV_PERIOD` |
| **2. PipeWire Graph** | Quantum DSP processing slice | **1.33 ms** (64) / **0.67 ms** (32) | **1.45 ms** (64) / **0.725 ms** (32) | `clock.force-quantum`, `PIPEWIRE_LATENCY` |
| **3. ALSA Ring Fill (`appl - hw`)** | Hardware driver ring buffer fill | **~0.7 – 1.5 ms** | **~0.6 – 1.5 ms** | `api.alsa.period-size`, `api.alsa.headroom` |
| **4. Bus / Transport FIFO** | PCIe DMA vs USB Isochronous URB queue | **~0.2 – 1.0 ms** (PCIe DMA) | **~4.4 ms** (USB URB FIFO) | `disable-batch = true` (USB) & dedicated xHCI |
| **ALSA Hardware Delay (`delay`)** | `/proc/asound/cardX/pcm0p/sub0/status` | **~2.0 – 5.0 ms** | **~5.1 – 8.0 ms** | WirePlumber + Wrapper |

*(Note: Many newer AM5/LGA1700 motherboards use **Realtek ALC4080/ALC4082**, which is physically soldered on the motherboard but wired over an internal USB bus—so Linux drives it with `snd-usb-audio`, and it benefits from the USB rules automatically.)*

---

## The 9 Traps of Linux Gaming Audio & Input

### Trap 1: The Pro Audio Profile Fixed-Quantum Lock
- **Symptom:** Launching a game first sounds clean; opening Discord or a browser first makes the game crackle violently.
- **Cause:** WirePlumber defaults Pro Audio profiles to `api.alsa.disable-tsched = true` (Hardware IRQ mode), locking the hardware buffer to the *first* app that opens the device (e.g., 1024 frames for Discord).
- **Fix:** Force `api.alsa.disable-tsched = false` (timer-based scheduling) so PipeWire dynamically resizes the quantum.

---

### Trap 2: Hardware Ring Buffer Bloat
- **Symptom:** `pw-top` reports quantum `32` or `64`, yet audio still feels delayed by ~25ms and offset drifts between reboots.
- **Cause:** In timer mode (`tsched`), PipeWire changes the software quantum dynamically but **does not reopen ALSA `hw_params`**. If Discord opened the output first with a large period/headroom, the physical ALSA ring buffer stays stuck at ~1200+ samples (~27ms).
- **Fix:** Lock `api.alsa.period-size` (`64` safe / `32` ultra) and `api.alsa.headroom = 32` in `wireplumber/51-low-latency-audio.conf`.

---

### Trap 3: The `snd_usb_audio` `BATCH` Flag Multiplier (USB DACs & ALC4080)
- **Symptom:** Even with small period/headroom settings, USB audio devices report ~10–11ms of physical delay instead of ~5–6ms.
- **Cause:** `snd-usb-audio` sets `SNDRV_PCM_INFO_BATCH` because audio moves in USB Request Blocks (URBs). PipeWire's SPA ALSA plugin automatically **doubles** headroom when it sees `BATCH`.
- **Fix:** Set `api.alsa.disable-batch = true` on `~alsa_output\.usb-.*` nodes.

---

### Trap 4: `pipewire-alsa` `period-bytes` Frame Math & `min-avail: 58` Floor
- **Symptom:** Passing `PIPEWIRE_LATENCY="32/44100"` still results in `node.latency = "58/44100"` (`api.alsa.Controls = { min-avail: 58 }`).
- **Cause:** With `S32_LE` stereo (`4 bytes * 2 channels = 8 bytes/frame`), requesting a `period-bytes` smaller than `quantum * 8` causes `pipewire-alsa` to reject it and fall back to its internal `58`-frame floor.
- **Fix:** Set `period-bytes = quantum * 8` and `buffer-bytes = quantum * 16` (auto-calculated by both `game-latency-run.sh` and `osu-lazer-wrapper.sh`).

---

### Trap 5: PipeWire's `48000 Hz`-Only Default (`allowed-rates`)
- **Symptom:** `clock.force-rate 44100` succeeds without errors, yet `pw-top` stays stuck at `48000 Hz` and resamples 44.1kHz games like osu!.
- **Cause:** Upstream PipeWire defaults `default.clock.allowed-rates` to `[ 48000 ]`.
- **Fix:** Install `pipewire/10-rates.conf` (`default.clock.rate = 48000`, `default.clock.allowed-rates = [ 44100 48000 ]`). Keeping `48000` as the idle default avoids resampling Discord and 48kHz games while allowing 44.1kHz games to switch cleanly.

---

### Trap 6: Clock Master Inversion (USB & Onboard Microphones)
- **Symptom:** Random clicks, pops, or subtle pitch drift during voice calls or recording.
- **Cause:** If a USB microphone, 3.5mm onboard mic, or DAC capture channel has a higher `priority.driver` than your playback output, PipeWire makes the input device clock master and forces your headphones to adaptively resample against its crystal oscillator.
- **Fix:** Demote **all** `~alsa_input\..*` nodes to `priority.driver = 1000` and assign outputs `2500` (PCIe analog) / `3000` (USB).

---

### Trap 7: USB xHCI Controller & IRQ Contention (8000Hz Peripherals)
- **Symptom:** Subtle audio micro-jitter when spamming an 8000Hz keypad/mouse while using a USB DAC.
- **Cause:** 8000Hz HID devices trigger 8,000 xHCI interrupts/sec. Sharing the same physical xHCI controller (`Bus`) with USB Isochronous audio URBs causes IRQ contention.
- **Fix:** Plug USB DACs into a CPU-direct USB port on a separate `Bus` from 1000Hz–8000Hz keypads/mice (check with `audio-latency-doctor.sh` Section 5). *(Not an issue for onboard PCIe HDA audio.)*

---

### Trap 8: `.NET` Garbage Collection Priority Inversion Deadlock (`osu!lazer` & OpenTabletDriver)
- **Symptom:** `osu!lazer` runs smoothly for several songs, then freezes or silently exits when returning to Song Select.
- **Cause:** `.NET` GC uses Stop-The-World safepoints. Boosting managed C# threads (`Update (GameThread)`, `Draw`, or managed `Audio (GameThread)` running in `TS`) to `SCHED_FIFO` starves `SCHED_OTHER` GC workers, deadlocking the process.
- **Fix:** Boost **only** native audio threads (`Audio*:RR` and `alsa-pipewire:*`) to `SCHED_FIFO 75` with `-R` (`SCHED_RESET_ON_FORK`), and use `renice -n -11` (`SCHED_OTHER`) on the process and `otd-daemon`.

---

### Trap 9: Onboard HDA `power_save` Pops & WirePlumber Role-Based Ducking
- **Symptom A (Onboard PCIe HDA):** Audible pop/click and brief ~50–100ms audio wake-up delay whenever sound starts after silence.
  - **Fix:** Disable HDA sleep via `system/99-hda-no-powersave.conf` (`options snd_hda_intel power_save=0 power_save_controller=N`).
- **Symptom B (All Hardware):** Game volume suddenly drops by 70% when joining Discord/Vesktop/TeamSpeak voice calls.
  - **Fix:** WirePlumber 0.5+ defaults `linking.role-based.duck-level = 0.3`. Install `wireplumber/52-disable-ducking.conf` (`1.0`).
