# OMEN Control for macOS 26

[中文](README.md) | [English](README.en.md)

Native **SwiftUI + AppKit + macOS 26 Liquid Glass + WidgetKit** hardware control center for **HP OMEN 16-ap1xxx (Board `103c:8f06` · AMD Ryzen 9 9955HX · Radeon 610M + RTX 5070 Laptop)** running **macOS 26 (Tahoe)**.

Zero Electron / zero WebView. Unifies **CPU CPPC frequency ceiling & EC power limit, 6-point dual-fan curve with 4-layer anti-boot-ramp protection, zero-BIOS iGPU/dGPU MUX switching, S0ix sleep fan handover & LidWake control, real-time Bento hardware telemetry, and native modal alerts**.

![OMEN Control macOS 26 Liquid Glass Icons & Status Bar](docs/screenshots/icon_showcase.png)

---

## UI Showcase

| iGPU Mode · Sakura (Light) | iGPU Mode · Sakura (Dark) | dGPU 240Hz · Turbo |
| :---: | :---: | :---: |
| ![iGPU Light](docs/screenshots/home_igpu_light.png) | ![iGPU Dark](docs/screenshots/home_igpu_dark.png) | ![dGPU Light](docs/screenshots/home_dgpu_light.png) |

| Battery Manual Fan & Driver Hint | 6-Point Draggable Fan Curve Editor | Advanced Power, PL & S0ix Sleep |
| :---: | :---: | :---: |
| ![Fan Manual](docs/screenshots/home_fan_manual.png) | ![Curve Editor](docs/screenshots/curve_editor.png) | ![Power & Sleep](docs/screenshots/power_sleep.png) |

| 6 Dual-Mode Themes & Glass Settings | Native Overheat / OCPC / Stall Alerts |
| :---: | :---: |
| ![Settings Mint Dark](docs/screenshots/settings_mint_dark.png) | ![Alert Modal](docs/screenshots/alert_hot.png) |

---

## Key Features

- **Fixed `380 × 684 pt` Zero-Height-Jump Panel**: Switching performance presets, fan modes (`Auto / Curve / Manual`), GPU mode, or expanding the reboot confirmation overlay never shifts panel height; secondary pages push horizontally inside the frame.
- **Native macOS 26 Liquid Glass + 6 Dual-Mode Themes**: Uses `GlassEffectContainer`, `.glassEffect(...)`, and `.glassEffectID` on interactive controls while keeping static `2×2` Bento cards lightweight for 2-CU Radeon 610M. Pure SwiftUI `Path` curves eliminate `SwiftUI.Canvas` Metal gradient artifacts on NullMoth `NVMTLDriver`.
- **Native macOS 26 Light / Dark / Clear App Icons & Template Menu Bar Icon**: Compiles an Icon Composer `.icon` bundle via `xcrun actool 26.5` into `Assets.car` (`NSAppearanceNameAqua`, `NSAppearanceNameDarkAqua`, `ISAppearanceTintable`) plus a 10-size CPU-rasterized fallback `AppIcon.icns`, paired with an 18×18 pt Split-Diamond Core menu bar template icon (`left icon + right temperature`).
- **Silicon-Calibrated 9955HX CPPC (`33.1 MHz/perf`), 0.0% Idle Background CPU & Live Refresh Rate**: Automatically enables CPPC (`en=1`) on cold boot, filters cross-core `kern.cpufreq` spikes, pauses all hidden `TimelineView` / `repeatForever` animations when the panel is collapsed (`0.0%` hidden CPU), reads live display refresh rate (`60/120/165/240Hz`) via `CGDisplayCopyDisplayMode` across the main panel and WidgetKit extension, skips kernel `IODelay` sysctls when hidden, never opens `NVRM` in `iGPU` mode, and only reads `kern.ecdump1 (0xBA)` on demand when battery-throttled (`≤700 MHz` for `≥2` ticks).
- **4-Layer Anti-Boot-Fan-Ramp & S0ix Sleep Handover** (44/44 unit tests passing):
  1. 60 s boot / 30 s cold-start quiet window (EMA seed `≤60°C`, output `≤50%`, bypassed only on 3 consecutive `≥95°C` reads);
  2. Delayed takeover (`≥2` valid samples) & zero blind writes in `EC Auto`;
  3. `5..110°C` EC `0x57` dirty-read filter + 3-sample overheat confirmation;
  4. EMA smoothing + asymmetric hysteresis + official `ECFanPMIO 2.0` `≥10 s` re-entry throttle + automatic EC `srp1` silent-drift recovery.
  - Registers `IORegisterForSystemPower` (`kIOMessageSystemWillSleep`), `NSWorkspace.willSleepNotification`, `willPowerOffNotification`, and `SIGTERM`/`SIGINT` to suspend queued fan writes and verify `ctrl=0x00 / manual=0` before S0ix sleep or shutdown; debounces wake power-state re-evaluation by `1.8 s` and AC/battery transitions by `3 s` (`v1.0.3`), auto-heals silent `kern.ecpl` resets (`ospl=0`), and tunes Eco PL to `28 W`.
