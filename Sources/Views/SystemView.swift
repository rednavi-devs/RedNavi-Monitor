import SwiftUI
import Charts

struct SystemView: View {
    @ObservedObject var store: MonitorStore

    private var lang: AppLanguage { store.language }
    private var sys: SystemMetricsSnapshot { store.system }

    var body: some View {
        ResponsiveScrollContainer { width in
            VStack(alignment: .leading, spacing: 14) {
                kpiGrid(width: width)
                AdaptiveTwoColumn(width: width, breakpoint: 720) {
                    cpuCard
                } right: {
                    memoryCard
                }
                diskThroughputCard
                AdaptiveTwoColumn(width: width, breakpoint: 740) {
                    volumesCard
                } right: {
                    drivesCard
                }
            }
        }
    }

    // MARK: - Top KPIs

    private func kpiGrid(width: CGFloat) -> some View {
        let cpu = sys.cpu
        let mem = sys.memory
        let primaryVol = sys.primaryVolume
        let totalDiskIO = sys.totalReadBytesPerSec + sys.totalWriteBytesPerSec
        let ioParts = Fmt.rateParts(totalDiskIO)
        let memUsedGB = Double(mem.usedBytes) / 1_073_741_824.0
        let memTotalGB = Double(mem.totalBytes) / 1_073_741_824.0

        return LazyVGrid(columns: LayoutMetrics.kpiColumns(for: width, preferred: 4, spacing: 10), spacing: 10) {
            MetricTile(
                title: lang.pick("CPU 使用率", "CPU Usage"),
                value: String(format: "%.1f", cpu.totalUsagePct),
                unit: "%",
                subtitle: lang.pick(
                    String(format: "使用者 %.1f%% · 系統 %.1f%%", cpu.userPct, cpu.systemPct),
                    String(format: "User %.1f%% · Sys %.1f%%", cpu.userPct, cpu.systemPct)
                ),
                symbol: "cpu",
                tint: cpuColor(cpu.totalUsagePct),
                progress: cpu.totalUsagePct / 100.0
            )
            MetricTile(
                title: lang.pick("記憶體 RAM", "Memory (RAM)"),
                value: mem.totalBytes > 0 ? String(format: "%.2f", memUsedGB) : "--",
                unit: mem.totalBytes > 0 ? String(format: "/ %.0f GB", memTotalGB) : "GB",
                subtitle: lang.pick(
                    String(format: "已用 %.0f%% · 可用 %@", mem.usagePct, Fmt.bytesAuto(mem.totalBytes > mem.usedBytes ? mem.totalBytes - mem.usedBytes : 0)),
                    String(format: "%.0f%% used · %@ free", mem.usagePct, Fmt.bytesAuto(mem.totalBytes > mem.usedBytes ? mem.totalBytes - mem.usedBytes : 0))
                ),
                symbol: "memorychip",
                tint: memColor(mem.usagePct),
                progress: mem.usagePct / 100.0
            )
            MetricTile(
                title: lang.pick("硬碟即時讀寫", "Disk Throughput"),
                value: ioParts.value,
                unit: ioParts.unit,
                subtitle: "R \(Fmt.rateMBs(sys.totalReadBytesPerSec)) · W \(Fmt.rateMBs(sys.totalWriteBytesPerSec))",
                symbol: "internaldrive.fill",
                tint: Palette.fan,
                progress: nil
            )
            MetricTile(
                title: lang.pick("系統磁碟空間", "Primary Storage"),
                value: primaryVol.map { String(format: "%.0f", $0.usagePct) } ?? "--",
                unit: "%",
                subtitle: primaryVol.map {
                    lang.pick("可用 \(Fmt.bytesAuto($0.availableBytes)) / \(Fmt.bytesAuto($0.totalBytes))",
                              "\(Fmt.bytesAuto($0.availableBytes)) free / \(Fmt.bytesAuto($0.totalBytes))")
                } ?? "--",
                symbol: "externaldrive.fill",
                tint: storageColor(primaryVol?.usagePct ?? 0),
                progress: primaryVol.map { $0.usagePct / 100.0 }
            )
        }
    }

    // MARK: - CPU Card

