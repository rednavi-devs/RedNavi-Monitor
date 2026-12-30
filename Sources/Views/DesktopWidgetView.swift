import SwiftUI
import Charts
import AppKit

struct DesktopWidgetView: View {
    @ObservedObject var store: MonitorStore
    let controller: DesktopWidgetController
    @State private var isHovering = false

    private var lang: AppLanguage { store.language }

    var body: some View {
        let size = store.desktopWidgetSize
        ZStack(alignment: .topTrailing) {
            Group {
                switch size {
                case .compact:
                    compactBody
                case .small:
                    smallBody
                case .medium:
                    mediumBody
                }
            }
            .frame(width: size.dimensions.width, height: size.dimensions.height)
            .background(widgetBackground)
            .clipShape(RoundedRectangle(cornerRadius: size == .compact ? 16 : 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: size == .compact ? 16 : 20, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
            )
            .opacity(store.desktopWidgetOpacity)

            if isHovering {
                hoverOverlay
                    .padding(.top, size == .compact ? 4 : 8)
                    .padding(.trailing, size == .compact ? 6 : 8)
                    .transition(.opacity)
            }
        }
        .onHover { hovering in
            withAnimation(.easeInOut(duration: 0.14)) {
                isHovering = hovering
            }
        }
        .contextMenu {
            widgetContextMenu
        }
    }

    private var widgetBackground: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial)
            LinearGradient(
                colors: [
                    Palette.accent.opacity(0.06),
                    Color.clear,
                    Palette.upstreamBadge.opacity(0.05)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    // MARK: - Compact Strip (400 x 56)

    private var compactBody: some View {
        let p = store.primary
        let cpu = store.system.cpu
        let mem = store.system.memory
        let io = store.system.totalReadBytesPerSec + store.system.totalWriteBytesPerSec
        let ioParts = Fmt.rateParts(io)

        return HStack(spacing: 12) {
            Image(systemName: "cpu.fill")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Palette.accent)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Palette.accent.opacity(0.15)))

            compactStat("GPU", Fmt.int(p?.effectiveUtilPct, suffix: "%"), Palette.utilColor(p?.effectiveUtilPct))
            compactStat(lang.pick("熱點", "TEMP"), Fmt.int(p?.effectiveHotspotC, suffix: "°"), Palette.tempColor(p?.effectiveHotspotC))
            compactStat("CLK", p?.effectiveGfxMhz.map { "\($0)" } ?? "--", Palette.upstreamBadge)
            Divider().frame(height: 24).opacity(0.4)
            compactStat("CPU", String(format: "%.0f%%", cpu.totalUsagePct), cpu.totalUsagePct >= 85 ? Palette.critical : Palette.upstreamBadge)
            compactStat("RAM", String(format: "%.0f%%", mem.usagePct), mem.usagePct >= 88 ? Palette.critical : Palette.memory)
            compactStat("I/O", "\(ioParts.value)\(ioParts.unit == "MB/s" ? "M" : "K")", Palette.fan)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
    }

