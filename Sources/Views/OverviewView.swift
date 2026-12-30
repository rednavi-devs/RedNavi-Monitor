import SwiftUI
import Charts

struct OverviewView: View {
    @ObservedObject var store: MonitorStore

    private var lang: AppLanguage { store.language }

    var body: some View {
        ResponsiveScrollContainer { width in
            VStack(alignment: .leading, spacing: 14) {
                if let p = store.primary {
                    headerBanner(p, width: width)
                    kpiGrid(p, width: width)
                    systemSnapshotStrip(width: width)
                    quickStrategyStrip(p, width: width)
                    chartsRow(p, width: width)
                    bottomSummaryRow(p, width: width)
                } else {
                    emptyState
                    systemSnapshotStrip(width: width)
                }
            }
        }
    }

    private var emptyState: some View {
        DashboardCard(
            lang.pick("未偵測到 RedNavi 驅動", "No RedNavi Driver Detected"),
            symbol: "exclamationmark.triangle"
        ) {
            Text(lang.pick(
                "目前 IORegistry 中找不到 RedNaviProbe 或 RedNaviAccel2 服務。請確認上游或私有 RedNavi kext 已載入，然後點選右上角重新整理。",
                "Could not find RedNaviProbe or RedNaviAccel2 in IORegistry. Verify that the upstream or private RedNavi kext is loaded, then click Refresh."
            ))
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func headerBanner(_ p: DriverInstanceSnapshot, width: CGFloat) -> some View {
        DashboardCard {
            if width >= 760 {
                HStack(alignment: .center, spacing: 14) {
                    bannerLeadingIcon
                    bannerIdentity(p)
                    Spacer(minLength: 10)
                    bannerTrailingStatus(alignment: .trailing)
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 12) {
                        bannerLeadingIcon
                        bannerIdentity(p)
                    }
                    Divider()
                    HStack(spacing: 8) {
                        bannerStatusPills
                        Spacer(minLength: 4)
                        if let updated = store.lastUpdated {
                            Text(lang.pick("更新 \(Fmt.timeHMS(updated))", "Updated \(Fmt.timeHMS(updated))"))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }
            }
        }
    }

    private var bannerLeadingIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Palette.accent.opacity(0.15))
                .frame(width: 46, height: 46)
            Image(systemName: "cpu.fill")
                .font(.system(size: 21))
                .foregroundStyle(Palette.accent)
        }
    }