    private var cpuCard: some View {
        let cpu = sys.cpu
        return DashboardCard(
            lang.pick("CPU 處理器監測", "CPU Monitoring"),
            symbol: "cpu.fill",
            trailing: AnyView(
                StatusPill(
                    text: "\(cpu.physicalCores)C / \(cpu.logicalCores)T · \(cpu.architecture)",
                    color: Palette.upstreamBadge,
                    dot: false
                )
            )
        ) {
            VStack(alignment: .leading, spacing: 10) {
                Text(cpu.brand)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                FlowLayout(spacing: 6, lineSpacing: 5) {
                    StatusPill(text: String(format: lang.pick("使用者 %.1f%%", "User %.1f%%"), cpu.userPct), color: Palette.upstreamBadge, dot: false)
                    StatusPill(text: String(format: lang.pick("系統 %.1f%%", "System %.1f%%"), cpu.systemPct), color: Palette.accent, dot: false)
                    StatusPill(text: String(format: lang.pick("閒置 %.1f%%", "Idle %.1f%%"), cpu.idlePct), color: Palette.healthy, dot: false)
                }

                Chart(store.systemHistory) { s in
                    AreaMark(x: .value("t", s.timestamp), y: .value("Total", s.cpuTotalPct))
                        .foregroundStyle(Palette.upstreamBadge.opacity(0.18))
                    LineMark(x: .value("t", s.timestamp), y: .value("Total", s.cpuTotalPct), series: .value("s", "Total"))
                        .foregroundStyle(Palette.upstreamBadge)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    LineMark(x: .value("t", s.timestamp), y: .value("System", s.cpuSystemPct), series: .value("s", "System"))
                        .foregroundStyle(Palette.accent.opacity(0.85))
                        .lineStyle(StrokeStyle(lineWidth: 1.4))
                }
                .chartYScale(domain: 0...100)
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: [0, 25, 50, 75, 100])
                }
                .padding(.trailing, 2)
                .frame(maxWidth: .infinity)
                .frame(height: 132)

                VStack(spacing: 5) {
                    KeyValueRow(
                        key: lang.pick("負載平均 (1 / 5 / 15m)", "Load Avg (1 / 5 / 15m)"),
                        value: String(format: "%.2f / %.2f / %.2f", cpu.loadAvg1, cpu.loadAvg5, cpu.loadAvg15)
                    )
                    if let maxHz = cpu.maxFreqHz {
                        KeyValueRow(
                            key: lang.pick("基準時脈", "Base Frequency"),
                            value: String(format: "%.2f GHz", Double(maxHz) / 1_000_000_000.0)
                        )
                    }
                    KeyValueRow(
                        key: lang.pick("開機時間", "Uptime"),
                        value: Fmt.uptime(cpu.uptimeSeconds, lang: lang)
                    )
                }

                if !cpu.perCoreUsagePct.isEmpty {
                    Divider()
                    Text(lang.pick("各邏輯核心即時負載", "Per-Thread Load"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 6)], spacing: 6) {
                        ForEach(Array(cpu.perCoreUsagePct.enumerated()), id: \.offset) { idx, pct in
                            VStack(spacing: 3) {
                                GeometryReader { geo in
                                    ZStack(alignment: .bottom) {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(Color.primary.opacity(0.08))
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(cpuColor(pct))
                                            .frame(height: max(2, geo.size.height * (pct / 100.0)))
                                    }
                                }
                                .frame(height: 28)
                                Text("C\(idx)")
                                    .font(.system(size: 8.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .help(String(format: "Core %d: %.1f%%", idx, pct))
                        }
                    }
                }
            }
        }
    }

    // MARK: - RAM Card

