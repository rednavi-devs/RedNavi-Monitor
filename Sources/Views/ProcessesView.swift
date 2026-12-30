import SwiftUI

struct ProcessesView: View {
    @ObservedObject var store: MonitorStore
    @State private var searchText: String = ""
    @State private var sortBy: SortKey = .gpuTime

    private var lang: AppLanguage { store.language }

    enum SortKey: String, CaseIterable, Identifiable {
        case gpuTime
        case deltaPct
        case vram
        case vcn

        var id: String { rawValue }

        func label(_ lang: AppLanguage) -> String {
            switch self {
            case .gpuTime: return lang.pick("GPU 時間", "GPU Time")
            case .deltaPct: return lang.pick("即時 GPU%", "Live GPU%")
            case .vram: return "VRAM"
            case .vcn: return lang.pick("VCN 提交", "VCN Submits")
            }
        }
    }

    private var filtered: [ProcessUsageEntry] {
        let base = searchText.isEmpty
            ? store.processes
            : store.processes.filter { $0.name.localizedCaseInsensitiveContains(searchText) || "\($0.pid)".contains(searchText) }
        return base.sorted { a, b in
            switch sortBy {
            case .gpuTime: return a.gpuTimeMs > b.gpuTimeMs
            case .deltaPct: return a.gpuDeltaPct > b.gpuDeltaPct
            case .vram: return a.vramBytes > b.vramBytes
            case .vcn: return a.vcnSubmits > b.vcnSubmits
            }
        }
    }

    var body: some View {
        ResponsiveScrollContainer { width in
            VStack(alignment: .leading, spacing: 14) {
                DashboardCard(
                    lang.pick("GPU / VCN 進程使用狀況 (\(filtered.count))", "GPU / VCN Process Usage (\(filtered.count))"),
                    symbol: "list.bullet.rectangle.portrait",
                    trailing: AnyView(
                        HStack(spacing: 8) {
                            TextField(lang.pick("搜尋 PID 或名稱", "Filter PID or name"), text: $searchText)
                                .textFieldStyle(.roundedBorder)
                                .frame(minWidth: 120, idealWidth: 165, maxWidth: 200)
                            Picker(lang.pick("排序", "Sort"), selection: $sortBy) {
                                ForEach(SortKey.allCases) { k in
                                    Text(k.label(lang)).tag(k)
                                }
                            }
                            .pickerStyle(.menu)
                            .labelsHidden()
                            .frame(width: 118)
                        }
                    )
                ) {
                    if filtered.isEmpty {
                        Text(lang.pick(
                            "未偵測到 RedNaviUsageSubmitter 進程統計（私有驅動提供每 PID 細項；上游驅動僅顯示總體使用率）。",
                            "No RedNaviUsageSubmitter process stats found (private driver exposes per-PID breakdown; upstream reports aggregate load only)."
                        ))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    } else if width >= 760 {
                        wideTable
                    } else {
                        compactList
                    }
                }
            }
        }
    }

    private var wideTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text("PID").font(.system(size: 11, weight: .bold)).frame(width: 54, alignment: .leading)
                Text(lang.pick("進程", "Process")).font(.system(size: 11, weight: .bold)).frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                Text(lang.pick("即時 GPU%", "Live GPU%")).font(.system(size: 11, weight: .bold)).frame(width: 76, alignment: .trailing)
                Text(lang.pick("累積 GPU 時間", "Total GPU")).font(.system(size: 11, weight: .bold)).frame(width: 96, alignment: .trailing)
                Text("VRAM").font(.system(size: 11, weight: .bold)).frame(width: 78, alignment: .trailing)
                Text("GFX").font(.system(size: 11, weight: .bold)).frame(width: 72, alignment: .trailing)
                Text("VCN").font(.system(size: 11, weight: .bold)).frame(width: 66, alignment: .trailing)
                Text("SDMA").font(.system(size: 11, weight: .bold)).frame(width: 62, alignment: .trailing)
            }
            .padding(.vertical, 6)
            Divider()
            ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, proc in
                HStack(spacing: 8) {
                    Text("\(proc.pid)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 54, alignment: .leading)
                    Text(proc.name)
                        .font(.system(size: 11.5, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                    Text(String(format: "%.1f%%", proc.gpuDeltaPct))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(procColor(proc.gpuDeltaPct))
                        .frame(width: 76, alignment: .trailing)
                    Text(String(format: "%.1f ms", proc.gpuTimeMs))
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 96, alignment: .trailing)
                    Text(Fmt.bytesMB(proc.vramBytes))
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 78, alignment: .trailing)
                    Text("\(proc.gfxSubmits)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 72, alignment: .trailing)
                    Text("\(proc.vcnSubmits)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(proc.vcnSubmits > 0 ? Palette.video : .secondary)
                        .frame(width: 66, alignment: .trailing)
                    Text("\(proc.sdmaSubmits)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(width: 62, alignment: .trailing)
                }
                .padding(.vertical, 5.5)
                .background(idx.isMultiple(of: 2) ? Color.primary.opacity(0.025) : Color.clear)
            }
        }
    }

    private var compactList: some View {
        VStack(spacing: 8) {
            ForEach(filtered) { proc in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text(proc.name)
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("PID \(proc.pid)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        StatusPill(
                            text: String(format: "%.1f%%", proc.gpuDeltaPct),
                            color: procColor(proc.gpuDeltaPct),
                            dot: false
                        )
                    }
                    FlowLayout(spacing: 10, lineSpacing: 3) {
                        Text(String(format: "GPU %.1f ms", proc.gpuTimeMs))
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text("VRAM \(Fmt.bytesMB(proc.vramBytes))")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text("GFX \(proc.gfxSubmits)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Text("VCN \(proc.vcnSubmits)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(proc.vcnSubmits > 0 ? Palette.video : .secondary)
                        Text("SDMA \(proc.sdmaSubmits)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
            }
        }
    }

    private func procColor(_ pct: Double) -> Color {
        if pct > 15 { return Palette.accent }
        if pct > 1 { return Palette.upstreamBadge }
        return .secondary
    }
}