    private func bannerIdentity(_ p: DriverInstanceSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowLayout(spacing: 6, lineSpacing: 5) {
                Text(p.modelName)
                    .font(.system(size: 16.5, weight: .bold))
                    .lineLimit(1)
                StatusPill(
                    text: p.kind.displayName(lang),
                    color: p.kind == .privateP4 ? Palette.privateBadge : Palette.upstreamBadge
                )
                StatusPill(
                    text: p.uapiLabel,
                    color: p.ifVersionOk ? Palette.healthy : Palette.warning,
                    dot: false
                )
                if p.quarantined {
                    StatusPill(text: lang.pick("SMU 已隔離", "SMU Quarantined"), color: Palette.critical)
                }
            }

            FlowLayout(spacing: 8, lineSpacing: 3) {
                Text(p.telemetrySource.label(lang))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                Text("·")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                Text("PCIe \(Fmt.pcieLink(rate: p.pcieRate, width: p.pcieWidth)) (\(p.pciDebug))")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                Text("·")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                Text(String(format: "%d×%d @ %.0f Hz %@", p.display.width, p.display.height, p.display.refreshHz, p.display.transport))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }

    private var bannerStatusPills: some View {
        FlowLayout(spacing: 6, lineSpacing: 4) {
            StatusPill(
                text: lang.pick(
                    "上游：\(store.upstreamDriver != nil ? "已載入" : "未載入")",
                    "Upstream: \(store.upstreamDriver != nil ? "Loaded" : "Idle")"
                ),
                color: store.upstreamDriver != nil ? Palette.healthy : .secondary
            )
            StatusPill(
                text: lang.pick(
                    "私有 P4：\(store.privateDriver != nil ? "已載入" : "未載入")",
                    "Private P4: \(store.privateDriver != nil ? "Loaded" : "Absent")"
                ),
                color: store.privateDriver != nil ? Palette.privateBadge : .secondary
            )
        }
    }

    private func bannerTrailingStatus(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 5) {
            bannerStatusPills
            if let updated = store.lastUpdated {
                Text(lang.pick("最後更新 \(Fmt.timeHMS(updated))", "Last update \(Fmt.timeHMS(updated))"))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func kpiGrid(_ p: DriverInstanceSnapshot, width: CGFloat) -> some View {
        let hot = p.effectiveHotspotC
        let vramRatio: Double? = {
            guard let u = p.vramUsedBytes, let t = p.vramTotalBytes, t > 0 else { return nil }
            return Double(u) / Double(t)
        }()
        let clkRatio: Double? = {
            guard let c = p.effectiveGfxMhz, let mx = p.dpmGfxMaxMhz, mx > 0 else { return nil }
            return Double(c) / Double(mx)
        }()
        let pwrRatio: Double? = {
            guard let w = p.effectivePowerW, let lim = p.ppPptLimitAcW, lim > 0 else { return nil }
            return Double(w) / Double(lim)
        }()
        let fanRatio: Double? = p.fanPwmPct.map { Double($0) / 100.0 }

        return LazyVGrid(columns: LayoutMetrics.kpiColumns(for: width, preferred: 4, spacing: 10), spacing: 10) {
            MetricTile(
                title: lang.pick("核心使用率", "GPU Utilization"),
                value: p.effectiveUtilPct.map(String.init) ?? "--",
                unit: "%",
                subtitle: "SMU GFX \(Fmt.int(p.gfxActivityPct, suffix: "%")) · Accel2 \(Fmt.int(p.accelUtilPct, suffix: "%"))",
                symbol: "speedometer",
                tint: Palette.utilColor(p.effectiveUtilPct),
                progress: p.effectiveUtilPct.map { Double($0) / 100.0 }
            )
            MetricTile(
                title: lang.pick("核心頻率 GFXCLK", "Core Clock GFXCLK"),
                value: p.effectiveGfxMhz.map(String.init) ?? "--",
                unit: "MHz",
                subtitle: lang.pick(
                    "範圍 \(Fmt.int(p.activeSoftMinMhz))–\(Fmt.int(p.activeSoftMaxMhz)) MHz",
                    "Range \(Fmt.int(p.activeSoftMinMhz))–\(Fmt.int(p.activeSoftMaxMhz)) MHz"
                ),
                symbol: "waveform.path.ecg",
                tint: Palette.upstreamBadge,
                progress: clkRatio
            )
            MetricTile(
                title: lang.pick("熱點溫度 Hotspot", "Hotspot Temp"),
                value: hot.map(String.init) ?? "--",
                unit: "°C",
                subtitle: "Edge \(Fmt.int(p.tempEdgeC, suffix: "°C")) · VRAM \(Fmt.int(p.tempMemC, suffix: "°C"))",
                symbol: "thermometer.high",
                tint: Palette.tempColor(hot),
                progress: hot.map { Double($0) / Double(p.ppTempLimitHotspotC ?? 110) }
            )
            MetricTile(
                title: lang.pick("風扇轉速", "Fan Speed"),
                value: p.fanRpm.map(String.init) ?? "--",
                unit: "RPM",
                subtitle: "PWM \(Fmt.int(p.fanPwmPct, suffix: "%"))" + zeroRpmSuffix(p),
                symbol: "fan.fill",
                tint: Palette.fan,
                progress: fanRatio
            )
            MetricTile(
                title: lang.pick("板卡功耗", "Board Power"),
                value: p.effectivePowerW.map(String.init) ?? "--",
                unit: "W",
                subtitle: lang.pick(
                    "Socket \(Fmt.int(p.socketPowerW, suffix: "W")) · AC 上限 \(Fmt.int(p.ppPptLimitAcW, suffix: "W"))",
                    "Socket \(Fmt.int(p.socketPowerW, suffix: "W")) · AC Limit \(Fmt.int(p.ppPptLimitAcW, suffix: "W"))"
                ),
                symbol: "bolt.circle.fill",
                tint: Palette.power,
                progress: pwrRatio
            )
            MetricTile(
                title: lang.pick("視頻硬解編 VCN", "Video Engine VCN"),
                value: p.effectiveVcnPct.map(String.init) ?? "--",
                unit: "%",
                subtitle: "VCLK0 \(Fmt.int(p.vclk0Mhz, suffix: " MHz")) · \(String(format: "%.1f", store.vcnSubmitsPerSec)) sub/s",
                symbol: "film.fill",
                tint: Palette.video,
                progress: p.effectiveVcnPct.map { Double($0) / 100.0 }
            )
            MetricTile(
                title: lang.pick("顯存 VRAM", "VRAM Usage"),
                value: p.vramUsedBytes.map { String(format: "%.2f", Double($0) / 1_073_741_824.0) } ?? "--",
                unit: p.vramTotalBytes.map { "/ \(String(format: "%.1f", Double($0) / 1_073_741_824.0)) GB" } ?? "GB",
                subtitle: lang.pick("可用 \(Fmt.bytesGB(p.vramFreeBytes))", "Free \(Fmt.bytesGB(p.vramFreeBytes))"),
                symbol: "memorychip.fill",
                tint: Palette.memory,
                progress: vramRatio
            )
            MetricTile(
                title: lang.pick("記憶體頻率 UCLK", "Memory Clock UCLK"),
                value: p.effectiveUclkMhz.map(String.init) ?? "--",
                unit: "MHz",
                subtitle: "FCLK \(Fmt.int(p.fclkMhz, suffix: "MHz")) · SOC \(Fmt.int(p.socClkMhz, suffix: "MHz"))",
                symbol: "gauge.medium",
                tint: Color.indigo,
                progress: nil
            )
        }
    }

    private func zeroRpmSuffix(_ p: DriverInstanceSnapshot) -> String {
        let supported = (p.ppFanZeroRpmEnabled ?? p.odFanZeroRpmEnabled) == true
        guard supported else { return "" }
        if p.fanRpm == 0 {
            return lang.pick(" · 停轉中", " · Zero RPM (stopped)")
        }
        return lang.pick(" · 支援停轉", " · Zero RPM ready")
    }

    private func systemSnapshotStrip(width: CGFloat) -> some View {
        let cpu = store.system.cpu
        let mem = store.system.memory
        let vol = store.system.primaryVolume
        return DashboardCard(
            lang.pick("系統資源快照 (CPU / RAM / 硬碟)", "System Snapshot (CPU / RAM / Disk)"),
            symbol: "desktopcomputer",
            trailing: AnyView(
                Button {
                    store.selectedTab = .system
                } label: {
                    HStack(spacing: 4) {
                        Text(lang.pick("查看詳情", "Details"))
                            .font(.system(size: 11, weight: .semibold))
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(Palette.upstreamBadge)
                }
                .buttonStyle(.plain)
            )
        ) {
            LazyVGrid(columns: LayoutMetrics.kpiColumns(for: width, preferred: 4, spacing: 10), spacing: 8) {
                systemMiniTile(
                    title: "CPU",
                    value: String(format: "%.1f%%", cpu.totalUsagePct),
                    detail: "\(cpu.physicalCores)C/\(cpu.logicalCores)T · " + String(format: "Load %.2f", cpu.loadAvg1),
                    color: cpu.totalUsagePct >= 85 ? Palette.critical : (cpu.totalUsagePct >= 60 ? Palette.warning : Palette.upstreamBadge),
                    progress: cpu.totalUsagePct / 100.0
                )
                systemMiniTile(
                    title: "RAM",
                    value: String(format: "%.0f%%", mem.usagePct),
                    detail: "\(Fmt.bytesAuto(mem.usedBytes)) / \(Fmt.bytesAuto(mem.totalBytes))",
                    color: mem.usagePct >= 88 ? Palette.critical : (mem.usagePct >= 72 ? Palette.warning : Palette.memory),
                    progress: mem.usagePct / 100.0
                )
                systemMiniTile(
                    title: lang.pick("硬碟 R / W", "Disk R / W"),
                    value: Fmt.rateMBs(store.system.totalReadBytesPerSec + store.system.totalWriteBytesPerSec),
                    detail: "R \(Fmt.rateMBs(store.system.totalReadBytesPerSec)) · W \(Fmt.rateMBs(store.system.totalWriteBytesPerSec))",
                    color: Palette.fan,
                    progress: nil
                )
                systemMiniTile(
                    title: lang.pick("系統硬碟", "Boot Disk"),
                    value: vol.map { String(format: "%.0f%%", $0.usagePct) } ?? "--",
                    detail: vol.map { lang.pick("可用 \(Fmt.bytesAuto($0.availableBytes))", "\(Fmt.bytesAuto($0.availableBytes)) free") } ?? "--",
                    color: (vol?.usagePct ?? 0) >= 90 ? Palette.critical : ((vol?.usagePct ?? 0) >= 78 ? Palette.warning : Palette.healthy),
                    progress: vol.map { $0.usagePct / 100.0 }
                )
            }
        }
    }

    private func systemMiniTile(title: String, value: String, detail: String, color: Color, progress: Double?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(value)
                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            if let progress {
                ProgressView(value: max(0, min(1, progress)))
                    .tint(color)
                    .controlSize(.small)
            }
            Text(detail)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
            Spacer(minLength: 0)
        }
        .padding(9)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 9).fill(color.opacity(0.06)))
    }

    private func quickStrategyStrip(_ p: DriverInstanceSnapshot, width: CGFloat) -> some View {
        DashboardCard(
            lang.pick("運行策略快速切換", "Quick Strategy Switch"),
            symbol: "slider.horizontal.3",
            trailing: AnyView(
                StatusPill(
                    text: p.govEnabled
                        ? lang.pick("動態調頻 ON (Tier \(p.govTier ?? 0))", "Governor ON (Tier \(p.govTier ?? 0))")
                        : lang.pick("動態調頻 OFF", "Governor OFF"),
                    color: p.govEnabled ? Palette.healthy : Palette.warning
                )
            )
        ) {
            Group {
                if width >= 660 {
                    HStack(spacing: 10) {
                        ForEach(StrategyPreset.allCases) { preset in
                            presetButton(preset, p)
                        }
                    }
                } else {
                    VStack(spacing: 8) {
                        ForEach(StrategyPreset.allCases) { preset in
                            presetButton(preset, p)
                        }
                    }
                }
            }
            if !p.canControlStrategy {
                Text(lang.pick(
                    "提示：目前載入的驅動未開啟 RN_CAP_SMU_DPM_SET（例如上游唯讀驅動或 SMU 被隔離），策略寫入按鈕已停用。",
                    "Note: The active driver does not expose RN_CAP_SMU_DPM_SET (e.g. read-only upstream driver or quarantined SMU). Strategy controls are disabled."
                ))
                .font(.system(size: 11))
                .foregroundStyle(Palette.warning)
                .fixedSize(horizontal: false, vertical: true)
            } else if let msg = store.lastStrategyMessage {
                Text(msg)
                    .font(.system(size: 11))
                    .foregroundStyle(store.lastStrategySuccess ? Palette.healthy : Palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func presetButton(_ preset: StrategyPreset, _ p: DriverInstanceSnapshot) -> some View {
        let isSelected = store.activePresetGuess == preset
        let resolved = preset.resolve(
            hwMin: p.dpmGfxMinMhz ?? 255,
            hwMax: p.dpmGfxMaxMhz ?? 2900,
            pptDefault: p.ppPptLimitAcW ?? 145,
            pptRange: p.validPptRange,
            useFixed: store.useFixedPresetMode
        )
        return Button {
            store.applyPreset(preset)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: preset.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.presetColor(preset))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Palette.presetColor(preset).opacity(0.14)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(preset.title(lang))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(resolved.summary(lang))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                }
                Spacer(minLength: 4)
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Palette.presetColor(preset))
                }
            }
            .padding(10)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Palette.presetColor(preset).opacity(0.12) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Palette.presetColor(preset).opacity(0.6) : Color.primary.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!p.canControlStrategy || store.isApplyingStrategy)
    }

