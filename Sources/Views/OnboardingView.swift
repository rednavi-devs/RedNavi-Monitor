import SwiftUI

struct OnboardingView: View {
    @ObservedObject var store: MonitorStore
    @AppStorage("menuBarStyle") private var menuBarStyle: String = "compact"
    @State private var step: Int = 0

    private var lang: AppLanguage { store.language }
    private let totalSteps = 3

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 18) {
                    switch step {
                    case 0:
                        welcomeAndLanguageStep
                    case 1:
                        preferencesStep
                    default:
                        readyStep
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            footerBar
        }
        .frame(width: 560, height: 448)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Palette.accent.opacity(0.16))
                    .frame(width: 34, height: 34)
                Image(systemName: "cpu.fill")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Palette.accent)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("RedNavi Monitor")
                    .font(.system(size: 14, weight: .bold))
                Text(stepSubtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 6) {
                ForEach(0..<totalSteps, id: \.self) { idx in
                    Capsule()
                        .fill(idx == step ? Palette.accent : Color.primary.opacity(0.16))
                        .frame(width: idx == step ? 20 : 7, height: 6)
                        .animation(.easeInOut(duration: 0.2), value: step)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 13)
    }

    private var stepSubtitle: String {
        switch step {
        case 0: return lang.pick("步驟 1 / 3 · 語言與歡迎", "Step 1 of 3 · Language & Welcome")
        case 1: return lang.pick("步驟 2 / 3 · 監測與狀態欄偏好", "Step 2 of 3 · Monitoring & Menu Bar")
        default: return lang.pick("步驟 3 / 3 · 準備就緒", "Step 3 of 3 · Ready to Monitor")
        }
    }

    private var welcomeAndLanguageStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(lang.pick("歡迎使用 RedNavi Monitor", "Welcome to RedNavi Monitor"))
                    .font(.system(size: 20, weight: .bold))
                Text(lang.pick(
                    "專為 AMD Radeon RX 7600（RedNavi 上游與私有 P4 雙驅動）打造的即時監測工具。請先選擇介面語言，所有畫面與數據標籤會立即切換。",
                    "Real-time telemetry and strategy control for AMD Radeon RX 7600 (RedNavi upstream and private P4 drivers). Pick your display language to get started—changes apply instantly."
                ))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(lang.pick("介面語言 / Display Language", "Display Language / 介面語言"))
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    ForEach(AppLanguage.allCases) { option in
                        let selected = store.language == option
                        Button {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                store.language = option
                            }
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    Circle()
                                        .fill(selected ? Palette.accent : Color.primary.opacity(0.08))
                                        .frame(width: 36, height: 36)
                                    Text(option.shortCode)
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(selected ? .white : .primary)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(option.nativeName)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Text(option.subtitle)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 16))
                                        .foregroundStyle(Palette.accent)
                                }
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selected ? Palette.accent.opacity(0.10) : Color.primary.opacity(0.04))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(selected ? Palette.accent.opacity(0.65) : Color.primary.opacity(0.10), lineWidth: 1.4)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            detectionStatusBanner
        }
    }

    private var detectionStatusBanner: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(store.primary != nil ? Palette.healthy : Palette.warning)
                .frame(width: 8, height: 8)
            if let p = store.primary {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lang.pick("已偵測到 GPU 驅動：\(p.modelName)", "Detected GPU Driver: \(p.modelName)"))
                        .font(.system(size: 12, weight: .semibold))
                    Text("\(p.kind.displayName(lang)) · \(p.uapiLabel) · \(p.telemetrySource.label(lang))")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            } else {
                Text(lang.pick(
                    "尚未偵測到 RedNavi 驅動，完成引導後仍可在主畫面隨時重新整理。",
                    "No RedNavi driver detected yet. You can refresh anytime after setup."
                ))
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill((store.primary != nil ? Palette.healthy : Palette.warning).opacity(0.09))
        )
    }

    private var preferencesStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(lang.pick("監測與狀態欄設定", "Monitoring & Menu Bar"))
                    .font(.system(size: 20, weight: .bold))
                Text(lang.pick(
                    "設定預設取樣頻率與 macOS 狀態欄文字格式，之後也可在工具列或狀態欄彈窗隨時調整。",
                    "Choose your default polling interval and macOS menu bar format. You can adjust these anytime from the toolbar or menu bar popover."
                ))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            DashboardCard(lang.pick("預設取樣間隔", "Polling Interval"), symbol: "timer") {
                Picker("", selection: $store.refreshInterval) {
                    Text("0.5s").tag(0.5)
                    Text("1s").tag(1.0)
                    Text("2s").tag(2.0)
                    Text("5s").tag(5.0)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                Text(lang.pick(
                    "建議使用 1s 兼顧即時性與低 CPU 負擔；進行超頻或壓測觀察時可切到 0.5s。",
                    "1s balances responsiveness and low overhead. Switch to 0.5s while stress-testing or tuning."
                ))
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            }

            DashboardCard(lang.pick("狀態欄顯示樣式", "Menu Bar Style"), symbol: "menubar.rectangle") {
                let styles = ["compact", "tempPower", "full", "iconOnly"]
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(styles, id: \.self) { style in
                        let selected = menuBarStyle == style
                        let preview = Fmt.menuBarText(
                            for: store.primary,
                            style: style,
                            vcnPct: store.primary?.effectiveVcnPct
                        )
                        Button {
                            menuBarStyle = style
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(L10n.menuBarStyleName(style, lang: lang))
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 12))
                                            .foregroundStyle(Palette.accent)
                                    }
                                }
                                HStack(spacing: 4) {
                                    Image(systemName: "cpu.fill")
                                        .font(.system(size: 10))
                                    Text(preview.isEmpty ? lang.pick("僅顯示圖示", "Icon only") : preview)
                                        .font(.system(size: 10, design: .monospaced))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)
                                }
                                .foregroundStyle(.secondary)
                            }
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(selected ? Palette.accent.opacity(0.10) : Color.primary.opacity(0.04))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(selected ? Palette.accent.opacity(0.6) : Color.primary.opacity(0.08), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(lang.pick("一切就緒", "You're All Set"))
                    .font(.system(size: 20, weight: .bold))
                Text(lang.pick(
                    "關閉主視窗後 RedNavi Monitor 仍會常駐在 macOS 狀態欄。你隨時可以從側邊欄底部或狀態欄彈窗切換語言與重開此引導。",
                    "RedNavi Monitor stays active in the macOS menu bar after closing the main window. You can switch language or reopen this guide anytime from the sidebar footer or menu bar."
                ))
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }

            VStack(spacing: 9) {
                featureRow(
                    symbol: "square.split.2x1",
                    color: Palette.upstreamBadge,
                    title: lang.pick("雙驅動自動適配", "Dual-Driver Awareness"),
                    desc: lang.pick(
                        "自動區分私有 Navi33P4 (UAPI 15) 與上游 RedNavi (UAPI 11)，不支援寫入時自動保護為唯讀。",
                        "Automatically detects Private Navi33P4 (UAPI 15) and Upstream RedNavi (UAPI 11), locking write controls to read-only when unsupported."
                    )
                )
                featureRow(
                    symbol: "arrow.up.left.and.arrow.down.right",
                    color: Palette.healthy,
                    title: lang.pick("動態視窗佈局", "Responsive Layout"),
                    desc: lang.pick(
                        "縮小視窗時卡片、圖表與進程列表會自動重新排列，最小可行視窗為 \(Int(LayoutMetrics.minWindowWidth))×\(Int(LayoutMetrics.minWindowHeight))。",
                        "Cards, charts, and tables automatically reflow as you resize—down to the \(Int(LayoutMetrics.minWindowWidth))×\(Int(LayoutMetrics.minWindowHeight)) minimum window size."
                    )
                )
                featureRow(
                    symbol: "slider.horizontal.3",
                    color: Palette.power,
                    title: lang.pick("策略切換需管理員授權", "Authenticated Strategy Control"),
                    desc: lang.pick(
                        "靜音／平衡／高性能與自訂 PPT 上限僅在私有驅動啟用，每次寫入都經由內建 Helper 驗證數值安全範圍。",
                        "Silent, Balanced, Performance, and custom PPT caps run only on the private driver through the range-validated helper."
                    )
                )
                featureRow(
                    symbol: "desktopcomputer",
                    color: Palette.memory,
                    title: lang.pick("通用 CPU / RAM / 硬碟監測", "CPU, RAM & Disk Monitoring"),
                    desc: lang.pick(
                        "免管理員權限即時監測各核心負載、記憶體組成與壓力、磁碟空間與即時讀寫速率。",
                        "Unprivileged real-time monitoring of per-thread CPU load, memory breakdown & pressure, volumes, and disk throughput."
                    )
                )
                featureRow(
                    symbol: "play.rectangle.on.rectangle",
                    color: Palette.video,
                    title: lang.pick("VCN 4.0 與 VideoToolbox 探測", "VCN 4.0 & VideoToolbox Probe"),
                    desc: lang.pick(
                        "區分核心 VCN 韌體狀態與實際硬解／硬編能力，避免被系統表層旗標誤導。",
                        "Separates kernel VCN firmware init state from real VideoToolbox HW decode/encode availability."
                    )
                )
            }
        }
    }

    private func featureRow(symbol: String, color: Color, title: String, desc: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.14)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                Text(desc)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.03)))
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            if step > 0 {
                Button(lang.pick("上一步", "Back")) {
                    withAnimation(.easeInOut(duration: 0.18)) { step -= 1 }
                }
                .buttonStyle(.bordered)
            } else {
                Button(lang.pick("略過", "Skip")) {
                    store.completeOnboarding()
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }

            Spacer()

            if step < totalSteps - 1 {
                Button(lang.pick("下一步", "Next")) {
                    withAnimation(.easeInOut(duration: 0.18)) { step += 1 }
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
                .keyboardShortcut(.defaultAction)
            } else {
                Button(lang.pick("開始使用", "Get Started")) {
                    store.completeOnboarding()
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.accent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }
}
