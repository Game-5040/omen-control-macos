# OMEN Control for macOS 26

[中文](README.md) | [English](README.en.md)

面向 **HP OMEN 16-ap1xxx（主板 `103c:8f06` · AMD Ryzen 9 9955HX · Radeon 610M + RTX 5070 Laptop）** 在 **macOS 26 (Tahoe)** 下的原生 **SwiftUI + AppKit + Liquid Glass + WidgetKit** 硬件控制中心。

零 Electron / 零 WebView，统一整合 **CPU CPPC 频率上限与 EC 功耗墙、双风扇 6 点曲线与 4 层防狂转调度、免 F10 核显/独显切换、S0ix 睡眠停扇交接与开盖唤醒控制、实时硬件 Bento 监视与原生告警弹窗**。

![OMEN Control macOS 26 Liquid Glass Icons & Status Bar](docs/screenshots/icon_showcase.png)

---

## 应用内实机界面预览

| 核显模式 · 樱花冰蓝（浅色） | 核显模式 · 樱花冰蓝（深色） | 独显 240Hz · 狂暴满血 |
| :---: | :---: | :---: |
| ![iGPU Light](docs/screenshots/home_igpu_light.png) | ![iGPU Dark](docs/screenshots/home_igpu_dark.png) | ![dGPU Light](docs/screenshots/home_dgpu_light.png) |

| 离电手动风扇 & 驱动兼容提示 | 6 点可拖拽风扇曲线编辑器 | 高级电源、功耗墙与 S0ix 睡眠 |
| :---: | :---: | :---: |
| ![Fan Manual](docs/screenshots/home_fan_manual.png) | ![Curve Editor](docs/screenshots/curve_editor.png) | ![Power & Sleep](docs/screenshots/power_sleep.png) |

| 6 套双模式主题 & 液态玻璃设置 | 原生高温 / OCPC / 停转告警弹窗 |
| :---: | :---: |
| ![Settings Mint Dark](docs/screenshots/settings_mint_dark.png) | ![Alert Modal](docs/screenshots/alert_hot.png) |

---

## 核心特性

### 1. 原生 macOS 26 Liquid Glass & 610M / 5070 双显卡渲染友好
- **锁定 `380 × 684 pt` 零高度跳变外框**：切换性能档、风扇三态（`自动 / 曲线 / 手动`）、显卡模式或展开重启确认浮层时，窗口总高度严格不跳动；二级页（曲线编辑 / 电源睡眠 / 运行诊断 / 设置）在框内平滑横向推入。
- **6 套浅 / 深双模式主题**：`樱花冰蓝 (Sakura)`、`海盐薄荷 (Mint)`、`薰衣草暮云 (Lavender)`、`蜜桃苏打 (Peach)`、`抹茶奶盖 (Matcha)`、`极光钛银 (Aurora)`，支持跟随系统 / 强制浅色 / 强制深色。
- **遵循 610M 性能红线**：交互胶囊、分段开关、滑条水滴拇指、浮层与弹窗使用 macOS 26 原生 `GlassEffectContainer` + `.glassEffect(...)` + `.glassEffectID`；静态 `2×2` Bento 卡片保持轻量化纯色描边，严禁“玻璃叠玻璃”；所有曲线与图标采用原生 SwiftUI `Path`（彻底规避 NullMoth `NVMTLDriver` 下 `SwiftUI.Canvas` 渐变着色异常）。
- **macOS 26 原生三态应用图标 + 裂菱状态栏**：通过 `scripts/prepare_icons.swift` + `xcrun actool 26.5` 编译出包含 `NSAppearanceNameAqua`（浅色）、`NSAppearanceNameDarkAqua`（深色）、`ISAppearanceTintable`（透明玻璃）的原生 `Assets.car` 与 10 尺寸兜底 `AppIcon.icns`；菜单栏采用 18×18 pt「直角切口 · 裂菱核心」模板图标（左图标右温度，自动适配浅/深色菜单栏）。
- **内置 WidgetKit 桌面小组件**：`OMENWidget.appex` 实时显示 CPU 温度、风扇转速、功耗与当前显卡模式，点击经 `omencontrol://dashboard`（兼容 `cpuctl://dashboard`）一键呼出主面板。

