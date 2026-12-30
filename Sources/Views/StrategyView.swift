import SwiftUI

struct StrategyView: View {
    @ObservedObject var store: MonitorStore
    @State private var customGovEnabled: Bool = true

    private var lang: AppLanguage { store.language }

    var body: some View {
        ResponsiveScrollContainer { width in
            VStack(alignment: .leading, spacing: 14) {
                if let p = store.primary {
                    currentStateBanner(p)
                    presetsGrid(p, width: width)
                    customControlCard(p, width: width)
                    historyLogCard
                } else {
                    DashboardCard(lang.pick("未偵測到驅動", "No Driver Detected"), symbol: "exclamationmark.triangle") {
                        Text(lang.pick("請先確認 RedNavi 驅動已載入。", "Please verify that the RedNavi driver is loaded."))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear {
            if let p = store.primary {
                customGovEnabled = p.govEnabled
            }
        }
    }

    private func currentStateBanner(_ p: DriverInstanceSnapshot) -> some View {
        DashboardCard(
            lang.pick("目前運行策略狀態", "Current Strategy State"),
            symbol: "gauge.with.dots.needle.67percent",
            trailing: AnyView(
                StatusPill(
                    text: p.canControlStrategy
                        ? lang.pick("可即時切換（需管理員授權）", "Live Control (Admin Auth)")
                        : lang.pick("唯讀模式", "Read-only"),
                    color: p.canControlStrategy ? Palette.healthy : Palette.warning
                )
            )
        ) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 132), spacing: 12)], alignment: .leading, spacing: 10) {
                statBlock(
                    lang.pick("動態調頻器", "Governor"),
                    p.govEnabled ? "ON (Tier \(p.govTier ?? 0))" : "OFF",
                    p.govEnabled ? Palette.healthy : Palette.warning
                )
                statBlock("Soft Min / Max", "\(Fmt.int(p.activeSoftMinMhz))–\(Fmt.int(p.activeSoftMaxMhz)) MHz", Palette.upstreamBadge)
                statBlock(lang.pick("硬體範圍", "Hardware Range"), "\(Fmt.int(p.dpmGfxMinMhz))–\(Fmt.int(p.dpmGfxMaxMhz)) MHz", .secondary)
                statBlock(lang.pick("AC PPT 基準", "AC PPT Base"), Fmt.int(p.ppPptLimitAcW, suffix: " W"), Palette.power)
                statBlock(
                    lang.pick("目前熱點 / 風扇", "Hotspot / Fan"),
                    "\(Fmt.int(p.effectiveHotspotC, suffix: "°C")) / \(Fmt.int(p.fanRpm, suffix: " RPM"))",
                    Palette.tempColor(p.effectiveHotspotC)
                )
            }

            if let msg = store.lastStrategyMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: store.lastStrategySuccess ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(store.lastStrategySuccess ? Palette.healthy : Palette.warning)
                        .padding(.top, 1)
                    Text(msg)
                        .font(.system(size: 11.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill((store.lastStrategySuccess ? Palette.healthy : Palette.warning).opacity(0.10)))
            }

            if !p.canControlStrategy {
                Text(lang.pick(
                    "說明：策略切換透過私有驅動的 RN_UC_SMU_DPM_SET (UAPI 15) 寫入。若目前載入上游驅動（僅支援 boot-arg / 唯讀 smu-power），或 SMU 進入隔離保護狀態，寫入按鈕會自動停用以確保安全。",
                    "Note: Strategy switching writes via RN_UC_SMU_DPM_SET (UAPI 15) on the private driver. Controls are automatically disabled when running the read-only upstream driver or when SMU is quarantined."
                ))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func presetsGrid(_ p: DriverInstanceSnapshot, width: CGFloat) -> some View {
        DashboardCard(
            lang.pick("預設運行策略", "Strategy Presets"),
            symbol: "sparkles",
            trailing: AnyView(
                Toggle(
                    lang.pick("靜音／高性能使用固定頻率鎖定", "Lock fixed range for Silent / Perf"),
                    isOn: $store.useFixedPresetMode
                )
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.system(size: 11))
            )
        ) {
            Group {
                if width >= 720 {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(StrategyPreset.allCases) { preset in
                            presetCard(preset, p)
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        ForEach(StrategyPreset.allCases) { preset in
                            presetCard(preset, p)
                        }
                    }
                }
            }
        }
    }

    private func presetCard(_ preset: StrategyPreset, _ p: DriverInstanceSnapshot) -> some View {
        let isSelected = store.activePresetGuess == preset
        let color = Palette.presetColor(preset)
        let resolved = preset.resolve(
            hwMin: p.dpmGfxMinMhz ?? 255,
            hwMax: p.dpmGfxMaxMhz ?? 2900,
            pptDefault: p.ppPptLimitAcW ?? 145,
            pptRange: p.validPptRange,
            useFixed: store.useFixedPresetMode
        )
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: preset.symbol)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(color)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(color.opacity(0.15)))
                Spacer(minLength: 4)
                if isSelected {
                    StatusPill(text: lang.pick("目前推測模式", "Detected Mode"), color: color)
                }
            }
            Text(preset.title(lang))
                .font(.system(size: 15, weight: .bold))
            Text(preset.subtitle(lang))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            VStack(spacing: 4) {
                KeyValueRow(
                    key: lang.pick("調頻方式", "Mode"),
                    value: resolved.mode == "gov-on"
                        ? lang.pick("動態 Governor", "Dynamic Gov")
                        : lang.pick("固定 Soft Range", "Fixed Range")
                )
                KeyValueRow(key: lang.pick("GFXCLK 範圍", "GFXCLK Range"), value: "\(resolved.minMhz)–\(resolved.maxMhz) MHz")
                KeyValueRow(key: lang.pick("PPT 功耗上限", "PPT Limit"), value: "\(resolved.pptW) W")
            }
            Button {
                store.applyPreset(preset)
            } label: {
                HStack {
                    Spacer()
                    if store.isApplyingStrategy {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(isSelected
                             ? lang.pick("重新套用\(preset.title(lang))", "Reapply \(preset.title(lang))")
                             : lang.pick("切換為\(preset.title(lang))", "Apply \(preset.title(lang))"))
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .tint(color)
            .disabled(!p.canControlStrategy || store.isApplyingStrategy)
        }
        .padding(14)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(isSelected ? color.opacity(0.08) : Color.primary.opacity(0.03))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(isSelected ? color.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: 1.2)
        )
    }

    private func customControlCard(_ p: DriverInstanceSnapshot, width: CGFloat) -> some View {
        let hwMin = Double(p.dpmGfxMinMhz ?? 255)
        let hwMax = Double(p.dpmGfxMaxMhz ?? 2900)
        let pptLo = Double(p.validPptRange.lowerBound)
        let pptHi = Double(p.validPptRange.upperBound)

        return DashboardCard(lang.pick("自訂頻率與功耗上限", "Custom Clock & Power Limits"), symbol: "slider.horizontal.below.rectangle") {
            Toggle(lang.pick("啟用核心動態調頻器 (20 ms Governor)", "Enable kernel dynamic governor (20 ms)"), isOn: $customGovEnabled)
                .toggleStyle(.switch)
                .font(.system(size: 12))

            VStack(spacing: 12) {
                sliderRow(
                    label: "GFXCLK Soft Min",
                    valueText: "\(Int(store.customMinMhz)) MHz",
                    value: $store.customMinMhz,
                    range: hwMin...max(hwMin, store.customMaxMhz),
                    step: 25
                )
                sliderRow(
                    label: "GFXCLK Soft Max",
                    valueText: "\(Int(store.customMaxMhz)) MHz",
                    value: $store.customMaxMhz,
                    range: max(hwMin, store.customMinMhz)...max(hwMin + 25, hwMax),
                    step: 25
                )
                sliderRow(
                    label: lang.pick("PPT 功耗上限", "PPT Power Limit"),
                    valueText: lang.pick(
                        "\(Int(store.customPptW)) W（安全範圍 \(Int(pptLo))–\(Int(pptHi)) W）",
                        "\(Int(store.customPptW)) W (safe \(Int(pptLo))–\(Int(pptHi)) W)"
                    ),
                    value: $store.customPptW,
                    range: pptLo...max(pptLo + 1, pptHi),
                    step: 1
                )
            }

            let actionButtons = HStack(spacing: 10) {
                Button(lang.pick("套用自訂設定", "Apply Custom")) {
                    store.applyCustom(
                        enableGovernor: customGovEnabled,
                        minMhz: Int(store.customMinMhz),
                        maxMhz: Int(store.customMaxMhz),
                        pptW: Int(store.customPptW)
                    )
                }
                .buttonStyle(.borderedProminent)
                .disabled(!p.canControlStrategy || store.isApplyingStrategy)

                Button(lang.pick("恢復硬體預設", "Reset Defaults")) {
                    store.resetToHardwareDefaults()
                    store.customMinMhz = hwMin
                    store.customMaxMhz = hwMax
                    store.customPptW = Double(p.ppPptLimitAcW ?? 145)
                }
                .buttonStyle(.bordered)
                .disabled(!p.canControlStrategy || store.isApplyingStrategy)
            }

            let safetyNote = Text(lang.pick(
                "安全保證：寫入均經由隨附 Helper 驗證數值範圍，並受核心 PPT/DPM 安全上限保護。",
                "Safety: All values are validated by the bundled helper and bounded by kernel PPT/DPM limits."
            ))
            .font(.system(size: 10.5))
            .foregroundStyle(.tertiary)
            .fixedSize(horizontal: false, vertical: true)

            if width >= 720 {
                HStack(spacing: 12) {
                    actionButtons
                    Spacer(minLength: 8)
                    safetyNote
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    actionButtons
                    safetyNote
                }
            }
        }
    }

    private var historyLogCard: some View {
        DashboardCard(lang.pick("策略切換紀錄", "Strategy History"), symbol: "clock.arrow.circlepath") {
            if store.strategyLog.isEmpty {
                Text(lang.pick("尚未執行任何策略切換操作。", "No strategy changes applied yet."))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            } else {
                VStack(spacing: 6) {
                    ForEach(store.strategyLog) { entry in
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: entry.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(entry.success ? Palette.healthy : Palette.critical)
                                .padding(.top, 1)
                            Text(Fmt.timeHMS(entry.timestamp))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(entry.action.text(in: lang))
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text(entry.detail.text(in: lang))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
        }
    }

    private func sliderRow(label: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(label).font(.system(size: 12, weight: .medium)).lineLimit(1)
                Spacer(minLength: 6)
                Text(valueText)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Slider(value: value, in: range, step: step)
        }
    }

    private func statBlock(_ label: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
            Text(value)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
    }
}