    private func compactStat(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 8.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
        }
    }

    // MARK: - Small Card (236 x 220)

    private var smallBody: some View {
        let p = store.primary
        let cpu = store.system.cpu
        let mem = store.system.memory
        let io = store.system.totalReadBytesPerSec + store.system.totalWriteBytesPerSec
        let shortModel = shortGpuName(p?.modelName ?? "GPU")

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "cpu.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Palette.accent)
                Text(shortModel)
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(Fmt.int(p?.effectiveHotspotC, suffix: "°C"))
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Palette.tempColor(p?.effectiveHotspotC))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Palette.tempColor(p?.effectiveHotspotC).opacity(0.14)))
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                tileCell(
                    label: "GPU",
                    value: Fmt.int(p?.effectiveUtilPct, suffix: "%"),
                    sub: Fmt.int(p?.effectiveGfxMhz, suffix: " MHz"),
                    color: Palette.utilColor(p?.effectiveUtilPct),
                    progress: p?.effectiveUtilPct.map { Double($0) / 100.0 }
                )
                tileCell(
                    label: lang.pick("功耗", "Power"),
                    value: Fmt.int(p?.effectivePowerW, suffix: "W"),
                    sub: Fmt.int(p?.fanRpm, suffix: " RPM"),
                    color: Palette.power,
                    progress: {
                        guard let w = p?.effectivePowerW, let lim = p?.ppPptLimitAcW, lim > 0 else { return nil }
                        return Double(w) / Double(lim)
                    }()
                )
                tileCell(
                    label: "CPU",
                    value: String(format: "%.0f%%", cpu.totalUsagePct),
                    sub: String(format: "Load %.1f", cpu.loadAvg1),
                    color: cpu.totalUsagePct >= 85 ? Palette.critical : Palette.upstreamBadge,
                    progress: cpu.totalUsagePct / 100.0
                )
                tileCell(
                    label: "RAM",
                    value: String(format: "%.0f%%", mem.usagePct),
                    sub: Fmt.bytesAuto(mem.usedBytes),
                    color: mem.usagePct >= 88 ? Palette.critical : Palette.memory,
                    progress: mem.usagePct / 100.0
                )
            }

            Spacer(minLength: 0)

            HStack(spacing: 8) {
                HStack(spacing: 3) {
                    Image(systemName: "internaldrive")
                        .font(.system(size: 9))
                    Text(Fmt.rateMBs(io))
                        .font(.system(size: 9.5, design: .monospaced))
                }
                .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                HStack(spacing: 3) {
                    Image(systemName: "film")
                        .font(.system(size: 9))
                    Text("VCN \(Fmt.int(p?.effectiveVcnPct, suffix: "%"))")
                        .font(.system(size: 9.5, design: .monospaced))
                }
                .foregroundStyle(.secondary)
            }
        }
        .padding(13)
    }

    // MARK: - Medium Card (432 x 214)

    private var mediumBody: some View {
        let p = store.primary
        let cpu = store.system.cpu
        let mem = store.system.memory
        let vol = store.system.primaryVolume
        let vramRatio: Double = {
            guard let u = p?.vramUsedBytes, let t = p?.vramTotalBytes, t > 0 else { return 0 }
            return min(1, Double(u) / Double(t))
        }()

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "cpu.fill")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Palette.accent)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Palette.accent.opacity(0.14)))
                Text(p?.modelName ?? "RedNavi Monitor")
                    .font(.system(size: 13, weight: .bold))
                    .lineLimit(1)
                if let p {
                    StatusPill(
                        text: "\(p.kind.shortName(lang)) · \(p.uapiLabel)",
                        color: p.kind == .privateP4 ? Palette.privateBadge : Palette.upstreamBadge,
                        dot: false
                    )
                }
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    Text(Fmt.int(p?.effectiveHotspotC, suffix: "°C"))
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Palette.tempColor(p?.effectiveHotspotC))
                    Text(Fmt.int(p?.effectivePowerW, suffix: "W"))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(Palette.power)
                }
            }

            HStack(alignment: .top, spacing: 12) {
                // Left: GPU
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("GPU")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(Fmt.int(p?.effectiveUtilPct, suffix: "%"))
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(Palette.utilColor(p?.effectiveUtilPct))
                        Text(Fmt.int(p?.effectiveGfxMhz, suffix: " MHz"))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    sparkline(
                        values: store.history.suffix(48).map(\.gpuUtilPct),
                        color: Palette.accent,
                        maxY: 100
                    )
                    .frame(height: 50)

                    miniBarRow(
                        label: "VRAM",
                        value: p?.vramUsedBytes.map { String(format: "%.1fG", Double($0) / 1_073_741_824.0) } ?? "--",
                        progress: vramRatio,
                        color: Palette.memory
                    )
                    HStack(spacing: 8) {
                        Text("Fan \(Fmt.int(p?.fanRpm, suffix: " RPM"))")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("VCN \(Fmt.int(p?.effectiveVcnPct, suffix: "%"))")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(Palette.video)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))

                // Right: CPU / RAM / Disk
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("CPU")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(String(format: "%.1f%%", cpu.totalUsagePct))
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(cpu.totalUsagePct >= 85 ? Palette.critical : Palette.upstreamBadge)
                        Text(String(format: "L %.1f", cpu.loadAvg1))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    sparkline(
                        values: store.systemHistory.suffix(48).map(\.cpuTotalPct),
                        color: Palette.upstreamBadge,
                        maxY: 100
                    )
                    .frame(height: 50)

                    miniBarRow(
                        label: "RAM",
                        value: "\(String(format: "%.0f%%", mem.usagePct)) · \(Fmt.bytesAuto(mem.usedBytes))",
                        progress: mem.usagePct / 100.0,
                        color: mem.usagePct >= 88 ? Palette.critical : Palette.memory
                    )
                    HStack(spacing: 8) {
                        Text("R \(Fmt.rateMBs(store.system.totalReadBytesPerSec)) · W \(Fmt.rateMBs(store.system.totalWriteBytesPerSec))")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 2)
                        if let vol {
                            Text(String(format: "SSD %.0f%%", vol.usagePct))
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(Palette.healthy)
                        }
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.045)))
            }
        }
        .padding(14)
    }

    // MARK: - Subviews & Controls

    private func widgetBar(progress: Double, color: Color) -> some View {
        let clamped = max(0, min(1, progress))
        return GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule()
                    .fill(color)
                    .frame(width: clamped > 0 ? max(3, geo.size.width * clamped) : 0)
            }
        }
        .frame(height: 4.5)
    }

    private func tileCell(label: String, value: String, sub: String, color: Color, progress: Double?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let progress {
                widgetBar(progress: progress, color: color)
            }
            Text(sub)
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.045)))
    }

    private func miniBarRow(label: String, value: String, progress: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(value)
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            widgetBar(progress: progress, color: color)
        }
    }

    private func sparkline(values: [Double], color: Color, maxY: Double) -> some View {
        Chart(Array(values.enumerated()), id: \.offset) { idx, val in
            AreaMark(x: .value("i", idx), y: .value("v", val))
                .foregroundStyle(color.opacity(0.20))
            LineMark(x: .value("i", idx), y: .value("v", val))
                .foregroundStyle(color)
                .lineStyle(StrokeStyle(lineWidth: 1.6))
        }
        .chartYScale(domain: 0...maxY)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
    }

    private var hoverOverlay: some View {
        HStack(spacing: 4) {
            hoverButton(systemName: "arrow.up.left.and.arrow.down.right", help: lang.pick("切換尺寸", "Switch size")) {
                controller.cycleSize()
            }
            hoverButton(
                systemName: store.desktopWidgetPlacement == .floating ? "pin.fill" : "pin",
                help: store.desktopWidgetPlacement == .floating
                    ? lang.pick("目前置頂，點擊改為貼在桌面層", "Pinned on top; click for desktop layer")
                    : lang.pick("目前貼在桌面層，點擊改為置頂", "On desktop layer; click to pin on top")
            ) {
                controller.togglePlacement()
            }
            hoverButton(systemName: "macwindow", help: lang.pick("打開主視窗", "Open main window")) {
                controller.openMainWindow()
            }
            hoverButton(systemName: "xmark", help: lang.pick("隱藏小工具", "Hide widget")) {
                controller.hide()
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .background(Capsule().fill(.regularMaterial))
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.7))
    }

    private func hoverButton(systemName: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.85))
                .frame(width: 18, height: 18)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }

    @ViewBuilder
    private var widgetContextMenu: some View {
        Section(lang.pick("小工具尺寸", "Widget Size")) {
            ForEach(DesktopWidgetSize.allCases) { sz in
                Button {
                    store.desktopWidgetSize = sz
                } label: {
                    if store.desktopWidgetSize == sz {
                        Label(sz.label(lang), systemImage: "checkmark")
                    } else {
                        Text(sz.label(lang))
                    }
                }
            }
        }

        Section(lang.pick("顯示層級", "Window Layer")) {
            ForEach(DesktopWidgetPlacement.allCases) { place in
                Button {
                    store.desktopWidgetPlacement = place
                } label: {
                    if store.desktopWidgetPlacement == place {
                        Label(place.label(lang), systemImage: "checkmark")
                    } else {
                        Text(place.label(lang))
                    }
                }
            }
        }

        Section(lang.pick("透明度", "Opacity")) {
            ForEach([1.0, 0.92, 0.80, 0.65], id: \.self) { level in
                Button {
                    store.desktopWidgetOpacity = level
                } label: {
                    let text = "\(Int((level * 100).rounded()))%"
                    if abs(store.desktopWidgetOpacity - level) < 0.03 {
                        Label(text, systemImage: "checkmark")
                    } else {
                        Text(text)
                    }
                }
            }
        }

        Divider()

        Button {
            store.desktopWidgetLocked.toggle()
        } label: {
            Label(
                store.desktopWidgetLocked
                    ? lang.pick("解鎖位置", "Unlock Position")
                    : lang.pick("鎖定位置", "Lock Position"),
                systemImage: store.desktopWidgetLocked ? "lock.open" : "lock"
            )
        }

        Button {
            controller.openMainWindow()
        } label: {
            Label(lang.pick("打開主視窗", "Open Main Window"), systemImage: "macwindow")
        }

        Button {
            controller.hide()
        } label: {
            Label(lang.pick("隱藏小工具", "Hide Widget"), systemImage: "eye.slash")
        }
    }

    private func shortGpuName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "AMD Radeon ", with: "")
    }
}

extension Notification.Name {
    static let rednaviOpenMainWindow = Notification.Name("org.rednavi.Monitor.openMainWindow")
}