### 2. 9955HX 实测标定与精准硬件遥测（零主线程阻塞）
- **独立后台串行队列 + 隐藏省电降频（0.0% 隐藏 CPU）**：面板展开时 `1.5 s` 全量采样；面板隐藏后自动降频至 `2.5 s`、跳过带内核 `IODelay` 的 `kern.cpufreq`（50 ms）与 `kern.cpupower`（100 ms），并显式冻结隐藏态全部持续动画（风扇 `TimelineView`、玻璃光泽与曲线脉冲点），实测隐藏态后台 CPU 占用低至 `0.0%`；`iGPU` 模式下完全不打开 `NVRM` UserClient。
- **9955HX 硅片实测频率标定（`33.1 MHz/perf`）**：四档预设对齐 `节能 76 (2.52 GHz)` / `办公 100 (3.31 GHz)` / `均衡 120 (3.97 GHz)` / `狂暴 226 (5.40 GHz)`，拖动滑条实时联动上方四档胶囊；冷启动自动检测并启用 `CPPC en=1`，并过滤 `kern.cpufreq` 偶发跨核 APERF 尖峰。
- **动态单卡槽位 & 实时屏幕刷新率 & 闭环整机功耗**：
  - 主面板显卡切换胶囊、Bento 显卡卡片与桌面小组件均通过 `CGDisplayCopyDisplayMode` **实时读取当前主屏刷新率**（自动跟随系统 `60 / 120 / 165 / 240 Hz`，不再写死 `120Hz`）；
  - `iGPU (610M)`：读取 `debug.rmb_vram_prof` 真实 SMU 时钟 + `IOAccelerator` `512 MB` UMA（标示 `200 MB` 溢出阈值线，结合 GART ≥70% 组合压力预警）+ `6.0 GB` GART 共享池，标注 RTX 5070 物理断电状态；
  - `dGPU (RTX 5070)`：读取 `GPUTemp` 温度 + 无 root `NVRM` UserClient RPC（P-State / GPC 时钟）+ `12.0 GB` GDDR7 显存；
  - **整机功耗严格闭合**：离电态直读 `AppleSmartBattery` `Voltage × |InstantAmperage|`，插电态按 `CPU/APU + GPU + 基线` 精确闭合无负值；`kern.ecdump1` 零常态轮询，仅离电持续 `≤700 MHz` 时按需核验 `EC 0xBA == 05`（OCPC 过流限频）。

### 3. 4 层防开机狂转 + 全路径 S0ix 睡眠 / 关机安全交接
- **4 层防开机狂转状态机**（44 项边界单元测试全覆盖）：
  1. **开机 60 s / 冷启动 30 s 静音保护窗**：初始 EMA 封顶 `≤60°C`、输出封顶 `≤50%`，仅连续 3 次有效读数 `≥95°C` 才紧急解除；
  2. **延迟接管 + 自动态零盲写**：`自动` 档不写手动位且界面统一显示 `EC 自动`；`曲线` 档等待 `≥2` 次合法采样后再接管；
  3. **`EC 0x57` 脏读过滤 + 连续确认**：丢弃 `5..110°C` 外脏读（如 `0xF2 = 242°C`），连续 3 次 `≥92°C` 才触发高温告警；
  4. **EMA 平滑 + 非对称迟滞 + `srp1` 偏移追平**：升档 3 s / 降档 8 s + `2°C` 死区 + 官方 `ECFanPMIO 2.0` `≥10 s` 重进节流，并自动检测 HP EC 静默篡改 `0x34/0x35 (srp1)` 后自动重下发拉回目标转速。
