# RedNavi Monitor

RedNavi Monitor is a standalone SwiftUI app for the **Radeon RX 7600 (Navi 33)**
on Intel Macs. Track GPU clocks, temperatures, power, fan speed and memory usage
in the main window, menu bar or desktop widget. The app also shows system load,
video activity and per-process GPU statistics when the driver provides them.

RedNavi Monitor 是獨立的 macOS 監測工具，支援繁體中文與英文。你可以在主視窗、
選單列或桌面小工具查看 GPU 時脈、溫度、功耗、風扇轉速及顯示記憶體用量。

## Build and run / 編譯與執行

Use an Intel Mac running macOS 14 or later with Xcode command line tools and
the macOS SDK. This repository includes the C telemetry bridge, driver interface
definitions and icon generator. You can build and test without a driver checkout.

```sh
git clone https://github.com/rednavi-devs/RedNavi-Monitor.git
cd RedNavi-Monitor
make test
./build.sh
open build/RedNaviMonitor.app
```

`make test` checks GPU clock selection using sample readings. The build script
compiles the app and its helper for local use, applies an ad hoc signature and
verifies the bundle. It leaves the installed app and driver untouched.

在 Intel Mac 上使用 macOS 14 或以上版本及 Xcode 命令列工具，即可按以上步驟
獨立編譯。測試使用模擬讀數，毋須安裝驅動。要查看實時 GPU 數據，請先確認
系統已載入相容的 RedNavi 驅動。

## Driver support / 驅動支援

- [RedNavi](https://github.com/rednavi-devs/RedNavi) (`org.rednavi.RedNavi`)
  provides read-only monitoring. Available readings depend on the driver version.
- [Navi 33 P4](https://github.com/darrenintr/RedNavi_navi33) (`org.rednavi.Navi33P4`)
  supports direct SMU telemetry. The app enables power management controls only
  when direct telemetry is available, the driver exposes `RN_CAP_SMU_DPM_SET`
  and the SMU is outside quarantine.

**Applying a power profile changes GPU settings.** The bundled
`rednavi-dpm-ctl` helper requests administrator authorization for these changes.
You can monitor the GPU without applying a profile.

上游驅動提供唯讀監測。相容的 P4 驅動另可調整時脈與功耗上限。套用策略會更改
GPU 設定，並要求管理員授權。只查看數據時無需套用策略。

## Source and releases

The first source snapshot here is **1.0.1 (build 2)**. The earlier
[1.0.0 binary prerelease](https://github.com/darrenintr/RedNavi_navi33/releases/tag/monitor-v1.0.0)
remains available in the driver repository.

Licensed under the [BSD 3-Clause License](LICENSE).
