import SwiftUI
import Charts

struct VideoView: View {
    @ObservedObject var store: MonitorStore

    private var lang: AppLanguage { store.language }

    var body: some View {
        ResponsiveScrollContainer { width in
            VStack(alignment: .leading, spacing: 14) {
                if let p = store.primary {
                    videoKpis(p, width: width)
                    videoChartsRow(p, width: width)
                    AdaptiveTwoColumn(width: width, breakpoint: 780) {
                        codecMatrixCard(compact: width < 980)
                    } right: {
                        vcnInitCard(p)
                    }
                    activeVideoProcessesCard(width: width)
                    videoEventsCard
                } else {
                    DashboardCard(lang.pick("未偵測到驅動", "No Driver Detected"), symbol: "film") {
                        Text(lang.pick("請先確認 RedNavi 驅動已載入。", "Please verify that the RedNavi driver is loaded."))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func videoKpis(_ p: DriverInstanceSnapshot, width: CGFloat) -> some View {
        LazyVGrid(columns: LayoutMetrics.kpiColumns(for: width, preferred: 3, spacing: 10), spacing: 10) {
            MetricTile(
                title: lang.pick("VCN0 使用率", "VCN0 Utilization"),
                value: p.vcn0ActivityPct.map(String.init) ?? "--",
                unit: "%",
                subtitle: lang.pick("Accel2 統計：\(Fmt.int(p.accelVcnActivityPct, suffix: "%"))", "Accel2 stats: \(Fmt.int(p.accelVcnActivityPct, suffix: "%"))"),
                symbol: "play.circle.fill",
                tint: Palette.video,
                progress: p.vcn0ActivityPct.map { Double($0) / 100.0 }
            )
            MetricTile(
                title: lang.pick("VCN1 使用率", "VCN1 Utilization"),
                value: p.vcn1ActivityPct.map(String.init) ?? "--",
                unit: "%",
                subtitle: lang.pick("RX 7600 單實例通常顯示 0%", "Single-instance RX 7600 usually shows 0%"),
                symbol: "play.square.fill",
                tint: Palette.video.opacity(0.85),
                progress: p.vcn1ActivityPct.map { Double($0) / 100.0 }
            )
            MetricTile(
                title: lang.pick("VCLK0 視頻頻率", "VCLK0 Video Clock"),
                value: p.vclk0Mhz.map(String.init) ?? "--",
                unit: "MHz",
                subtitle: lang.pick("解碼／編碼核心時脈", "Decode / encode engine clock"),
                symbol: "waveform.path",
                tint: Color.cyan
            )
            MetricTile(
                title: lang.pick("DCLK0 顯示解碼頻率", "DCLK0 Display Clock"),
                value: p.dclk0Mhz.map(String.init) ?? "--",
                unit: "MHz",
                subtitle: lang.pick("顯示與解碼輔助時脈", "Display & decode assist clock"),
                symbol: "display.2",
                tint: Color.teal
            )
            MetricTile(
                title: lang.pick("VCN 提交速率", "VCN Submit Rate"),
                value: String(format: "%.1f", store.vcnSubmitsPerSec),
                unit: "sub/s",
                subtitle: lang.pick("累積：\(Fmt.uint64(p.accelVcnSubmits)) 次", "Total: \(Fmt.uint64(p.accelVcnSubmits))"),
                symbol: "arrow.up.arrow.down.circle.fill",
                tint: Palette.memory
            )
            MetricTile(
                title: "Video Contexts",
                value: p.contextVideoCount.map(String.init) ?? "--",
                unit: lang.pick("個", "ctx"),
                subtitle: "Wait: \(Fmt.uint64(p.finishVideoWaitTime)) / Swap: \(Fmt.uint64(p.swapCompleteVideoWaitTime))",
                symbol: "rectangle.stack.badge.play",
                tint: Palette.upstreamBadge
            )
        }
    }

    private func videoChartsRow(_ p: DriverInstanceSnapshot, width: CGFloat) -> some View {
        AdaptiveTwoColumn(width: width, breakpoint: 680) {
            DashboardCard(lang.pick("VCN 負載與提交速率趨勢", "VCN Load & Submit Rate"), symbol: "chart.line.uptrend.xyaxis") {
                Chart(store.history) { s in
                    AreaMark(x: .value("t", s.timestamp), y: .value("VCN %", s.vcnUtilPct))
                        .foregroundStyle(Palette.video.opacity(0.20))
                    LineMark(x: .value("t", s.timestamp), y: .value("VCN %", s.vcnUtilPct), series: .value("s", "VCN %"))
                        .foregroundStyle(Palette.video)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    if s.vcnSubmitsPerSec > 0 {
                        LineMark(x: .value("t", s.timestamp), y: .value("sub/s", min(100, s.vcnSubmitsPerSec)), series: .value("s", "sub/s"))
                            .foregroundStyle(Palette.power)
                            .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [3, 2]))
                    }
                }
                .chartYScale(domain: 0...100)
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: [0, 25, 50, 75, 100])
                }
                .padding(.trailing, 2)
                .frame(maxWidth: .infinity)
                .frame(height: 140)
            }
        } right: {
            DashboardCard(lang.pick("VCLK0 / DCLK0 時脈趨勢 (MHz)", "VCLK0 / DCLK0 Clocks (MHz)"), symbol: "waveform.path.ecg") {
                Chart(store.history) { s in
                    LineMark(x: .value("t", s.timestamp), y: .value("VCLK0", s.vclk0Mhz), series: .value("s", "VCLK0"))
                        .foregroundStyle(Color.cyan)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    LineMark(x: .value("t", s.timestamp), y: .value("DCLK0", s.dclk0Mhz), series: .value("s", "DCLK0"))
                        .foregroundStyle(Color.teal)
                        .lineStyle(StrokeStyle(lineWidth: 1.6))
                }
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 5))
                }
                .padding(.trailing, 2)
                .frame(maxWidth: .infinity)
                .frame(height: 140)
            }
        }
    }

    private func codecMatrixCard(compact: Bool) -> some View {
        DashboardCard(lang.pick("VideoToolbox 硬體解碼／編碼能力", "VideoToolbox HW Decode / Encode"), symbol: "checkmark.seal.fill") {
            VStack(spacing: 0) {
                if compact {
                    HStack(spacing: 8) {
                        Text(lang.pick("編解碼格式", "Codec"))
                            .font(.system(size: 11, weight: .bold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(lang.pick("硬解", "Dec"))
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 58, alignment: .center)
                        Text(lang.pick("硬編", "Enc"))
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 58, alignment: .center)
                    }
                    .padding(.vertical, 5)
                    Divider()
                    ForEach(store.codecs) { c in
                        let note = c.encoderName ?? L10n.codecNote(id: c.id, lang: lang)
                        HStack(alignment: .center, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(c.name)
                                        .font(.system(size: 12, weight: .medium))
                                        .lineLimit(1)
                                    Text(c.fourCC)
                                        .font(.system(size: 9.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                if !note.isEmpty {
                                    Text(note)
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                }
                            }
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)

                            StatusPill(
                                text: c.hwDecode ? lang.pick("支援", "HW") : lang.pick("軟體", "SW"),
                                color: c.hwDecode ? Palette.healthy : .secondary,
                                dot: false
                            )
                            .frame(width: 58)

                            StatusPill(
                                text: c.hwEncode ? lang.pick("支援", "HW") : lang.pick("無", "None"),
                                color: c.hwEncode ? Palette.video : .secondary,
                                dot: false
                            )
                            .frame(width: 58)
                        }
                        .padding(.vertical, 6)
                    }
                } else {
                    HStack(spacing: 8) {
                        Text(lang.pick("編解碼格式", "Codec")).font(.system(size: 11, weight: .bold)).frame(width: 130, alignment: .leading)
                        Text(lang.pick("硬解", "HW Dec")).font(.system(size: 11, weight: .bold)).frame(width: 64, alignment: .center)
                        Text(lang.pick("硬編", "HW Enc")).font(.system(size: 11, weight: .bold)).frame(width: 64, alignment: .center)
                        Text(lang.pick("備註 / 硬體編碼器", "Note / Encoder")).font(.system(size: 11, weight: .bold)).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 5)
                    Divider()
                    ForEach(store.codecs) { c in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(c.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                                Text(c.fourCC).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(.tertiary)
                            }
                            .frame(width: 130, alignment: .leading)

                            StatusPill(
                                text: c.hwDecode ? lang.pick("支援", "HW") : lang.pick("軟體", "SW"),
                                color: c.hwDecode ? Palette.healthy : .secondary,
                                dot: false
                            )
                            .frame(width: 64)

                            StatusPill(
                                text: c.hwEncode ? lang.pick("支援", "HW") : lang.pick("無", "None"),
                                color: c.hwEncode ? Palette.video : .secondary,
                                dot: false
                            )
                            .frame(width: 64)

                            Text(c.encoderName ?? L10n.codecNote(id: c.id, lang: lang))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 6)
                    }
                }
            }
            Divider()
            if store.videoPlugins.isEmpty {
                Text(lang.pick(
                    "系統 /Library/Video/Plug-Ins 尚未安裝外部 RedNavi 解碼外掛（若使用系統 VideoToolbox / FFmpeg VCN 橋接則不需外掛）。",
                    "No external RedNavi decoder plug-in found in /Library/Video/Plug-Ins (not required when using the in-process VideoToolbox / FFmpeg VCN bridge)."
                ))
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(lang.pick("偵測到視頻外掛：", "Detected video plug-ins: ") + store.videoPlugins.joined(separator: ", "))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func vcnInitCard(_ p: DriverInstanceSnapshot) -> some View {
        let v = p.vcnInit
        return DashboardCard(
            lang.pick("VCN 4.0 韌體與引擎健康狀態", "VCN 4.0 Firmware & Health"),
            symbol: "cpu.fill",
            trailing: AnyView(
                StatusPill(
                    text: v.present
                        ? (v.ok ? lang.pick("就緒", "Ready") : lang.pick("異常", "Fault"))
                        : lang.pick("未發布", "N/A"),
                    color: v.present ? (v.ok ? Palette.healthy : Palette.critical) : .secondary
                )
            )
        ) {
            if v.present {
                VStack(spacing: 6) {
                    KeyValueRow(key: lang.pick("IP 版本", "IP Version"), value: v.ipVersion)
                    KeyValueRow(key: lang.pick("韌體版本", "Firmware"), value: v.fwVersionHex)
                    KeyValueRow(key: lang.pick("初始化階段 (step)", "Init Step"), value: "\(v.step)")
                    KeyValueRow(
                        key: lang.pick("PSP 載入 / SRAM", "PSP Load / SRAM"),
                        value: "\(v.pspOk ? "OK" : "FAIL") / \(v.sramOk ? "OK" : "FAIL")",
                        valueColor: (v.pspOk && v.sramOk) ? Palette.healthy : Palette.critical
                    )
                    KeyValueRow(key: "SMU RC", value: "\(v.smuRc)")
                    KeyValueRow(key: lang.pick("PGFSM 電源狀態", "PGFSM Status"), value: v.pgfsmStatusHex)
                    KeyValueRow(key: lang.pick("Power (Before → After)", "Power (Before → After)"), value: "\(v.powerBefore) → \(v.powerAfter)")
                    KeyValueRow(
                        key: lang.pick("Test Fence 驗證", "Test Fence"),
                        value: v.testFenceMatched ? lang.pick("通過", "Pass") : lang.pick("未匹配", "Mismatch"),
                        valueColor: v.testFenceMatched ? Palette.healthy : Palette.warning
                    )
                    KeyValueRow(
                        key: lang.pick("VCPU 重置次數", "VCPU Resets"),
                        value: "\(v.vcpuResets)",
                        valueColor: v.vcpuResets == 0 ? Palette.healthy : Palette.warning
                    )
                }
            } else {
                Text(lang.pick(
                    "目前驅動未發布 `navi33-vcn` 診斷字典（上游 GOP 分支預設不啟用 VCN）。",
                    "The active driver does not publish `navi33-vcn` diagnostics (upstream GOP branch disables VCN by default)."
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Text(lang.pick(
                "說明：目前核心遙測回報整體 VCN0/VCN1 使用率與每進程 VCN 提交數，並未區分單一任務屬於解碼或編碼；下表會同時列出 VTDecoder / VTEncoder 進程以協助判讀。",
                "Note: Kernel telemetry reports combined VCN0/VCN1 utilization and per-process VCN submits without distinguishing decode vs. encode jobs. Active VTDecoder / VTEncoder services are listed below."
            ))
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func activeVideoProcessesCard(width: CGFloat) -> some View {
        DashboardCard(lang.pick("活躍視頻解碼／編碼進程", "Active Video Decode / Encode Processes"), symbol: "person.2.wave.2") {
            if store.videoProcesses.isEmpty {
                Text(lang.pick(
                    "目前未偵測到 VTDecoderXPCService、VTEncoderXPCService 或具有 VCN 提交紀錄的進程。",
                    "No VTDecoderXPCService, VTEncoderXPCService, or processes with VCN submissions detected."
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } else if width >= 760 {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Text("PID").font(.system(size: 11, weight: .bold)).frame(width: 56, alignment: .leading)
                        Text(lang.pick("進程名稱", "Process")).font(.system(size: 11, weight: .bold)).frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                        Text(lang.pick("角色判斷", "Role")).font(.system(size: 11, weight: .bold)).frame(width: 130, alignment: .leading)
                        Text(lang.pick("VCN 提交 (速率)", "VCN (rate)")).font(.system(size: 11, weight: .bold)).frame(width: 110, alignment: .trailing)
                        Text(lang.pick("GFX 提交", "GFX")).font(.system(size: 11, weight: .bold)).frame(width: 74, alignment: .trailing)
                        Text(lang.pick("顯存 VRAM", "VRAM")).font(.system(size: 11, weight: .bold)).frame(width: 78, alignment: .trailing)
                        Text(lang.pick("狀態", "State")).font(.system(size: 11, weight: .bold)).frame(width: 76, alignment: .trailing)
                    }
                    .padding(.vertical, 5)
                    Divider()
                    ForEach(store.videoProcesses) { vp in
                        HStack(spacing: 8) {
                            Text("\(vp.pid)").font(.system(size: 11, design: .monospaced)).frame(width: 56, alignment: .leading)
                            Text(vp.name).font(.system(size: 11.5, weight: .medium)).lineLimit(1).truncationMode(.middle).frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
                            Text(L10n.videoRole(name: vp.name, vcnSubmits: vp.vcnSubmits, lang: lang))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .frame(width: 130, alignment: .leading)
                            Text("\(vp.vcnSubmits) (\(String(format: "%.1f", vp.vcnSubmitsPerSec))/s)")
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                                .frame(width: 110, alignment: .trailing)
                            Text("\(vp.gfxSubmits)").font(.system(size: 11, design: .monospaced)).frame(width: 74, alignment: .trailing)
                            Text(Fmt.bytesMB(vp.vramBytes)).font(.system(size: 11, design: .monospaced)).frame(width: 78, alignment: .trailing)
                            videoProcessStatusPill(vp)
                                .frame(width: 76, alignment: .trailing)
                        }
                        .padding(.vertical, 5.5)
                        .help(vp.path)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(store.videoProcesses) { vp in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 8) {
                                Text(vp.name)
                                    .font(.system(size: 12, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text("PID \(vp.pid)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 4)
                                videoProcessStatusPill(vp)
                            }
                            FlowLayout(spacing: 10, lineSpacing: 3) {
                                Text(L10n.videoRole(name: vp.name, vcnSubmits: vp.vcnSubmits, lang: lang))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                Text("VCN \(vp.vcnSubmits) (\(String(format: "%.1f", vp.vcnSubmitsPerSec))/s)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(vp.vcnSubmits > 0 ? Palette.video : .secondary)
                                Text("GFX \(vp.gfxSubmits)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                Text("VRAM \(Fmt.bytesMB(vp.vramBytes))")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
                        .help(vp.path)
                    }
                }
            }
        }
    }

    private func videoProcessStatusPill(_ vp: VideoProcessEntry) -> some View {
        StatusPill(
            text: vp.isActiveVideo
                ? lang.pick("活躍", "Active")
                : (vp.vcnSubmits > 0 ? lang.pick("待機", "Idle") : lang.pick("未用 VCN", "No VCN")),
            color: vp.isActiveVideo ? Palette.video : (vp.vcnSubmits > 0 ? Palette.warning : .secondary),
            dot: vp.isActiveVideo
        )
    }

    private var videoEventsCard: some View {
        DashboardCard(lang.pick("VCN 活動事件紀錄", "VCN Activity Log"), symbol: "list.bullet.indent") {
            if store.videoEvents.isEmpty {
                Text(lang.pick(
                    "尚無 VCN 活躍／閒置轉換事件（播放硬解視頻或開始硬編錄影時會自動記錄）。",
                    "No VCN active/idle transitions recorded yet (logged automatically during hardware decode/encode)."
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 5) {
                    ForEach(store.videoEvents.prefix(12)) { ev in
                        HStack(alignment: .top, spacing: 8) {
                            Circle()
                                .fill(ev.isActive ? Palette.video : .secondary)
                                .frame(width: 6, height: 6)
                                .padding(.top, 5)
                            Text(Fmt.timeHMS(ev.timestamp))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Text(ev.message.text(in: lang))
                                .font(.system(size: 11.5))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }
}
