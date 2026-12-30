import SwiftUI
import AppKit

struct MenuBarView: View {
    @ObservedObject var store: MonitorStore
    @AppStorage("menuBarStyle") private var menuBarStyle: String = "compact"
    @Environment(\.openWindow) private var openWindow

    private var lang: AppLanguage { store.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            if let p = store.primary {
                headerSection(p)
                Divider()
                metricsGrid(p)
                Divider()
                systemMiniRow
                Divider()
                dualDriverMiniStrip
                Divider()
                strategyButtons(p)
                Divider()
                preferencesRows
                Divider()
                footerActions
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("RedNavi Monitor")
                        .font(.system(size: 13, weight: .bold))
                    Text(lang.pick("未偵測到作用中的 RedNavi 驅動。", "No active RedNavi driver detected."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Divider()
                    systemMiniRow
                    Divider()
                    preferencesRows
                    Divider()
                    footerActions
                }
            }
        }
        .padding(14)
        .frame(width: 326)
    }

    private func headerSection(_ p: DriverInstanceSnapshot) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "cpu.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Palette.accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(p.modelName)
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)
                Text(p.telemetrySource.label(lang))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            StatusPill(
                text: p.kind.shortName(lang),
                color: p.kind == .privateP4 ? Palette.privateBadge : Palette.upstreamBadge
            )
        }
    }

    private func metricsGrid(_ p: DriverInstanceSnapshot) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            miniStat(lang.pick("核心負載", "GPU Load"), Fmt.int(p.effectiveUtilPct, suffix: "%"), Palette.utilColor(p.effectiveUtilPct))
            miniStat(lang.pick("熱點溫度", "Hotspot"), Fmt.int(p.effectiveHotspotC, suffix: "°C"), Palette.tempColor(p.effectiveHotspotC))
            miniStat(lang.pick("風扇轉速", "Fan"), p.fanRpm.map { "\($0)" } ?? "--", Palette.fan, unit: "RPM")
            miniStat("GFXCLK", p.effectiveGfxMhz.map { "\($0)" } ?? "--", Palette.upstreamBadge, unit: "MHz")
            miniStat(lang.pick("功耗", "Power"), Fmt.int(p.effectivePowerW, suffix: "W"), Palette.power)
            miniStat(lang.pick("VCN 硬解編", "VCN"), Fmt.int(p.effectiveVcnPct, suffix: "%"), Palette.video)
        }
    }

    private var systemMiniRow: some View {
        let cpu = store.system.cpu
        let mem = store.system.memory
        let io = store.system.totalReadBytesPerSec + store.system.totalWriteBytesPerSec
        return LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            miniStat("CPU", String(format: "%.0f%%", cpu.totalUsagePct), cpu.totalUsagePct >= 85 ? Palette.critical : Palette.upstreamBadge)
            miniStat("RAM", String(format: "%.0f%%", mem.usagePct), mem.usagePct >= 88 ? Palette.critical : Palette.memory)
            miniStat(lang.pick("硬碟 I/O", "Disk I/O"), Fmt.rateMBs(io), Palette.fan)
        }
    }

    private var dualDriverMiniStrip: some View {
        HStack(spacing: 8) {
            StatusPill(
                text: lang.pick(
                    "上游：\(store.upstreamDriver != nil ? "已載入" : "待機")",
                    "Up: \(store.upstreamDriver != nil ? "On" : "Idle")"
                ),
                color: store.upstreamDriver != nil ? Palette.healthy : .secondary
            )
            StatusPill(
                text: lang.pick(
                    "私有 P4：\(store.privateDriver != nil ? "已載入" : "未載入")",
                    "P4: \(store.privateDriver != nil ? "On" : "Off")"
                ),
                color: store.privateDriver != nil ? Palette.privateBadge : .secondary
            )
            Spacer(minLength: 4)
            if let p = store.primary {
                Text("VRAM \(p.vramUsedBytes.map { String(format: "%.1fG", Double($0) / 1_073_741_824.0) } ?? "--")")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func strategyButtons(_ p: DriverInstanceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(lang.pick("策略切換", "Strategy"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(
                    p.govEnabled
                        ? lang.pick("動態 \(Fmt.int(p.activeSoftMinMhz))–\(Fmt.int(p.activeSoftMaxMhz))", "Dyn \(Fmt.int(p.activeSoftMinMhz))–\(Fmt.int(p.activeSoftMaxMhz))")
                        : lang.pick("固定 \(Fmt.int(p.activeSoftMinMhz))–\(Fmt.int(p.activeSoftMaxMhz))", "Fixed \(Fmt.int(p.activeSoftMinMhz))–\(Fmt.int(p.activeSoftMaxMhz))")
                )
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
            }
            HStack(spacing: 6) {
                ForEach(StrategyPreset.allCases) { preset in
                    let isSelected = store.activePresetGuess == preset
                    let color = Palette.presetColor(preset)
                    Button {
                        store.applyPreset(preset)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: preset.symbol)
                                .font(.system(size: 10.5))
                            Text(preset.shortTitle(lang))
                                .font(.system(size: 11, weight: .semibold))
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .foregroundStyle(isSelected ? .white : color)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(isSelected ? color : color.opacity(0.13))
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!p.canControlStrategy || store.isApplyingStrategy)
                }
            }
        }
    }

    private var preferencesRows: some View {
        VStack(spacing: 7) {
            HStack {
                Text(lang.pick("桌面小工具", "Desktop Widget"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Toggle("", isOn: $store.desktopWidgetEnabled)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .labelsHidden()
            }
            if store.desktopWidgetEnabled {
                HStack(spacing: 6) {
                    Picker("", selection: $store.desktopWidgetSize) {
                        ForEach(DesktopWidgetSize.allCases) { sz in
                            Text(sz.shortLabel(lang)).tag(sz)
                        }
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .labelsHidden()

                    Button {
                        store.desktopWidgetPlacement = (store.desktopWidgetPlacement == .desktop) ? .floating : .desktop
                    } label: {
                        Image(systemName: store.desktopWidgetPlacement == .floating ? "pin.fill" : "pin")
                            .frame(width: 18)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(store.desktopWidgetPlacement.label(lang))
                }
            }
            HStack {
                Text(lang.pick("狀態欄顯示", "Menu Bar Display"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $menuBarStyle) {
                    Text(L10n.menuBarStyleName("compact", lang: lang)).tag("compact")
                    Text(L10n.menuBarStyleName("tempPower", lang: lang)).tag("tempPower")
                    Text(L10n.menuBarStyleName("full", lang: lang)).tag("full")
                    Text(L10n.menuBarStyleName("iconOnly", lang: lang)).tag("iconOnly")
                }
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 156)
            }
            HStack {
                Text(lang.pick("介面語言", "Language"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $store.language) {
                    ForEach(AppLanguage.allCases) { item in
                        Text(item.nativeName).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .frame(width: 156)
            }
        }
    }

    private var footerActions: some View {
        HStack(spacing: 6) {
            Button(lang.pick("打開主視窗", "Open Window")) {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            Button(store.isPaused ? lang.pick("繼續", "Resume") : lang.pick("暫停", "Pause")) {
                store.isPaused.toggle()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button {
                store.reopenOnboarding()
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(lang.pick("重新開啟設置引導", "Open Setup Guide"))

            Spacer(minLength: 4)

            Button(lang.pick("結束", "Quit")) {
                NSApp.terminate(nil)
            }
            .buttonStyle(.plain)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
    }

    private func miniStat(_ label: String, _ value: String, _ color: Color, unit: String = "") -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 9.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .lineLimit(1)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(color.opacity(0.08)))
    }
}
