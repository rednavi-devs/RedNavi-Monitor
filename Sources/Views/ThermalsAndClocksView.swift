import SwiftUI
import Charts

struct ThermalsAndClocksView: View {
    @ObservedObject var store: MonitorStore

    private var lang: AppLanguage { store.language }

    var body: some View {
        ResponsiveScrollContainer { width in
            VStack(alignment: .leading, spacing: 14) {
                if let p = store.primary {
                    clocksSection(p)
                    AdaptiveTwoColumn(width: width, breakpoint: 700) {
                        temperaturesCard(p)
                    } right: {
                        fanCurveCard(p)
                    }
                    AdaptiveTwoColumn(width: width, breakpoint: 680) {
                        powerVoltageCard(p)
                    } right: {
                        smuFeaturesCard(p)
                    }
                } else {
                    DashboardCard(lang.pick("無數據", "No Data"), symbol: "thermometer") {
                        Text(lang.pick("未偵測到作用中的 RedNavi GPU", "No active RedNavi GPU detected."))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func clocksSection(_ p: DriverInstanceSnapshot) -> some View {
        DashboardCard(
            lang.pick("多域頻率監測 (MHz)", "Multi-Domain Clocks (MHz)"),
            symbol: "waveform.path.ecg",
            trailing: AnyView(
                Text("Soft: \(Fmt.int(p.activeSoftMinMhz))–\(Fmt.int(p.activeSoftMaxMhz)) · HW: \(Fmt.int(p.dpmGfxMinMhz))–\(Fmt.int(p.dpmGfxMaxMhz)) MHz")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            )
        ) {
            Chart(store.history) { s in
                LineMark(x: .value("t", s.timestamp), y: .value("GFXCLK", s.gfxClkMhz), series: .value("s", "GFXCLK"))
                    .foregroundStyle(Palette.upstreamBadge)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                LineMark(x: .value("t", s.timestamp), y: .value("UCLK", s.uclkMhz), series: .value("s", "UCLK"))
                    .foregroundStyle(Palette.memory)
                    .lineStyle(StrokeStyle(lineWidth: 1.5))
                LineMark(x: .value("t", s.timestamp), y: .value("FCLK", s.fclkMhz), series: .value("s", "FCLK"))
                    .foregroundStyle(Palette.fan)
                    .lineStyle(StrokeStyle(lineWidth: 1.3))
                LineMark(x: .value("t", s.timestamp), y: .value("SOCCLK", s.socClkMhz), series: .value("s", "SOCCLK"))
                    .foregroundStyle(Palette.power)
                    .lineStyle(StrokeStyle(lineWidth: 1.3))
                if s.softMaxMhz > 0 {
                    LineMark(x: .value("t", s.timestamp), y: .value("Soft Max", s.softMaxMhz), series: .value("s", "Soft Max"))
                        .foregroundStyle(Palette.accent.opacity(0.65))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                }
            }
            .chartForegroundStyleScale([
                "GFXCLK": Palette.upstreamBadge,
                "UCLK": Palette.memory,
                "FCLK": Palette.fan,
                "SOCCLK": Palette.power,
                "Soft Max": Palette.accent
            ])
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 5))
            }
            .padding(.trailing, 2)
            .frame(maxWidth: .infinity)
            .frame(height: 190)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                miniChip("GFXCLK", Fmt.int(p.effectiveGfxMhz, suffix: " MHz"), Palette.upstreamBadge)
                miniChip("GFX Target", Fmt.int(p.gfxClkTargetMhz, suffix: " MHz"), Palette.upstreamBadge.opacity(0.75))
                miniChip("UCLK", Fmt.int(p.effectiveUclkMhz, suffix: " MHz"), Palette.memory)
                miniChip("FCLK", Fmt.int(p.fclkMhz, suffix: " MHz"), Palette.fan)
                miniChip("SOCCLK", Fmt.int(p.socClkMhz, suffix: " MHz"), Palette.power)
                miniChip("VCLK0", Fmt.int(p.vclk0Mhz, suffix: " MHz"), Palette.video)
                miniChip("DCLK0", Fmt.int(p.dclk0Mhz, suffix: " MHz"), Palette.video.opacity(0.75))
            }
        }
    }

    private func temperaturesCard(_ p: DriverInstanceSnapshot) -> some View {
        DashboardCard(lang.pick("溫度感測器與安全閾值 (°C)", "Thermal Sensors & Limits (°C)"), symbol: "thermometer.high") {
            VStack(spacing: 6) {
                KeyValueRow(key: lang.pick("Edge (核心邊緣)", "Edge"), value: Fmt.int(p.tempEdgeC, suffix: " °C"), valueColor: Palette.tempColor(p.tempEdgeC))
                KeyValueRow(key: lang.pick("Hotspot (熱點)", "Hotspot"), value: Fmt.int(p.tempHotspotC, suffix: " °C"), valueColor: Palette.tempColor(p.tempHotspotC))
                KeyValueRow(key: lang.pick("VRAM (記憶體)", "VRAM"), value: Fmt.int(p.tempMemC, suffix: " °C"), valueColor: Palette.tempColor(p.tempMemC))
                KeyValueRow(key: lang.pick("VRGFX (核心供電)", "VRGFX"), value: Fmt.int(p.tempVrGfxC, suffix: " °C"))
                KeyValueRow(key: lang.pick("VRSOC (SoC 供電)", "VRSOC"), value: Fmt.int(p.tempVrSocC, suffix: " °C"))
                KeyValueRow(key: "VRMEM0 / VRMEM1", value: "\(Fmt.int(p.tempVrMem0C, suffix: "°C")) / \(Fmt.int(p.tempVrMem1C, suffix: "°C"))")
                KeyValueRow(key: lang.pick("Intake (進風)", "Intake"), value: Fmt.int(p.tempIntakeC, suffix: " °C"))
                Divider()
                KeyValueRow(
                    key: lang.pick("PPTable 上限 (Edge/Hot/Mem)", "PPTable Limits (E/H/M)"),
                    value: "\(Fmt.int(p.ppTempLimitEdgeC)) / \(Fmt.int(p.ppTempLimitHotspotC)) / \(Fmt.int(p.ppTempLimitMemC)) °C"
                )
                KeyValueRow(
                    key: lang.pick("軟體關機 / HW CTF", "SW Shutdown / HW CTF"),
                    value: "\(Fmt.int(p.ppSwShutdownC, suffix: "°C")) / \(Fmt.int(p.ppHwCtfLimitC, suffix: "°C"))"
                )
            }
            Divider()
            Chart(store.history) { s in
                if s.tempHotspotC > 0 {
                    LineMark(x: .value("t", s.timestamp), y: .value("Hotspot", s.tempHotspotC), series: .value("s", "Hotspot"))
                        .foregroundStyle(Palette.accent)
                }
                if s.tempEdgeC > 0 {
                    LineMark(x: .value("t", s.timestamp), y: .value("Edge", s.tempEdgeC), series: .value("s", "Edge"))
                        .foregroundStyle(Palette.warning)
                }
            }
            .chartYScale(domain: 20...115)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4))
            }
            .padding(.trailing, 2)
            .frame(maxWidth: .infinity)
            .frame(height: 110)
        }
    }

    private func fanCurveCard(_ p: DriverInstanceSnapshot) -> some View {
        DashboardCard(
            lang.pick("風扇與 OverDrive 曲線 (唯讀)", "Fan & OverDrive Curve (Read-only)"),
            symbol: "fan.fill",
            trailing: AnyView(
                StatusPill(
                    text: "\(Fmt.int(p.fanRpm, suffix: " RPM")) · \(Fmt.int(p.fanPwmPct, suffix: "%"))",
                    color: Palette.fan
                )
            )
        ) {
            if !p.odFanCurve.isEmpty {
                Chart {
                    ForEach(p.odFanCurve) { pt in
                        LineMark(x: .value("°C", pt.tempC), y: .value("PWM %", pt.pwmPct))
                            .foregroundStyle(Palette.fan)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                        PointMark(x: .value("°C", pt.tempC), y: .value("PWM %", pt.pwmPct))
                            .foregroundStyle(Palette.fan)
                    }
                    if let hot = p.effectiveHotspotC, let pwm = p.fanPwmPct {
                        PointMark(x: .value("Hotspot", Double(hot)), y: .value("PWM", Double(pwm)))
                            .foregroundStyle(Palette.accent)
                            .symbolSize(90)
                    }
                }
                .chartXScale(domain: 25...110)
                .chartYScale(domain: 0...105)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 5))
                }
                .padding(.trailing, 2)
                .frame(maxWidth: .infinity)
                .frame(height: 150)
            } else {
                Text(lang.pick(
                    "目前未取得 6 點 OverDrive 風扇曲線表（可能尚未連接 SMU 直讀通道）。",
                    "6-point OverDrive fan curve unavailable (SMU direct channel may not be connected)."
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(minHeight: 72, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 6) {
                KeyValueRow(
                    key: lang.pick("Zero RPM 停轉", "Zero RPM"),
                    value: (p.ppFanZeroRpmEnabled ?? p.odFanZeroRpmEnabled) == true
                        ? lang.pick(
                            "啟用 (停 \(Fmt.int(p.ppFanStopHotspotC, suffix: "°C")) / 啟 \(Fmt.int(p.ppFanStartHotspotC, suffix: "°C")))",
                            "On (stop \(Fmt.int(p.ppFanStopHotspotC, suffix: "°C")) / start \(Fmt.int(p.ppFanStartHotspotC, suffix: "°C")))"
                        )
                        : lang.pick("關閉", "Off")
                )
                KeyValueRow(key: lang.pick("風扇目標溫度", "Target Temp"), value: Fmt.int(p.ppFanTargetHotspotC ?? p.odFanTargetTempC, suffix: " °C"))
                KeyValueRow(key: lang.pick("最低 PWM / 最大 RPM", "Min PWM / Max RPM"), value: "\(Fmt.int(p.ppFanPwmMin, suffix: "%")) / \(Fmt.int(p.ppFanMaxRpm, suffix: " RPM"))")
                KeyValueRow(key: lang.pick("靜音目標 / 上限轉速", "Acoustic Target / Limit"), value: "\(Fmt.int(p.ppAcousticTargetRpm)) / \(Fmt.int(p.ppAcousticLimitRpm)) RPM")
            }

            Text(lang.pick(
                "提示：Navi 33 P4 風扇轉速由韌體 PMFW 自動管理。透過「策略切換」調低頻率上限與 PPT 功耗上限，可有效降溫並讓風扇保持低噪。",
                "Tip: Navi 33 P4 fan speed is managed by PMFW. Lowering max clock and PPT in Strategy keeps temperatures and noise down."
            ))
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func powerVoltageCard(_ p: DriverInstanceSnapshot) -> some View {
        DashboardCard(lang.pick("功耗與供電電壓", "Power & Voltages"), symbol: "bolt.fill") {
            VStack(spacing: 6) {
                KeyValueRow(key: lang.pick("Board Power (整卡)", "Board Power"), value: Fmt.int(p.boardPowerW, suffix: " W"), valueColor: Palette.power)
                KeyValueRow(key: lang.pick("Socket Power (晶片)", "Socket Power"), value: Fmt.int(p.socketPowerW, suffix: " W"))
                KeyValueRow(key: lang.pick("PPTable AC PPT 上限", "PPTable AC PPT Limit"), value: Fmt.int(p.ppPptLimitAcW, suffix: " W"))
                KeyValueRow(key: lang.pick("安全 PPT 可調範圍", "Safe PPT Range"), value: "\(p.validPptRange.lowerBound)–\(p.validPptRange.upperBound) W")
                Divider()
                KeyValueRow(key: lang.pick("VDDGFX (核心電壓)", "VDDGFX"), value: Fmt.int(p.vddGfxMv, suffix: " mV"))
                KeyValueRow(key: lang.pick("VDDSOC (SoC 電壓)", "VDDSOC"), value: Fmt.int(p.vddSocMv, suffix: " mV"))
                KeyValueRow(key: lang.pick("VMEMP (顯存電壓)", "VMEMP"), value: Fmt.int(p.vmempMv, suffix: " mV"))
            }
            Divider()
            Chart(store.history) { s in
                AreaMark(x: .value("t", s.timestamp), y: .value("W", s.powerW))
                    .foregroundStyle(Palette.power.opacity(0.18))
                LineMark(x: .value("t", s.timestamp), y: .value("W", s.powerW))
                    .foregroundStyle(Palette.power)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4))
            }
            .padding(.trailing, 2)
            .frame(maxWidth: .infinity)
            .frame(height: 95)
        }
    }

    private func smuFeaturesCard(_ p: DriverInstanceSnapshot) -> some View {
        let lo = p.runningFeaturesLo
        let bits: [(String, UInt32)] = [
            ("DPM GFXCLK", 1 << 1),
            ("DPM UCLK", 1 << 3),
            ("DPM FCLK", 1 << 4),
            ("DPM SOCCLK", 1 << 5),
            ("DS UCLK", 1 << 16),
            ("GFXOFF", 1 << 19),
            ("Throttlers", 1 << 24),
            ("Fan Control", 1 << 30)
        ]

        return DashboardCard(lang.pick("SMU 韌體特性與節流狀態", "SMU Features & Throttlers"), symbol: "cpu") {
            VStack(spacing: 6) {
                KeyValueRow(key: lang.pick("SMU 版本 / Driver IF", "SMU / Driver IF"), value: "\(p.smuVersionHex) / \(p.driverIfVersionHex)")
                KeyValueRow(key: "Features Lo / Hi", value: String(format: "0x%08x / 0x%08x", p.runningFeaturesLo, p.runningFeaturesHi))
                KeyValueRow(
                    key: "Throttler Mask",
                    value: String(format: "0x%08x", p.throttlerMask),
                    valueColor: p.throttlerMask == 0 ? Palette.healthy : Palette.warning
                )
                KeyValueRow(key: "Metrics Counter", value: "\(p.metricsCounter)")
                KeyValueRow(key: lang.pick("Governor 切換次數", "Governor Transitions"), value: "\(Fmt.int(p.govTransitions))")
            }
            Divider()
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 6)], spacing: 6) {
                ForEach(bits, id: \.0) { name, mask in
                    let on = (lo & mask) != 0
                    HStack(spacing: 5) {
                        Circle()
                            .fill(on ? Palette.healthy : Color.secondary.opacity(0.3))
                            .frame(width: 6, height: 6)
                        Text(name)
                            .font(.system(size: 10.5, weight: on ? .semibold : .regular))
                            .foregroundStyle(on ? .primary : .tertiary)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 6).fill(on ? Palette.healthy.opacity(0.10) : Color.primary.opacity(0.03)))
                }
            }
        }
    }

    private func miniChip(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.08)))
    }
}
