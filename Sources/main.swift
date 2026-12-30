import SwiftUI
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Keep running in the macOS menu bar / status bar when the main window is closed.
        return false
    }
}

@main
struct RedNaviMonitorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = MonitorStore()
    @State private var widgetController = DesktopWidgetController()
    @AppStorage("menuBarStyle") private var menuBarStyle: String = "compact"

    var body: some Scene {
        Window("RedNavi Monitor", id: "main") {
            MainContentView(store: store, widgetController: widgetController)
                .environment(\.appLanguage, store.language)
                .frame(minWidth: LayoutMetrics.minWindowWidth, minHeight: LayoutMetrics.minWindowHeight)
                .background(
                    WindowMinSizeAccessor(
                        minWidth: LayoutMetrics.minWindowWidth,
                        minHeight: LayoutMetrics.minWindowHeight
                    )
                )
        }
        .defaultSize(width: LayoutMetrics.defaultWindowWidth, height: LayoutMetrics.defaultWindowHeight)
        .windowToolbarStyle(.unified)

        MenuBarExtra {
            MenuBarView(store: store)
                .environment(\.appLanguage, store.language)
        } label: {
            let text = Fmt.menuBarText(
                for: store.primary,
                style: menuBarStyle,
                vcnPct: store.primary?.effectiveVcnPct
            )
            HStack(spacing: 4) {
                Image(systemName: "cpu.fill")
                if !text.isEmpty {
                    Text(text)
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)
    }
}

struct MainContentView: View {
    @ObservedObject var store: MonitorStore
    let widgetController: DesktopWidgetController
    @Environment(\.openWindow) private var openWindow

    private var lang: AppLanguage { store.language }

    var body: some View {
        NavigationSplitView {
            List(SidebarTab.allCases, selection: $store.selectedTab) { tab in
                Label(tab.title(lang), systemImage: tab.symbol)
                    .lineLimit(1)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 162, ideal: 192, max: 224)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 6) {
                    Divider()
                    HStack(spacing: 6) {
                        Circle()
                            .fill(store.isPaused ? Palette.warning : (store.primary != nil ? Palette.healthy : Palette.critical))
                            .frame(width: 7, height: 7)
                        Text(
                            store.isPaused
                                ? lang.pick("已暫停取樣", "Polling Paused")
                                : (store.primary != nil
                                   ? lang.pick("即時監測中", "Live Monitoring")
                                   : lang.pick("未偵測到驅動", "No Driver"))
                        )
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    }
                    if let p = store.primary {
                        Text("\(p.kind.shortName(lang)) · \(p.uapiLabel)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    HStack(spacing: 6) {
                        Button {
                            store.language = store.language == .zhHant ? .en : .zhHant
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "globe")
                                    .font(.system(size: 10))
                                Text(store.language == .zhHant ? "EN" : "中")
                                    .font(.system(size: 10, weight: .semibold))
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help(lang.pick("切換為英文", "Switch to Traditional Chinese"))

                        Button {
                            store.reopenOnboarding()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10))
                                Text(lang.pick("設置引導", "Setup"))
                                    .font(.system(size: 10, weight: .medium))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help(lang.pick("重新開啟設置引導", "Open Setup Guide"))
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } detail: {
            Group {
                switch store.selectedTab {
                case .overview:
                    OverviewView(store: store)
                case .system:
                    SystemView(store: store)
                case .drivers:
                    DualDriverView(store: store)
                case .thermals:
                    ThermalsAndClocksView(store: store)
                case .strategy:
                    StrategyView(store: store)
                case .video:
                    VideoView(store: store)
                case .processes:
                    ProcessesView(store: store)
                }
            }
            .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
            .clipped()
            .navigationTitle(store.selectedTab.title(lang))
            .toolbar {
                ToolbarItemGroup(placement: .automatic) {
                    Picker(lang.pick("取樣間隔", "Interval"), selection: $store.refreshInterval) {
                        Text("0.5s").tag(0.5)
                        Text("1s").tag(1.0)
                        Text("2s").tag(2.0)
                        Text("5s").tag(5.0)
                    }
                    .pickerStyle(.segmented)
                    .controlSize(.small)
                    .frame(width: 158)
                    .help(lang.pick("取樣更新間隔", "Telemetry refresh interval"))

                    Button {
                        store.isPaused.toggle()
                    } label: {
                        Image(systemName: store.isPaused ? "play.fill" : "pause.fill")
                    }
                    .help(store.isPaused ? lang.pick("繼續監測", "Resume polling") : lang.pick("暫停監測", "Pause polling"))
                    .accessibilityLabel(store.isPaused ? lang.pick("繼續", "Resume") : lang.pick("暫停", "Pause"))

                    Button {
                        store.refreshNow(forceMetadata: true)
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .help(lang.pick("重新整理", "Refresh now"))
                    .accessibilityLabel(lang.pick("重新整理", "Refresh"))

                    Button {
                        store.desktopWidgetEnabled.toggle()
                    } label: {
                        Image(systemName: store.desktopWidgetEnabled ? "rectangle.on.rectangle.fill" : "rectangle.on.rectangle")
                    }
                    .help(
                        store.desktopWidgetEnabled
                            ? lang.pick("隱藏桌面小工具", "Hide desktop widget")
                            : lang.pick("顯示桌面小工具", "Show desktop widget")
                    )
                    .accessibilityLabel(lang.pick("桌面小工具", "Desktop Widget"))
                }
            }
        }
        .sheet(isPresented: $store.showOnboarding) {
            OnboardingView(store: store)
                .environment(\.appLanguage, store.language)
        }
        .onAppear {
            widgetController.attach(to: store) {
                openWindow(id: "main")
            }
        }
    }
}