- **S0ix 睡眠停扇 & 跨系统防残留**：通过 `IORegisterForSystemPower`（`kIOMessageSystemWillSleep`）+ `NSWorkspace.willSleepNotification` + `willPowerOffNotification` + `SIGTERM`/`SIGINT`，在入睡/关机/切卡重启前先在串行写队列内封锁写入、同步归还 `EC auto (ctrl=0x00, manual=0)` 并读回确认（最多重试 3 次），确保 `SleepHalt.kext` S0ix 睡眠正常停转 0 RPM 且进 Windows 无手动位残留。
- **睡醒电源状态重判 & 插拔电源 3 秒防抖（`v1.0.3`）**：唤醒后延迟 `1.8 s` 待电池状态稳定，AC/电池切换增加 3 s 防抖过滤 EC 瞬态毛刺；自动检测并自愈 `kern.ecpl` 静默归零（`ospl=0`），节能档默认功耗墙调优至 `28 W`。
- **深度省电引擎（`v1.0.3`，配合 `SleepHalt v2.13.5`）**：在「高级电源与睡眠」面板新增 **运行期 AMD CC6 + 全机 17/17 链路 PCIe ASPM L1**、**610M 离电/节能 600 MHz 动态降频** 与 **离电自动降刷（原样 / 120 Hz / 60 Hz）**，纯电池核显桌面功耗从 `56.2 W` 直降至 **`37.9 W`（-32.6%）**。

---

## 依赖环境