    private func chartsRow(_ p: DriverInstanceSnapshot, width: CGFloat) -> some View {
        AdaptiveTwoColumn(width: width, breakpoint: 680) {
            DashboardCard(lang.pick("核心頻率與 Soft Max (MHz)", "GFXCLK & Soft Max (MHz)"), symbol: "chart.xyaxis.line") {
                Chart(store.history) { s in
                    AreaMark(
                        x: .value("Time", s.timestamp),
                        y: .value("GFXCLK", s.gfxClkMhz)
                    )
                    .foregroundStyle(Palette.upstreamBadge.opacity(0.18))
                    LineMark(
                        x: .value("Time", s.timestamp),
                        y: .value("GFXCLK", s.gfxClkMhz),
                        series: .value("Series", "GFXCLK")
                    )
                    .foregroundStyle(Palette.upstreamBadge)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    if s.softMaxMhz > 0 {
                        LineMark(
                            x: .value("Time", s.timestamp),
                            y: .value("Soft Max", s.softMaxMhz),
                            series: .value("Series", "Soft Max")
                        )
                        .foregroundStyle(Palette.accent.opacity(0.75))
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                    }
                }
                .chartYScale(domain: 0...max(3000, Double(p.dpmGfxMaxMhz ?? 2900) + 100))
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 5))
                }
                .padding(.trailing, 2)
                .frame(maxWidth: .infinity)
                .frame(height: 150)
            }
        } right: {
            DashboardCard(lang.pick("溫度趨勢 (°C)", "Temperature Trend (°C)"), symbol: "thermometer") {
                Chart(store.history) { s in
                    if s.tempHotspotC > 0 {
                        LineMark(
                            x: .value("Time", s.timestamp),
                            y: .value("Hotspot", s.tempHotspotC),
                            series: .value("Series", "Hotspot")
                        )
                        .foregroundStyle(Palette.accent)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    if s.tempEdgeC > 0 {
                        LineMark(
                            x: .value("Time", s.timestamp),
                            y: .value("Edge", s.tempEdgeC),
                            series: .value("Series", "Edge")
                        )
                        .foregroundStyle(Palette.warning)
                        .lineStyle(StrokeStyle(lineWidth: 1.6))
                    }
                    if s.tempMemC > 0 {
                        LineMark(
                            x: .value("Time", s.timestamp),
                            y: .value("VRAM", s.tempMemC),
                            series: .value("Series", "VRAM")
                        )
                        .foregroundStyle(Palette.memory)
                        .lineStyle(StrokeStyle(lineWidth: 1.4))
                    }
                }
                .chartYScale(domain: 20...115)
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 5))
                }
                .padding(.trailing, 2)
                .frame(maxWidth: .infinity)
                .frame(height: 150)
            }
        }
    }

    private func bottomSummaryRow(_ p: DriverInstanceSnapshot, width: CGFloat) -> some View {
        AdaptiveTwoColumn(width: width, breakpoint: 660) {
            DashboardCard(lang.pick("顯示與框架狀態", "Display & Framebuffer"), symbol: "display") {
                VStack(spacing: 6) {
                    KeyValueRow(key: lang.pick("顯示器", "Monitor"), value: p.display.monitorName)
                    KeyValueRow(key: lang.pick("輸出模式", "Output Mode"), value: String(format: "%d×%d @ %.2f Hz", p.display.width, p.display.height, p.display.refreshHz))
                    KeyValueRow(key: lang.pick("VRR 範圍", "VRR Range"), value: p.display.vrrSupported ? p.display.vrrRange : lang.pick("不支援", "Unsupported"))
                    KeyValueRow(key: lang.pick("VBL 硬體中斷", "HW VBL IRQs"), value: "\(p.display.vblIrqCount)")
                    if let flips = p.display.accelDcnFlips {
                        KeyValueRow(key: lang.pick("DCN 直接翻頁", "DCN Direct Flips"), value: "\(flips)")
                    }
                    if let tx = p.display.upstreamTxCount {
                        KeyValueRow(key: lang.pick("上游 Display TX", "Upstream Display TX"), value: "\(tx) (skip \(p.display.upstreamTxSkipped ?? 0))")
                    }
                }
            }
        } right: {
            DashboardCard(lang.pick("VCN 4.0 與硬體編解碼", "VCN 4.0 & Hardware Codecs"), symbol: "play.rectangle.on.rectangle") {
                VStack(spacing: 6) {
                    KeyValueRow(
                        key: lang.pick("VCN 初始化", "VCN Init"),
                        value: p.vcnInit.present
                            ? (p.vcnInit.ok ? lang.pick("正常 (\(p.vcnInit.ipVersion))", "Ready (\(p.vcnInit.ipVersion))") : lang.pick("異常", "Error"))
                            : lang.pick("未偵測", "Unavailable"),
                        valueColor: p.vcnInit.ok ? Palette.healthy : .secondary
                    )
                    KeyValueRow(key: lang.pick("VCN0 / VCN1 負載", "VCN0 / VCN1 Load"), value: "\(Fmt.int(p.vcn0ActivityPct, suffix: "%")) / \(Fmt.int(p.vcn1ActivityPct, suffix: "%"))")
                    KeyValueRow(key: "VCLK0 / DCLK0", value: "\(Fmt.int(p.vclk0Mhz, suffix: " MHz")) / \(Fmt.int(p.dclk0Mhz, suffix: " MHz"))")
                    KeyValueRow(key: lang.pick("VCN 累積提交", "Total VCN Submits"), value: "\(Fmt.uint64(p.accelVcnSubmits)) (\(String(format: "%.1f", store.vcnSubmitsPerSec))/s)")
                    let hwDecCount = store.codecs.filter(\.hwDecode).count
                    let hwEncCount = store.codecs.filter(\.hwEncode).count
                    KeyValueRow(
                        key: lang.pick("VideoToolbox 支援", "VideoToolbox HW"),
                        value: lang.pick("硬解 \(hwDecCount) · 硬編 \(hwEncCount)", "Dec \(hwDecCount) · Enc \(hwEncCount)")
                    )
                }
            }
        }
    }
}