- **Deep Power Optimization Engine (`v1.0.3`, with `SleepHalt v2.13.5`)**: Adds UI toggles in *Power & Sleep* for **Runtime AMD CC6 + 17/17-Link PCIe ASPM L1**, **610M 600 MHz Battery/Eco Downclock**, and **Auto Battery Refresh-Rate Step-Down (`Keep / 120 Hz / 60 Hz`)**, cutting pure-battery iGPU desktop power from `56.2 W` to **`37.9 W` (-32.6%)**.
- **Embedded WidgetKit Extension**: `OMENWidget.appex` displays live CPU temperature, fan RPM, CPU power, and GPU mode, opening the dashboard via `omencontrol://dashboard` (backward-compatible with `cpuctl://dashboard`).

---

## Build & Install

> **Prebuilt Binary**: Download the latest release zip from [GitHub Releases](https://github.com/Game-5040/omen-control-macos/releases) (current source **`v1.0.3`**), unzip, and run `sudo bash install.sh install` directly (no Xcode required). To build from source:

```bash
# 1. Build app + WidgetKit extension + macOS 26 Light/Dark/Clear icons
bash build.sh

# 2. Optional safe read-only preview (zero hardware writes)
"build/OMEN Control.app/Contents/MacOS/OMENControl" --readonly --show

# 3. Single-writer install (backs up Zfan/CPUctl + LaunchAgents/Daemons with manifest,
#    installs root:wheel 0755 helper & visudo-verified 0440 sudoers, runs 5 non-destructive smoke tests)
sudo bash install.sh install

# 4. In-place upgrade / status / idempotent rollback
bash install.sh status
bash install.sh upgrade
sudo bash install.sh rollback
```

## Ecosystem Integration (Game-5040 Suite)

**OMEN Control** serves as the unified user-space control hub for the **HP OMEN 16 (`103c:8f06` / Ryzen 9 9955HX / macOS 26)** open-source driver suite. Every integration auto-detects at runtime and degrades gracefully if optional kexts are absent:

| Companion Project | Integration & Coordination |
|---|---|
| [**`Game-5040/gpumux-610m-macos`**](https://github.com/Game-5040/gpumux-610m-macos) | Invokes `gpumux.sh switch <igpu\|discrete\|hybrid>` via the whitelisted privileged helper (automatically resetting EC fan to `auto` before rebooting); reads live 610M SMU clock (`debug.rmb_vram_prof`) and the `200 MB` UMA→GART spill threshold (`debug.rmb_gtt_thresh_mb`). |
| [**`Game-5040/s0ix-sleep-macos`**](https://github.com/Game-5040/s0ix-sleep-macos) | Exposes UI toggles for `SleepHalt.kext` `kern.s0halt_lidwake` (LidWake) and `kern.s0halt_dgpu_off` (physical RTX 5070 power-off in iGPU mode, closing power math at `0.0 W`); uses `IORegisterForSystemPower` (`kIOMessageSystemWillSleep`) to verify EC `ctrl=0x00 / manual=0` before `SleepHalt` stops fans to 0 RPM. |
| [**`Game-5040/gputemp-macos`**](https://github.com/Game-5040/gputemp-macos) | Provides RTX 5070 Laptop GPU temperature fallback (`TG0D`/`TG0P` IORegistry) in `discrete` and `hybrid` modes when EC `0xB7` reports `0`. |
| [**`Game-5040/nvmtl-perfpack-macos`**](https://github.com/Game-5040/nvmtl-perfpack-macos) | Uses pure SwiftUI `Path` curves to avoid `NVMTLDriver` `SwiftUI.Canvas` gradient artifacts and pairs with `NVRM_FLUSH_TIMEOUT_MS=30000` for stable high-VRAM S0ix wakes. |
| [**`Game-5040/hackintosh-hp-8f06-macos26`**](https://github.com/Game-5040/hackintosh-hp-8f06-macos26) | Main HP OMEN 16 (8F06) macOS 26 system guide & EFI baseline (alongside [`acp6x-pdm-macos`](https://github.com/Game-5040/acp6x-pdm-macos), [`s5usbkill-macos`](https://github.com/Game-5040/s5usbkill-macos), [`voodooi2chid-amd-gpiopoll`](https://github.com/Game-5040/voodooi2chid-amd-gpiopoll), and [`sidecar-fit-macos`](https://github.com/Game-5040/sidecar-fit-macos)). |

### Credits

- Upstream EC register map & `ECFanPMIO.kext` interface by [**`xiaoyizpast/Hackintosh-OMEN-8f06`**](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06).

## License

[MIT](LICENSE)