- **系统与编译工具**：macOS 26.0+（x86_64），Xcode 26（含 `swiftc`、`actool`、`iconutil`）
- **内核接口依赖**（本仓库仅含用户态程序，不修改 EFI / kext）：
  - `ECFanPMIO.kext`（兼容官方 `2.0` 与 fork `0.2.9`）
  - 可选：`SleepHalt.kext`（[`s0ix-sleep-macos`](https://github.com/Game-5040/s0ix-sleep-macos)）、`gpumux.sh`（[`gpumux-610m-macos`](https://github.com/Game-5040/gpumux-610m-macos)）、`GPUTemp.kext`（[`gputemp-macos`](https://github.com/Game-5040/gputemp-macos)）

---

## 快速构建与安装

> **直接下载预编译版本**：前往 [GitHub Releases](https://github.com/Game-5040/omen-control-macos/releases) 下载最新预编译包（当前源码版本 **`v1.0.3`**）解压后，直接执行 `sudo bash install.sh install` 即可（无需 Xcode）。如需从源码构建，请按以下步骤执行：

```bash
# 1. 编译主程序 + WidgetKit 小组件 + macOS 26 三外观液态玻璃图标（ad-hoc 签名）
bash build.sh

# 2. （可选）先以只读模式安全预览实时遥测（零写入，不与现有控制软件冲突）
"build/OMEN Control.app/Contents/MacOS/OMENControl" --readonly --show

# 3. （可选）命令行导出一次只读实机遥测快照
"build/OMEN Control.app/Contents/MacOS/OMENControl" --dump-telemetry

# 4. 单写者接管安装（自动时间戳备份旧 Zfan/CPUctl 与 LaunchAgents/Daemons、
#    校验并落盘 root:wheel 0755 helper + visudo 0440 sudoers、
#    启动后自动执行 5 项非破坏性实写冒烟验收，绝不触发重启）
sudo bash install.sh install
```

### 日常运维与一键回滚

```bash
bash install.sh status       # 查看部署状态、权限、进程与最新备份（无需 sudo）
bash install.sh upgrade      # 改完代码重新 build.sh 后无感就地升级（保留原回滚备份）
sudo bash install.sh smoke-test  # 单独执行非破坏性实写闭环冒烟验收
sudo bash install.sh rollback    # 幂等一键完整还原旧版 App 与系统 LaunchDaemons
```

### 运行单元测试（44 项边界测试）

```bash
SDK="$(xcrun --show-sdk-path)"
mkdir -p build/module-cache
swiftc -O -parse-as-library -module-cache-path build/module-cache \
  -sdk "$SDK" -target x86_64-apple-macosx26.0 -framework Foundation -framework IOKit \
  Sources/Models/OMENModels.swift \
  Sources/Backend/NVRMTelemetry.swift \
  Sources/Backend/FanSafetyScheduler.swift \
  Sources/Backend/HelperBridge.swift \
  Sources/Backend/HardwareTelemetry.swift \
  Tests/Phase3UnitTests.swift \
  -o build/Phase3UnitTests
./build/Phase3UnitTests
```

---

## 与 Game-5040 生态项目的联动说明

**OMEN Control** 并非孤立的监控面板，而是面向 HP OMEN 16（`103c:8f06` / Ryzen 9 9955HX / macOS 26）整套开源驱动栈的**统一用户态控制中枢**，与以下兄弟仓库深度联动（均按需探测，未安装对应驱动时自动降级隐藏而不报错）：

| 联动项目 | 联动接口与协同机制 |
|---|---|
| [**`Game-5040/gpumux-610m-macos`**](https://github.com/Game-5040/gpumux-610m-macos) | ① 主页「`iGPU` / `dGPU`」与设置页「`Hybrid`」切换按钮直接经特权 Helper 调用 `gpumux.sh switch <mode>`，**先复位 EC 风扇至自动再冷重启**，全程免进 F10 BIOS；② 核显态直读 `RembrandtGfx` 暴露的 `debug.rmb_vram_prof`（610M 实时 SMU 时钟）与 `debug.rmb_gtt_thresh_mb`（UMA→GART 溢出阈值刻度线），并实时读取 610M 240Hz eDP DSC 刷新率。 |
| [**`Game-5040/s0ix-sleep-macos`**](https://github.com/Game-5040/s0ix-sleep-macos) | ① 高级电源与睡眠页直接读写 `SleepHalt.kext` 的 `kern.s0halt_lidwake`（开盖唤醒开关）与 `kern.s0halt_dgpu_off`（核显态 RTX 5070 物理断电开关，断电后主面板自动将 GPU 功耗闭环记为 `0.0 W` 并显示 `5070 断电`）；② 通过 `IORegisterForSystemPower`（`kIOMessageSystemWillSleep`）在 `SleepHalt` 停扇前同步归还 EC `ctrl=0x00 / manual=0`，保障 S0ix 睡眠 0 RPM 停扇零竞态。 |
| [**`Game-5040/gputemp-macos`**](https://github.com/Game-5040/gputemp-macos) | 独显 / 混合模式下当 EC `0xB7` 未返回 GPU 温度时，自动回落读取 `GPUTemp.kext` 发布的 IORegistry / SMC（`TG0D`/`TG0P`）实时核心温度。 |
| [**`Game-5040/nvmtl-perfpack-macos`**](https://github.com/Game-5040/nvmtl-perfpack-macos) | 针对 NullMoth 3.4.1 `NVMTLDriver` 优化渲染管线（全量采用原生 SwiftUI `Path` 曲线彻底规避 `Canvas` 渐变着色异常），并与 `NVRM_FLUSH_TIMEOUT_MS=30000` 配合保障高显存 S0ix 唤醒稳定。 |
| [**`Game-5040/hackintosh-hp-8f06-macos26`**](https://github.com/Game-5040/hackintosh-hp-8f06-macos26) | 整机 OpenCore EFI、全栈硬件适配基线与实测文档主仓库（同系列还包含 [`acp6x-pdm-macos`](https://github.com/Game-5040/acp6x-pdm-macos) 内置双麦降噪、[`s5usbkill-macos`](https://github.com/Game-5040/s5usbkill-macos) 关机断电、[`voodooi2chid-amd-gpiopoll`](https://github.com/Game-5040/voodooi2chid-amd-gpiopoll) 146 Hz 触控板、[`sidecar-fit-macos`](https://github.com/Game-5040/sidecar-fit-macos) 随航适配）。 |

### 致谢

- 致谢上游 [**`xiaoyizpast/Hackintosh-OMEN-8f06`**](https://github.com/xiaoyizpast/Hackintosh-OMEN-8f06) 开源的 HP OMEN `103c:8f06` EC 寄存器地图与 `ECFanPMIO.kext` 接口设计。

## License

[MIT](LICENSE)