    private var memoryCard: some View {
        let mem = sys.memory
        let pressureColor: Color = {
            switch mem.pressure {
            case .normal: return Palette.healthy
            case .warning: return Palette.warning
            case .critical: return Palette.critical
            case .unknown: return .secondary
            }
        }()

        return DashboardCard(
            lang.pick("記憶體 RAM 監測", "Memory (RAM) Monitoring"),
            symbol: "memorychip.fill",
            trailing: AnyView(
                StatusPill(
                    text: lang.pick("壓力：\(mem.pressure.label(lang))", "Pressure: \(mem.pressure.label(lang))"),
                    color: pressureColor
                )
            )
        ) {
            VStack(alignment: .leading, spacing: 10) {
                memoryStackedBar(mem)

                FlowLayout(spacing: 8, lineSpacing: 4) {
                    legendDot(lang.pick("應用", "App"), Palette.upstreamBadge)
                    legendDot(lang.pick("核心連動", "Wired"), Palette.accent)
                    legendDot(lang.pick("壓縮", "Compressed"), Palette.warning)
                    legendDot(lang.pick("快取", "Cached"), Palette.memory)
                    legendDot(lang.pick("空閒", "Free"), Color.secondary.opacity(0.35))
                }

                VStack(spacing: 5) {
                    KeyValueRow(key: lang.pick("已使用記憶體", "Memory Used"), value: "\(Fmt.bytesAuto(mem.usedBytes)) / \(Fmt.bytesAuto(mem.totalBytes))")
                    KeyValueRow(key: lang.pick("應用程式 (App)", "App Memory"), value: Fmt.bytesAuto(mem.appBytes), valueColor: Palette.upstreamBadge)
                    KeyValueRow(key: lang.pick("核心連動 (Wired)", "Wired Memory"), value: Fmt.bytesAuto(mem.wiredBytes), valueColor: Palette.accent)
                    KeyValueRow(key: lang.pick("已壓縮 (Compressed)", "Compressed"), value: Fmt.bytesAuto(mem.compressedBytes), valueColor: Palette.warning)
                    KeyValueRow(key: lang.pick("快取檔案 (Cached)", "Cached Files"), value: Fmt.bytesAuto(mem.cachedBytes), valueColor: Palette.memory)
                    KeyValueRow(key: lang.pick("完全空閒 (Free)", "Free"), value: Fmt.bytesAuto(mem.freeBytes), valueColor: .secondary)
                    Divider()
                    KeyValueRow(
                        key: lang.pick("交換記憶體 (Swap)", "Swap Used"),
                        value: mem.swapTotalBytes > 0
                            ? "\(Fmt.bytesAuto(mem.swapUsedBytes)) / \(Fmt.bytesAuto(mem.swapTotalBytes))"
                            : lang.pick("0 MB (未啟用)", "0 MB (Inactive)")
                    )
                }

                Chart(store.systemHistory) { s in
                    AreaMark(x: .value("t", s.timestamp), y: .value("RAM %", s.memUsedPct))
                        .foregroundStyle(Palette.memory.opacity(0.20))
                    LineMark(x: .value("t", s.timestamp), y: .value("RAM %", s.memUsedPct))
                        .foregroundStyle(Palette.memory)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                .chartYScale(domain: 0...100)
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: [0, 25, 50, 75, 100])
                }
                .padding(.trailing, 2)
                .frame(maxWidth: .infinity)
                .frame(height: 112)
            }
        }
    }

    private func memoryStackedBar(_ mem: MemoryMetrics) -> some View {
        let total = max(1, Double(mem.totalBytes))
        let segments: [(Double, Color)] = [
            (Double(mem.appBytes) / total, Palette.upstreamBadge),
            (Double(mem.wiredBytes) / total, Palette.accent),
            (Double(mem.compressedBytes) / total, Palette.warning),
            (Double(mem.cachedBytes) / total, Palette.memory)
        ]

        return GeometryReader { geo in
            HStack(spacing: 1) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    let w = max(0, geo.size.width * min(1, seg.0))
                    if w > 1 {
                        Rectangle()
                            .fill(seg.1)
                            .frame(width: w)
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .frame(height: 14)
    }

    private func legendDot(_ label: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
        }
    }

    // MARK: - Disk I/O Chart

    private var diskThroughputCard: some View {
        let maxPeak = store.systemHistory.reduce(10.0) { max($0, max($1.diskReadMBs, $1.diskWriteMBs)) }
        let yTop = max(10.0, (maxPeak * 1.15).rounded(.up))

        return DashboardCard(
            lang.pick("硬碟即時讀寫趨勢 (MB/s)", "Disk Read / Write Throughput (MB/s)"),
            symbol: "waveform.path.ecg",
            trailing: AnyView(
                FlowLayout(spacing: 6, lineSpacing: 4) {
                    StatusPill(text: lang.pick("讀取 \(Fmt.rateMBs(sys.totalReadBytesPerSec))", "Read \(Fmt.rateMBs(sys.totalReadBytesPerSec))"), color: Palette.healthy, dot: false)
                    StatusPill(text: lang.pick("寫入 \(Fmt.rateMBs(sys.totalWriteBytesPerSec))", "Write \(Fmt.rateMBs(sys.totalWriteBytesPerSec))"), color: Palette.power, dot: false)
                    StatusPill(text: String(format: "IOPS %.0f / %.0f", sys.totalReadIops, sys.totalWriteIops), color: .secondary, dot: false)
                }
            )
        ) {
            Chart(store.systemHistory) { s in
                AreaMark(x: .value("t", s.timestamp), y: .value("Read", s.diskReadMBs))
                    .foregroundStyle(Palette.healthy.opacity(0.14))
                LineMark(x: .value("t", s.timestamp), y: .value("Read", s.diskReadMBs), series: .value("s", "Read"))
                    .foregroundStyle(Palette.healthy)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                LineMark(x: .value("t", s.timestamp), y: .value("Write", s.diskWriteMBs), series: .value("s", "Write"))
                    .foregroundStyle(Palette.power)
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartYScale(domain: 0...yTop)
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4))
            }
            .padding(.trailing, 2)
            .frame(maxWidth: .infinity)
            .frame(height: 140)
        }
    }

    // MARK: - Volumes & Physical Drives

    private var volumesCard: some View {
        DashboardCard(lang.pick("已掛載磁碟卷宗", "Mounted Volumes"), symbol: "externaldrive.fill") {
            if sys.volumes.isEmpty {
                Text(lang.pick("未偵測到本機磁碟卷宗。", "No local volumes detected."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(sys.volumes) { vol in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: vol.isRemovable ? "externaldrive.badge.plus" : "internaldrive")
                                    .font(.system(size: 12))
                                    .foregroundStyle(storageColor(vol.usagePct))
                                Text(vol.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                StatusPill(
                                    text: vol.isInternal
                                        ? lang.pick("內建", "Internal")
                                        : (vol.isRemovable ? lang.pick("外接", "Removable") : lang.pick("本機", "Local")),
                                    color: vol.isInternal ? Palette.upstreamBadge : Palette.fan,
                                    dot: false
                                )
                                if vol.isReadOnly {
                                    StatusPill(text: lang.pick("唯讀", "RO"), color: .secondary, dot: false)
                                }
                            }
                            ProgressView(value: vol.usagePct / 100.0)
                                .tint(storageColor(vol.usagePct))
                                .controlSize(.small)
                            FlowLayout(spacing: 8, lineSpacing: 2) {
                                Text(lang.pick(
                                    "已用 \(Fmt.bytesAuto(vol.usedBytes)) / \(Fmt.bytesAuto(vol.totalBytes)) (\(String(format: "%.0f%%", vol.usagePct)))",
                                    "\(Fmt.bytesAuto(vol.usedBytes)) / \(Fmt.bytesAuto(vol.totalBytes)) (\(String(format: "%.0f%%", vol.usagePct)))"
                                ))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                Text(lang.pick("可用 \(Fmt.bytesAuto(vol.availableBytes))", "\(Fmt.bytesAuto(vol.availableBytes)) free"))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(storageColor(vol.usagePct))
                            }
                            Text("\(vol.formatName) · \(vol.mountPath)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.03)))
                    }
                }
            }
        }
    }

    private var drivesCard: some View {
        DashboardCard(lang.pick("實體儲存裝置 (IOKit)", "Physical Drives (IOKit)"), symbol: "internaldrive.fill") {
            if sys.drives.isEmpty {
                Text(lang.pick("未偵測到 IOBlockStorageDriver 裝置統計。", "No IOBlockStorageDriver statistics found."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    ForEach(sys.drives) { drive in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(drive.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                StatusPill(text: drive.interconnect, color: Palette.video, dot: false)
                            }
                            FlowLayout(spacing: 8, lineSpacing: 2) {
                                if let sz = drive.sizeBytes {
                                    Text(Fmt.bytesAuto(sz)).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                                }
                                if drive.mediumType != "--" {
                                    Text(drive.mediumType).font(.system(size: 10.5)).foregroundStyle(.secondary)
                                }
                                if drive.location != "--" {
                                    Text(drive.location).font(.system(size: 10.5)).foregroundStyle(.tertiary)
                                }
                                if let bsd = drive.bsdName {
                                    Text(bsd).font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
                                }
                            }
                            Divider()
                            KeyValueRow(
                                key: lang.pick("即時讀 / 寫速率", "Live Read / Write"),
                                value: "\(Fmt.rateMBs(drive.readBytesPerSec)) / \(Fmt.rateMBs(drive.writeBytesPerSec))"
                            )
                            KeyValueRow(
                                key: lang.pick("即時 IOPS (R / W)", "Live IOPS (R / W)"),
                                value: String(format: "%.0f / %.0f", drive.readIops, drive.writeIops)
                            )
                            KeyValueRow(
                                key: lang.pick("累積讀 / 寫總量", "Total Read / Write"),
                                value: "\(Fmt.bytesAuto(drive.totalReadBytes)) / \(Fmt.bytesAuto(drive.totalWriteBytes))"
                            )
                            if drive.readErrors > 0 || drive.writeErrors > 0 {
                                KeyValueRow(
                                    key: lang.pick("I/O 錯誤 (R / W)", "I/O Errors (R / W)"),
                                    value: "\(drive.readErrors) / \(drive.writeErrors)",
                                    valueColor: Palette.critical
                                )
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.03)))
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func cpuColor(_ pct: Double) -> Color {
        if pct >= 85 { return Palette.critical }
        if pct >= 60 { return Palette.warning }
        return Palette.upstreamBadge
    }

    private func memColor(_ pct: Double) -> Color {
        if pct >= 88 { return Palette.critical }
        if pct >= 72 { return Palette.warning }
        return Palette.memory
    }

    private func storageColor(_ pct: Double) -> Color {
        if pct >= 90 { return Palette.critical }
        if pct >= 78 { return Palette.warning }
        return Palette.healthy
    }
}
