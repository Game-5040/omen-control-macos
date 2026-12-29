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
- **Silicon-Calibrated 9955HX CPPC (`33.1 MHz/perf`) & Background Serial Polling**: Automatically enables CPPC (`en=1`) on cold boot, filters cross-core `kern.cpufreq` spikes, skips kernel `IODelay` sysctls when the panel is hidden, never opens `NVRM` in `iGPU` mode, and only reads `kern.ecdump1 (0xBA)` on demand when battery-throttled (`≤700 MHz` for `≥2` ticks).
- **4-Layer Anti-Boot-Fan-Ramp & S0ix Sleep Handover** (44/44 unit tests passing):
  1. 60 s boot / 30 s cold-start quiet window (EMA seed `≤60°C`, output `≤50%`, bypassed only on 3 consecutive `≥95°C` reads);
  2. Delayed takeover (`≥2` valid samples) & zero blind writes in `EC Auto`;
  3. `5..110°C` EC `0x57` dirty-read filter + 3-sample overheat confirmation;
  4. EMA smoothing + asymmetric hysteresis + official `ECFanPMIO 2.0` `≥10 s` re-entry throttle + automatic EC `srp1` silent-drift recovery.
  - Registers `IORegisterForSystemPower` (`kIOMessageSystemWillSleep`), `NSWorkspace.willSleepNotification`, `willPowerOffNotification`, and `SIGTERM`/`SIGINT` to suspend queued fan writes and verify `ctrl=0x00 / manual=0` before S0ix sleep or shutdown; debounces wake power-state re-evaluation by `1.8 s`.
- **Embedded WidgetKit Extension**: `OMENWidget.appex` displays live CPU temperature, fan RPM, CPU power, and GPU mode, opening the dashboard via `omencontrol://dashboard` (backward-compatible with `cpuctl://dashboard`).

---

## Build & Install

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

## Related Projects & Credits

- Full HP OMEN 16 (8F06) macOS 26 guide: [**`Game-5040/hackintosh-hp-8f06-macos26`**](https://github.com/Game-5040/hackintosh-hp-8f06-macos26)
- Zero-BIOS 3-mode GPU MUX switcher & 610M patches: [**`Game-5040/gpumux-610m-macos`**](https://github.com/Game-5040/gpumux-610m-macos)
- S0ix `<10 W` true CC6 sleep & fan-off: [**`Game-5040/s0ix-sleep-macos`**](https://github.com/Game-5040/s0ix-sleep-macos)
- RTX 5070 temperature kext: [**`Game-5040/gputemp-macos`**](https://github.com/Game-5040/gputemp-macos)
- Upstream EC register map & `ECFanPMIO.kext` interface by [**`xiaoyizpast/Hackintosh-OMEN-8f06`**](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06).

## License

[MIT](LICENSE)
