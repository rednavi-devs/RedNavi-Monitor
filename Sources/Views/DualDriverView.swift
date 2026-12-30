import SwiftUI

struct DualDriverView: View {
    @ObservedObject var store: MonitorStore

    private var lang: AppLanguage { store.language }

    var body: some View {
        ResponsiveScrollContainer { width in
            VStack(alignment: .leading, spacing: 14) {
                AdaptiveTwoColumn(width: width, breakpoint: 740) {
                    upstreamCard
                } right: {
                    privateCard
                }
                if store.instances.count > 1 {
                    multiGpuBanner
                }
                comparisonMatrix(width: width)
                loadedKextsCard(width: width)
                if store.repos.contains(where: { $0.exists }) {
                    repoBaselinesCard(width: width)
                }
            }
        }
    }

    private var multiGpuBanner: some View {
        DashboardCard(lang.pick("偵測到多個 RedNavi 實例", "Multiple RedNavi Instances Detected"), symbol: "rectangle.stack.fill") {
            FlowLayout(spacing: 8, lineSpacing: 6) {
                ForEach(Array(store.instances.enumerated()), id: \.element.id) { idx, inst in
                    Button {
                        store.primaryIndex = idx
                    } label: {
                        StatusPill(
                            text: "\(inst.kind.shortName(lang)) · \(inst.bundleID) (#\(inst.entryID))",
                            color: store.primaryIndex == idx ? Palette.accent : .secondary
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var upstreamCard: some View {
        let up = store.upstreamDriver
        let kext = store.kexts.first { $0.bundleID == "org.rednavi.RedNavi" }
        return DashboardCard(
            lang.pick("上游驅動 (org.rednavi.RedNavi)", "Upstream (org.rednavi.RedNavi)"),
            symbol: "arrow.triangle.branch",
            trailing: AnyView(
                StatusPill(
                    text: up != nil ? lang.pick("運行中", "Active") : lang.pick("未載入（基準對照）", "Standby (Baseline)"),
                    color: up != nil ? Palette.healthy : .secondary
                )
            )
        ) {
            if let up {
                VStack(spacing: 6) {
                    KeyValueRow(key: lang.pick("匹配分類", "Match Category"), value: up.matchCategory)
                    KeyValueRow(key: lang.pick("UAPI / 來源", "UAPI / Source"), value: "\(up.uapiLabel) · \(up.telemetrySource.label(lang))")
                    KeyValueRow(key: lang.pick("SMU / IF 版本", "SMU / IF Version"), value: "\(up.smuVersionHex) / \(up.driverIfVersionHex)")
                    KeyValueRow(
                        key: "smu-power-status",
                        value: up.upstreamStatus ?? "--",
                        valueColor: up.upstreamStatus == "active" ? Palette.healthy : Palette.warning
                    )
                    if let diag = up.upstreamDiagnostic {
                        KeyValueRow(key: lang.pick("診斷訊息", "Diagnostic"), value: diag, valueColor: Palette.warning)
                    }
                    KeyValueRow(key: "smu-policy-status", value: up.upstreamPolicyStatus ?? "--")
                    KeyValueRow(key: "smu-fan-status", value: up.upstreamFanStatus ?? "--")
                    KeyValueRow(key: "ladder33", value: up.upstreamLadder ?? "--")
                    KeyValueRow(key: "Display TX / Skipped", value: "\(Fmt.uint64(up.display.upstreamTxCount)) / \(Fmt.uint64(up.display.upstreamTxSkipped))")
                    KeyValueRow(key: "IOSurface Cache (ok/0/err)", value: "\(Fmt.uint64(up.display.upstreamCacheOk)) / \(Fmt.uint64(up.display.upstreamCacheZero)) / \(Fmt.uint64(up.display.upstreamCacheError))")
                    KeyValueRow(key: lang.pick("溫度 (Edge/Hotspot)", "Temp (Edge/Hotspot)"), value: "\(Fmt.int(up.tempEdgeC, suffix: "°C")) / \(Fmt.int(up.tempHotspotC, suffix: "°C"))")
                    KeyValueRow(key: "GFXCLK / Fan", value: "\(Fmt.int(up.effectiveGfxMhz, suffix: " MHz")) / \(Fmt.int(up.fanRpm, suffix: " RPM"))")
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text(lang.pick(
                        "目前開機載入的是私有驅動，上游 `org.rednavi.RedNavi` 處於待機未載入狀態。",
                        "This boot runs the private driver; upstream `org.rednavi.RedNavi` is not loaded."
                    ))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    if let repo = store.repos.first(where: { $0.path.contains("arch-generic") && $0.exists }) {
                        KeyValueRow(key: lang.pick("本機基準分支", "Local Branch"), value: repo.branch)
                        KeyValueRow(key: lang.pick("最新 Commit", "Latest Commit"), value: String(repo.commit.prefix(38)))
                        KeyValueRow(key: lang.pick("ABI 版本", "ABI Version"), value: repo.uapiVersion)
                    }
                    KeyValueRow(
                        key: lang.pick("Kext 版本 / UUID", "Kext Ver / UUID"),
                        value: kext.map { "\($0.version) (\($0.uuid.prefix(8))…)" } ?? lang.pick("未載入", "Not loaded")
                    )
                    Text(lang.pick(
                        "當你切換回上游驅動開機（或同時掛載另一張 GPU）時，此卡片會自動即時讀取 `smu-power`、`smu-policy-status`、`smu-fan-status`、`display-tx-*` 與 `ladder33`。",
                        "When booting the upstream driver (or attaching another GPU), this card reads `smu-power`, `smu-policy-status`, `smu-fan-status`, `display-tx-*`, and `ladder33` live."
                    ))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var privateCard: some View {
        let priv = store.privateDriver
        let kext = store.kexts.first { $0.bundleID == "org.rednavi.Navi33P4" }
        return DashboardCard(
            lang.pick("私有驅動 (org.rednavi.Navi33P4)", "Private (org.rednavi.Navi33P4)"),
            symbol: "lock.shield.fill",
            trailing: AnyView(
                StatusPill(
                    text: priv != nil ? lang.pick("運行中", "Active") : lang.pick("未載入", "Not Loaded"),
                    color: priv != nil ? Palette.privateBadge : .secondary
                )
            )
        ) {
            if let priv {
                VStack(alignment: .leading, spacing: 8) {
                    VStack(spacing: 6) {
                        KeyValueRow(key: lang.pick("Kext 版本 / UUID", "Kext Ver / UUID"), value: kext.map { "\($0.version) (\($0.uuid.prefix(8))…)" } ?? "--")
                        KeyValueRow(key: lang.pick("匹配分類", "Match Category"), value: priv.matchCategory)
                        KeyValueRow(
                            key: lang.pick("UAPI / 來源", "UAPI / Source"),
                            value: "\(priv.uapiLabel) · " + (priv.smuDirectAvailable ? lang.pick("控制通道已連", "Direct Control") : lang.pick("唯讀 fallback", "Read-only Fallback")),
                            valueColor: priv.smuDirectAvailable ? Palette.healthy : Palette.warning
                        )
                        KeyValueRow(
                            key: lang.pick("SMU / IF 版本", "SMU / IF Version"),
                            value: "\(priv.smuVersionHex) / \(priv.driverIfVersionHex) " + (priv.ifVersionOk ? "(OK)" : lang.pick("(需確認)", "(Check)")),
                            valueColor: priv.ifVersionOk ? Palette.healthy : Palette.warning
                        )
                        KeyValueRow(
                            key: "Metrics Counter",
                            value: "\(priv.metricsCounter) · " + lang.pick("隔離 \(priv.quarantined ? "是" : "否")", "Quarantined: \(priv.quarantined ? "Yes" : "No")")
                        )
                        KeyValueRow(
                            key: lang.pick("動態調頻器 Governor", "Governor"),
                            value: priv.govEnabled
                                ? lang.pick("ON · Tier \(priv.govTier ?? 0) · 目標 \(Fmt.int(priv.govTargetMhz, suffix: " MHz"))", "ON · Tier \(priv.govTier ?? 0) · Target \(Fmt.int(priv.govTargetMhz, suffix: " MHz"))")
                                : "OFF"
                        )
                        KeyValueRow(key: "Accel2 Frames / Flips", value: "\(Fmt.uint64(priv.display.accelFrames)) / \(Fmt.uint64(priv.display.accelDcnFlips))")
                        KeyValueRow(key: "VRAM BO / VM Clients", value: "\(Fmt.int(priv.boCount)) BO · \(Fmt.int(priv.vmClientsActive)) Clients")
                        KeyValueRow(key: lang.pick("溫度 (Edge/Hotspot)", "Temp (Edge/Hotspot)"), value: "\(Fmt.int(priv.tempEdgeC, suffix: "°C")) / \(Fmt.int(priv.tempHotspotC, suffix: "°C"))")
                        KeyValueRow(key: "GFXCLK / Fan", value: "\(Fmt.int(priv.effectiveGfxMhz, suffix: " MHz")) / \(Fmt.int(priv.fanRpm, suffix: " RPM"))")
                    }

                    if priv.capsQueried {
                        Divider()
                        Text(lang.pick("RN_UC_CAPS 能力位", "RN_UC_CAPS Bits") + " (0x\(String(priv.capsMask, radix: 16)))")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 6)], spacing: 6) {
                            ForEach(priv.capabilityList) { cap in
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(cap.enabled ? Palette.healthy : Color.secondary.opacity(0.35))
                                        .frame(width: 6, height: 6)
                                    Text(cap.name)
                                        .font(.system(size: 10, weight: cap.enabled ? .semibold : .regular))
                                        .foregroundStyle(cap.enabled ? .primary : .tertiary)
                                        .lineLimit(1)
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(cap.enabled ? Palette.healthy.opacity(0.10) : Color.primary.opacity(0.03))
                                )
                                .help(L10n.capabilityNote(id: cap.id, lang: lang))
                            }
                        }
                    }
                }
            } else {
                Text(lang.pick(
                    "目前未載入 `org.rednavi.Navi33P4`。請確認使用包含私有 P4 kext 的 EFI 開機。",
                    "`org.rednavi.Navi33P4` is not loaded. Boot with an EFI that injects the private P4 kext."
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func comparisonMatrix(width: CGFloat) -> some View {
        let rows: [(String, String, String)] = [
            (
                lang.pick("核心驅動 ID", "Kernel Bundle ID"),
                "org.rednavi.RedNavi",
                "org.rednavi.Navi33P4"
            ),
            (
                lang.pick("UAPI 版本", "UAPI Version"),
                lang.pick("UAPI 11（含可選 selector 22/23/30）", "UAPI 11 (optional selectors 22/23/30)"),
                lang.pick("UAPI 15（擴充 Telemetry/DPM/Share）", "UAPI 15 (Telemetry/DPM/Share)")
            ),
            (
                lang.pick("即時遙測通道", "Live Telemetry"),
                lang.pick("IORegistry smu-power (1s 週期)", "IORegistry smu-power (1s period)"),
                "RN_UC_SMU_TELEMETRY + IORegistry"
            ),
            (
                lang.pick("策略切換控制", "Strategy Control"),
                lang.pick("Boot-arg / 內部 ThermalGovernor", "Boot-arg / internal ThermalGovernor"),
                lang.pick("RN_UC_SMU_DPM_SET（免重開機即時切換）", "RN_UC_SMU_DPM_SET (live switching)")
            ),
            (
                lang.pick("風扇控制介面", "Fan Interface"),
                lang.pick("PMFW Auto（arch-generic 含 THM 實驗）", "PMFW Auto (THM experiment in arch-generic)"),
                lang.pick("PMFW Auto + OverDrive 曲線唯讀", "PMFW Auto + read-only OverDrive curve")
            ),
            (
                lang.pick("顯示路徑", "Display Path"),
                lang.pick("GOP 繼承 / RX 7800 XT 原生", "GOP inherit / RX 7800 XT native"),
                "Navi 33 DCN 3.2.1 Modeset + VRR"
            ),
            (
                lang.pick("視頻引擎監測", "Video Monitoring"),
                lang.pick("VCN 欄位（視版本與 accel stats）", "VCN fields (version / accel stats)"),
                "VCN 4.0 Init + VCN0/1% + VCN Submits/PID"
            ),
            (
                lang.pick("每進程 GPU 統計", "Per-Process Stats"),
                lang.pick("標準 IOAccel（視編譯版本）", "Standard IOAccel (build-dependent)"),
                "RedNaviUsageSubmitter (GFX/VCN/SDMA/VRAM)"
            )
        ]

        return DashboardCard(lang.pick("上游 vs 私有架構能力對照", "Upstream vs. Private Architecture Matrix"), symbol: "tablecells") {
            if width >= 660 {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Text(lang.pick("項目", "Feature")).font(.system(size: 11, weight: .bold)).frame(width: 132, alignment: .leading)
                        Text(lang.pick("上游驅動 (Upstream)", "Upstream")).font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.upstreamBadge).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        Text(lang.pick("私有驅動 (Private P4)", "Private P4")).font(.system(size: 11, weight: .bold)).foregroundStyle(Palette.privateBadge).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 6)
                    Divider()
                    ForEach(Array(rows.enumerated()), id: \.offset) { idx, row in
                        HStack(alignment: .top, spacing: 10) {
                            Text(row.0).font(.system(size: 11.5, weight: .medium)).frame(width: 132, alignment: .leading)
                            Text(row.1).font(.system(size: 11)).foregroundStyle(.secondary).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            Text(row.2).font(.system(size: 11)).foregroundStyle(.primary).frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 6.5)
                        .background(idx.isMultiple(of: 2) ? Color.primary.opacity(0.025) : Color.clear)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(row.0).font(.system(size: 11.5, weight: .semibold))
                            HStack(alignment: .top, spacing: 6) {
                                Text(lang.pick("上游", "Up")).font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.upstreamBadge).frame(width: 34, alignment: .leading)
                                Text(row.1).font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                            HStack(alignment: .top, spacing: 6) {
                                Text("P4").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.privateBadge).frame(width: 34, alignment: .leading)
                                Text(row.2).font(.system(size: 11)).foregroundStyle(.primary)
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.028)))
                    }
                }
            }
        }
    }

    private func loadedKextsCard(width: CGFloat) -> some View {
        DashboardCard(
            lang.pick("已載入核心擴展 (Kext UUIDs)", "Loaded Kernel Extensions (UUIDs)"),
            symbol: "shippingbox.fill",
            trailing: AnyView(
                Text("GPUBundles: \(store.gpuBundles.joined(separator: ", "))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            )
        ) {
            if store.kexts.isEmpty {
                Text(lang.pick("尚未讀取到 RedNavi 相關 kext", "No RedNavi kernel extensions found."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            } else if width >= 780 {
                VStack(spacing: 0) {
                    ForEach(store.kexts) { k in
                        HStack(spacing: 10) {
                            StatusPill(
                                text: L10n.kextRole(bundleID: k.bundleID, lang: lang),
                                color: k.bundleID.contains("P4") ? Palette.privateBadge : Palette.upstreamBadge,
                                dot: false
                            )
                            .frame(width: 115, alignment: .leading)
                            Text(k.bundleID)
                                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                .lineLimit(1)
                                .frame(minWidth: 160, maxWidth: 230, alignment: .leading)
                            Text("v\(k.version)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 66, alignment: .leading)
                            Text(k.uuid)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)
                                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            Text(k.sizeHex)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .frame(width: 72, alignment: .trailing)
                        }
                        .padding(.vertical, 5.5)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(store.kexts) { k in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(k.bundleID)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 4)
                                StatusPill(
                                    text: L10n.kextRole(bundleID: k.bundleID, lang: lang),
                                    color: k.bundleID.contains("P4") ? Palette.privateBadge : Palette.upstreamBadge,
                                    dot: false
                                )
                            }
                            FlowLayout(spacing: 8, lineSpacing: 2) {
                                Text("v\(k.version)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                                Text(k.sizeHex).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.tertiary)
                                Text(k.uuid).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.028)))
                    }
                }
            }
        }
    }

    private func repoBaselinesCard(width: CGFloat) -> some View {
        DashboardCard(lang.pick("本機驅動原始碼基準", "Local Driver Source Baselines"), symbol: "folder.fill") {
            VStack(spacing: 8) {
                ForEach(store.repos, id: \.path) { r in
                    let label = L10n.repoLabel(path: r.path, fallback: r.label, lang: lang)
                    let summary = L10n.repoSummary(path: r.path, fallback: r.summary, lang: lang)
                    if width >= 680 {
                        HStack(spacing: 10) {
                            StatusPill(
                                text: r.exists ? r.uapiVersion : lang.pick("未找到", "Missing"),
                                color: r.exists ? Palette.healthy : .secondary,
                                dot: r.exists
                            )
                            .frame(width: 82, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(label).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Text(r.exists ? "\(r.branch) · \(r.commit)" : r.path)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                            Text(summary)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                        .padding(.vertical, 3)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(label).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                                Spacer(minLength: 4)
                                StatusPill(
                                    text: r.exists ? r.uapiVersion : lang.pick("未找到", "Missing"),
                                    color: r.exists ? Palette.healthy : .secondary,
                                    dot: r.exists
                                )
                            }
                            Text(r.exists ? "\(r.branch) · \(r.commit)" : r.path)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                            Text(summary)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.028)))
                    }
                }
            }
        }
    }
}
