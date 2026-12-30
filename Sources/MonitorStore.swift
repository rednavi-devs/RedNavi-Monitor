import Foundation
import SwiftUI

@MainActor
final class MonitorStore: ObservableObject {
    @Published var selectedTab: SidebarTab = .overview
    @Published var instances: [DriverInstanceSnapshot] = []
    @Published var primaryIndex: Int = 0
    @Published var history: [HistorySample] = []
    @Published var processes: [ProcessUsageEntry] = []
    @Published var kexts: [KextInfo] = []
    @Published var repos: [RepoBaseline] = []
    @Published var gpuBundles: [String] = []

    // Video monitoring
    @Published var codecs: [VideoCodecCapability] = []
    @Published var videoPlugins: [String] = []
    @Published var videoProcesses: [VideoProcessEntry] = []
    @Published var videoEvents: [VideoEventEntry] = []
    @Published var vcnSubmitsPerSec: Double = 0

    // Localization & onboarding
    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey)
        }
    }
    @Published var hasCompletedOnboarding: Bool {
        didSet {
            UserDefaults.standard.set(hasCompletedOnboarding, forKey: Self.onboardingKey)
        }
    }
    @Published var showOnboarding: Bool = false

    // Polling controls
    @Published var refreshInterval: TimeInterval = 1.0 {
        didSet {
            UserDefaults.standard.set(refreshInterval, forKey: Self.refreshIntervalKey)
            restartTimer()
        }
    }
    @Published var isPaused: Bool = false
    @Published var lastUpdated: Date?

    // Strategy controls
    @Published var isApplyingStrategy: Bool = false
    @Published var lastStrategyMessageText: LocalizedText?
    @Published var lastStrategySuccess: Bool = true
    @Published var strategyLog: [StrategyLogEntry] = []
    @Published var useFixedPresetMode: Bool = false
    @Published var customMinMhz: Double = 300
    @Published var customMaxMhz: Double = 2900
    @Published var customPptW: Double = 145
    @Published var customSeeded: Bool = false

    var lastStrategyMessage: String? {
        lastStrategyMessageText?.text(in: language)
    }

    func t(_ zh: String, _ en: String) -> String {
        language.pick(zh, en)
    }

    private static let languageKey = "appLanguage"
    private static let onboardingKey = "hasCompletedOnboarding"
    private static let refreshIntervalKey = "refreshInterval"
    private static let widgetEnabledKey = "desktopWidgetEnabled"
    private static let widgetSizeKey = "desktopWidgetSize"
    private static let widgetPlacementKey = "desktopWidgetPlacement"
    private static let widgetOpacityKey = "desktopWidgetOpacity"
    private static let widgetLockedKey = "desktopWidgetLocked"

    // General system monitoring (CPU / RAM / Disk)
    @Published var system: SystemMetricsSnapshot = SystemMetricsSnapshot()
    @Published var systemHistory: [SystemHistorySample] = []

    // Desktop widget preferences
    @Published var desktopWidgetEnabled: Bool {
        didSet {
            UserDefaults.standard.set(desktopWidgetEnabled, forKey: Self.widgetEnabledKey)
            onWidgetSettingsChanged?()
        }
    }
    @Published var desktopWidgetSize: DesktopWidgetSize {
        didSet {
            UserDefaults.standard.set(desktopWidgetSize.rawValue, forKey: Self.widgetSizeKey)
            onWidgetSettingsChanged?()
        }
    }
    @Published var desktopWidgetPlacement: DesktopWidgetPlacement {
        didSet {
            UserDefaults.standard.set(desktopWidgetPlacement.rawValue, forKey: Self.widgetPlacementKey)
            onWidgetSettingsChanged?()
        }
    }
    @Published var desktopWidgetOpacity: Double {
        didSet {
            let clamped = min(1.0, max(0.5, desktopWidgetOpacity))
            if clamped != desktopWidgetOpacity {
                desktopWidgetOpacity = clamped
                return
            }
            UserDefaults.standard.set(desktopWidgetOpacity, forKey: Self.widgetOpacityKey)
        }
    }
    @Published var desktopWidgetLocked: Bool {
        didSet {
            UserDefaults.standard.set(desktopWidgetLocked, forKey: Self.widgetLockedKey)
            onWidgetSettingsChanged?()
        }
    }
    var onWidgetSettingsChanged: (() -> Void)?

    // Internal state
    private let collector = DriversCollector()
    private let systemMonitor = SystemMonitor()
    private let videoMonitor = VideoMonitor()
    private var timer: Timer?
    private var isSampling = false
    private let maxHistoryCount = 180
    private var prevProcessGpuTimeMs: [Int32: Double] = [:]
    private var prevProcessVcnSubmits: [Int32: UInt64] = [:]
    private var prevTotalVcnSubmits: UInt64?
    private var prevSampleDate: Date?
    private var lastVideoActiveState: Bool = false

    var primary: DriverInstanceSnapshot? {
        guard !instances.isEmpty else { return nil }
        return instances[min(primaryIndex, instances.count - 1)]
    }

    var privateDriver: DriverInstanceSnapshot? {
        instances.first { $0.kind == .privateP4 }
    }

    var upstreamDriver: DriverInstanceSnapshot? {
        instances.first { $0.kind == .upstream }
    }

    var activePresetGuess: StrategyPreset? {
        guard let p = primary, p.dpmValid else { return nil }
        let hwMax = p.dpmGfxMaxMhz ?? 2900
        if p.govEnabled {
            let floor = p.govFloorMhz ?? p.dpmGfxMinMhz ?? 300
            let ceil = p.govCeilMhz ?? p.activeSoftMaxMhz ?? hwMax
            if ceil <= 1600 { return .silent }
            if floor < 900 && ceil <= 2300 { return .balanced }
            if floor >= 900 && ceil >= hwMax - 150 { return .performance }
            return nil
        } else {
            let softMin = p.activeSoftMinMhz ?? 0
            let softMax = p.activeSoftMaxMhz ?? hwMax
            if softMax <= 1500 { return .silent }
            if softMin >= Int(Double(hwMax) * 0.60) && softMax >= hwMax - 150 { return .performance }
            return nil
        }
    }

    init() {
        let defaults = UserDefaults.standard
        if let rawLang = defaults.string(forKey: Self.languageKey),
           let savedLang = AppLanguage(rawValue: rawLang) {
            self.language = savedLang
        } else {
            self.language = AppLanguage.systemDefault
        }
        let completed = defaults.bool(forKey: Self.onboardingKey)
        self.hasCompletedOnboarding = completed
        self.showOnboarding = !completed

        let savedInterval = defaults.double(forKey: Self.refreshIntervalKey)
        if [0.5, 1.0, 2.0, 5.0].contains(savedInterval) {
            self.refreshInterval = savedInterval
        }

        self.desktopWidgetEnabled = defaults.bool(forKey: Self.widgetEnabledKey)
        if let rawSize = defaults.string(forKey: Self.widgetSizeKey),
           let sz = DesktopWidgetSize(rawValue: rawSize) {
            self.desktopWidgetSize = sz
        } else {
            self.desktopWidgetSize = .medium
        }
        if let rawPlace = defaults.string(forKey: Self.widgetPlacementKey),
           let place = DesktopWidgetPlacement(rawValue: rawPlace) {
            self.desktopWidgetPlacement = place
        } else {
            self.desktopWidgetPlacement = .desktop
        }
        if defaults.object(forKey: Self.widgetOpacityKey) != nil {
            self.desktopWidgetOpacity = min(1.0, max(0.5, defaults.double(forKey: Self.widgetOpacityKey)))
        } else {
            self.desktopWidgetOpacity = 0.92
        }
        self.desktopWidgetLocked = defaults.bool(forKey: Self.widgetLockedKey)

        refreshNow(forceMetadata: true)
        restartTimer()
    }

    func completeOnboarding() {
        hasCompletedOnboarding = true
        showOnboarding = false
    }

    func reopenOnboarding() {
        showOnboarding = true
    }

    deinit {
        timer?.invalidate()
    }

    func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isPaused else { return }
                self.refreshNow(forceMetadata: false)
            }
        }
    }

    func refreshNow(forceMetadata: Bool = false) {
        guard !isSampling else { return }
        isSampling = true
        let collectorRef = collector
        let systemRef = systemMonitor
        let videoRef = videoMonitor

        Task.detached(priority: .utility) {
            let res = collectorRef.collect(forceMetadataRefresh: forceMetadata)
            let sysSnap = systemRef.collect(forceVolumeRefresh: forceMetadata)
            let codecs = videoRef.probeCodecs(force: forceMetadata)
            let plugins = videoRef.scanInstalledVideoPlugins()
            await MainActor.run { [weak self] in
                self?.applyCollection(res, system: sysSnap, codecs: codecs, plugins: plugins, videoRef: videoRef)
                self?.isSampling = false
            }
        }
    }

    private func applyCollection(
        _ res: DriversCollector.CollectionResult,
        system: SystemMetricsSnapshot,
        codecs: [VideoCodecCapability],
        plugins: [String],
        videoRef: VideoMonitor
    ) {
        let now = Date()
        let dt = max(0.2, prevSampleDate.map { now.timeIntervalSince($0) } ?? refreshInterval)

        self.instances = res.instances
        self.kexts = res.kexts
        self.repos = res.repos
        self.gpuBundles = res.gpuBundles
        self.system = system
        self.codecs = codecs
        self.videoPlugins = plugins
        self.lastUpdated = now

        let sysSample = SystemHistorySample(
            timestamp: now,
            cpuTotalPct: system.cpu.totalUsagePct,
            cpuUserPct: system.cpu.userPct,
            cpuSystemPct: system.cpu.systemPct,
            memUsedPct: system.memory.usagePct,
            diskReadMBs: system.totalReadBytesPerSec / 1_048_576.0,
            diskWriteMBs: system.totalWriteBytesPerSec / 1_048_576.0
        )
        systemHistory.append(sysSample)
        if systemHistory.count > maxHistoryCount {
            systemHistory.removeFirst(systemHistory.count - maxHistoryCount)
        }

        // Seed custom sliders once from real hardware bounds.
        if !customSeeded, let p = primary, p.dpmValid {
            customMinMhz = Double(p.activeSoftMinMhz ?? p.dpmGfxMinMhz ?? 300)
            customMaxMhz = Double(p.activeSoftMaxMhz ?? p.dpmGfxMaxMhz ?? 2900)
            customPptW = Double(p.ppPptLimitAcW ?? 145)
            customSeeded = true
        }

        // Compute per-process deltas.
        let updatedProcesses = res.processes.map { proc -> ProcessUsageEntry in
            let prevGpu = prevProcessGpuTimeMs[proc.pid] ?? proc.gpuTimeMs
            let deltaMs = max(0, proc.gpuTimeMs - prevGpu)
            let pct = min(100, (deltaMs / (dt * 1000.0)) * 100.0)
            let prevVcn = prevProcessVcnSubmits[proc.pid] ?? proc.vcnSubmits
            let vcnDelta = proc.vcnSubmits >= prevVcn ? (proc.vcnSubmits - prevVcn) : 0
            let vcnRate = Double(vcnDelta) / dt
            prevProcessGpuTimeMs[proc.pid] = proc.gpuTimeMs
            prevProcessVcnSubmits[proc.pid] = proc.vcnSubmits
            return ProcessUsageEntry(
                pid: proc.pid,
                name: proc.name,
                creator: proc.creator,
                gpuTimeMs: proc.gpuTimeMs,
                gpuDeltaPct: pct,
                lastSubmittedAbs: proc.lastSubmittedAbs,
                vramBytes: proc.vramBytes,
                gfxSubmits: proc.gfxSubmits,
                vcnSubmits: proc.vcnSubmits,
                sdmaSubmits: proc.sdmaSubmits,
                vcnPerSec: vcnRate
            )
        }
        self.processes = updatedProcesses

        // Aggregate VCN submit rate.
        let totalVcn = primary?.accelVcnSubmits ?? updatedProcesses.reduce(0) { $0 + $1.vcnSubmits }
        if let prev = prevTotalVcnSubmits, totalVcn >= prev {
            self.vcnSubmitsPerSec = Double(totalVcn - prev) / dt
        } else {
            self.vcnSubmitsPerSec = 0
        }
        prevTotalVcnSubmits = totalVcn

        // Discover video processes with updated VCN rate.
        let vidProcs = videoRef.discoverVideoProcesses(gpuProcesses: updatedProcesses)
        self.videoProcesses = vidProcs

        // Append history sample.
        if let p = primary {
            let sample = HistorySample(
                timestamp: now,
                gfxClkMhz: Double(p.effectiveGfxMhz ?? 0),
                softMaxMhz: Double(p.activeSoftMaxMhz ?? p.dpmGfxMaxMhz ?? 0),
                softMinMhz: Double(p.activeSoftMinMhz ?? p.dpmGfxMinMhz ?? 0),
                uclkMhz: Double(p.effectiveUclkMhz ?? 0),
                fclkMhz: Double(p.fclkMhz ?? 0),
                socClkMhz: Double(p.socClkMhz ?? 0),
                vclk0Mhz: Double(p.vclk0Mhz ?? 0),
                dclk0Mhz: Double(p.dclk0Mhz ?? 0),
                tempEdgeC: Double(p.tempEdgeC ?? 0),
                tempHotspotC: Double(p.effectiveHotspotC ?? 0),
                tempMemC: Double(p.tempMemC ?? 0),
                fanRpm: Double(p.fanRpm ?? 0),
                fanPwmPct: Double(p.fanPwmPct ?? 0),
                powerW: Double(p.effectivePowerW ?? 0),
                gpuUtilPct: Double(p.effectiveUtilPct ?? 0),
                vcnUtilPct: Double(p.effectiveVcnPct ?? 0),
                vcnSubmitsPerSec: self.vcnSubmitsPerSec
            )
            history.append(sample)
            if history.count > maxHistoryCount {
                history.removeFirst(history.count - maxHistoryCount)
            }

            // Track video engine transitions.
            let vcnPct = p.effectiveVcnPct ?? 0
            let isVideoActive = vcnPct > 0 || self.vcnSubmitsPerSec > 0.1 || (p.vclk0Mhz ?? 0) > 100
            if isVideoActive != lastVideoActiveState {
                lastVideoActiveState = isVideoActive
                let rateStr = String(format: "%.1f", vcnSubmitsPerSec)
                let vclk = p.vclk0Mhz ?? 0
                let msg = isVideoActive
                    ? LocalizedText(
                        zh: "VCN 活動啟動：VCN \(vcnPct)%，VCLK0 \(vclk) MHz，提交速率 \(rateStr)/s",
                        en: "VCN active: VCN \(vcnPct)%, VCLK0 \(vclk) MHz, submit rate \(rateStr)/s"
                    )
                    : LocalizedText(
                        zh: "VCN 回到閒置狀態",
                        en: "VCN returned to idle"
                    )
                videoEvents.insert(VideoEventEntry(timestamp: now, message: msg, isActive: isVideoActive), at: 0)
                if videoEvents.count > 40 { videoEvents.removeLast() }
            }
        }

        prevSampleDate = now
    }

    // MARK: - Strategy Actions (Admin-authenticated helper via osascript)

    func applyPreset(_ preset: StrategyPreset) {
        let label = LocalizedText(zh: preset.title(.zhHant), en: preset.title(.en))
        guard let p = primary, p.canControlStrategy else {
            recordStrategyResult(
                action: label,
                detail: LocalizedText(
                    zh: "目前驅動不支援 RN_UC_SMU_DPM_SET",
                    en: "Current driver does not support RN_UC_SMU_DPM_SET"
                ),
                success: false
            )
            return
        }
        let hwMin = p.dpmGfxMinMhz ?? 255
        let hwMax = p.dpmGfxMaxMhz ?? 2900
        let pptDefault = p.ppPptLimitAcW ?? 145
        let resolved = preset.resolve(
            hwMin: hwMin,
            hwMax: hwMax,
            pptDefault: pptDefault,
            pptRange: p.validPptRange,
            useFixed: useFixedPresetMode
        )
        runHelper(
            actionLabel: label,
            args: [resolved.mode, String(resolved.minMhz), String(resolved.maxMhz), String(resolved.pptW)],
            humanSummary: LocalizedText(zh: resolved.summaryZh, en: resolved.summaryEn)
        )
    }

    func applyCustom(enableGovernor: Bool, minMhz: Int, maxMhz: Int, pptW: Int) {
        let label = enableGovernor
            ? LocalizedText(zh: "自訂動態調頻", en: "Custom Governor")
            : LocalizedText(zh: "自訂固定範圍", en: "Custom Fixed Range")
        guard let p = primary, p.canControlStrategy else {
            recordStrategyResult(
                action: label,
                detail: LocalizedText(
                    zh: "目前驅動不支援 RN_UC_SMU_DPM_SET",
                    en: "Current driver does not support RN_UC_SMU_DPM_SET"
                ),
                success: false
            )
            return
        }
        let hwMin = p.dpmGfxMinMhz ?? 255
        let hwMax = p.dpmGfxMaxMhz ?? 2900
        let clampedMin = max(hwMin, min(hwMax, minMhz))
        let clampedMax = max(clampedMin, min(hwMax, maxMhz))
        let clampedPpt = max(p.validPptRange.lowerBound, min(p.validPptRange.upperBound, pptW))
        let cmd = enableGovernor ? "gov-on" : "gfx-range"
        runHelper(
            actionLabel: label,
            args: [cmd, String(clampedMin), String(clampedMax), String(clampedPpt)],
            humanSummary: LocalizedText(
                zh: "\(clampedMin)–\(clampedMax) MHz · PPT \(clampedPpt) W",
                en: "\(clampedMin)–\(clampedMax) MHz · PPT \(clampedPpt) W"
            )
        )
    }

    func resetToHardwareDefaults() {
        let label = LocalizedText(zh: "恢復硬體預設", en: "Reset Defaults")
        guard let p = primary, p.canControlStrategy else {
            recordStrategyResult(
                action: label,
                detail: LocalizedText(
                    zh: "目前驅動不支援 RN_UC_SMU_DPM_SET",
                    en: "Current driver does not support RN_UC_SMU_DPM_SET"
                ),
                success: false
            )
            return
        }
        let defaultPpt = p.ppPptLimitAcW ?? 145
        runHelper(
            actionLabel: label,
            args: ["reset", String(defaultPpt)],
            humanSummary: LocalizedText(
                zh: "重置 GFXCLK Soft Range 與 PPT \(defaultPpt) W",
                en: "Reset GFXCLK Soft Range and PPT \(defaultPpt) W"
            )
        )
    }

    private func helperPath() -> String {
        let bundleHelper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/rednavi-dpm-ctl").path
        if FileManager.default.isExecutableFile(atPath: bundleHelper) {
            return bundleHelper
        }
        let siblingHelper = Bundle.main.bundleURL
            .deletingLastPathComponent()
            .appendingPathComponent("rednavi-dpm-ctl").path
        if FileManager.default.isExecutableFile(atPath: siblingHelper) {
            return siblingHelper
        }
        return bundleHelper
    }

    private func runHelper(actionLabel: LocalizedText, args: [String], humanSummary: LocalizedText) {
        guard !isApplyingStrategy else { return }
        let path = helperPath()
        guard FileManager.default.isExecutableFile(atPath: path) else {
            recordStrategyResult(
                action: actionLabel,
                detail: LocalizedText(zh: "找不到控制工具：\(path)", en: "Helper binary not found: \(path)"),
                success: false
            )
            return
        }

        // Strict numeric argument sanitization before passing to osascript.
        let escapedPath = path.replacingOccurrences(of: "'", with: "'\\''")
        let safeArgs = args.map { arg -> String in
            let cleaned = arg.filter { $0.isLetter || $0.isNumber || $0 == "-" }
            return cleaned
        }.joined(separator: " ")
        let shellCmd = "'\(escapedPath)' \(safeArgs)"
        let scriptSrc = "do shell script \"\(shellCmd.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\""))\" with administrator privileges"

        isApplyingStrategy = true
        lastStrategyMessageText = LocalizedText(
            zh: "等待管理員授權以套用「\(actionLabel.zh)」…",
            en: "Waiting for administrator authorization to apply \"\(actionLabel.en)\"…"
        )

        Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", scriptSrc]
            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            var stdoutStr = ""
            var stderrStr = ""
            var exitCode: Int32 = -1
            do {
                try proc.run()
                let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                proc.waitUntilExit()
                exitCode = proc.terminationStatus
                stdoutStr = String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                stderrStr = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            } catch {
                stderrStr = error.localizedDescription
            }

            let finalStdout = stdoutStr
            let finalStderr = stderrStr
            let finalExitCode = exitCode

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.isApplyingStrategy = false
                if let obj = Self.extractHelperJSON(from: finalStdout) ?? Self.extractHelperJSON(from: finalStderr) {
                    let ok = (obj["ok"] as? Bool) ?? false
                    let kr = (obj["kr"] as? NSNumber)?.uint32Value ?? 0
                    let amin = (obj["applied_min"] as? NSNumber)?.intValue ?? 0
                    let amax = (obj["applied_max"] as? NSNumber)?.intValue ?? 0
                    let pptDone = (obj["ppt_attempted"] as? Bool) ?? false
                    let pptKr = (obj["ppt_kr"] as? NSNumber)?.uint32Value ?? 0
                    let pptApplied = (obj["ppt_applied"] as? NSNumber)?.intValue ?? 0
                    let pptRc = (obj["ppt_rc"] as? NSNumber)?.int32Value ?? 0
                    let pptResp = (obj["ppt_resp"] as? NSNumber)?.uint32Value ?? 0
                    let pptOk = !pptDone || pptKr == 0
                    let detail: LocalizedText
                    if ok && finalExitCode == 0 {
                        let pptSuffix = pptDone ? " · PPT \(pptApplied) W" : ""
                        detail = LocalizedText(
                            zh: "已套用 \(amin)–\(amax) MHz\(pptSuffix)（\(humanSummary.zh)）",
                            en: "Applied \(amin)–\(amax) MHz\(pptSuffix) (\(humanSummary.en))"
                        )
                    } else if kr == 0 && pptDone && !pptOk {
                        let respInfo = Self.smuResponseLabel(pptResp)
                        let diagParts = pptResp != 0
                            ? String(format: "kr=0x%08x, rc=%d, resp=0x%x%@", pptKr, pptRc, pptResp, respInfo)
                            : String(format: "kr=0x%08x, rc=%d", pptKr, pptRc)
                        detail = LocalizedText(
                            zh: "頻率範圍已套用 \(amin)–\(amax) MHz，但 PPT 寫入失敗（\(diagParts)）",
                            en: "Clock range applied \(amin)–\(amax) MHz, but PPT write failed (\(diagParts))"
                        )
                    } else {
                        let errDetail = obj["detail"] as? String
                            ?? String(format: "kr=0x%08x, rc=(%d,%d)", kr, (obj["soft_min_rc"] as? NSNumber)?.int32Value ?? 0, (obj["soft_max_rc"] as? NSNumber)?.int32Value ?? 0)
                        let pptSuffixZh = (!pptOk ? String(format: "；PPT 寫入失敗 (kr=0x%08x, rc=%d, resp=0x%x%@)", pptKr, pptRc, pptResp, Self.smuResponseLabel(pptResp)) : "")
                        let pptSuffixEn = (!pptOk ? String(format: "; PPT write failed (kr=0x%08x, rc=%d, resp=0x%x%@)", pptKr, pptRc, pptResp, Self.smuResponseLabel(pptResp)) : "")
                        detail = LocalizedText(
                            zh: "套用失敗：\(errDetail)\(pptSuffixZh)",
                            en: "Apply failed: \(errDetail)\(pptSuffixEn)"
                        )
                    }
                    self.recordStrategyResult(action: actionLabel, detail: detail, success: ok && finalExitCode == 0)
                } else if finalExitCode != 0 {
                    let detail: LocalizedText
                    if finalStderr.contains("-128") || finalStderr.contains("User canceled") {
                        detail = LocalizedText(zh: "已取消管理員授權", en: "Administrator authorization canceled")
                    } else if finalStderr.isEmpty {
                        detail = LocalizedText(zh: "套用失敗 (exit \(finalExitCode))", en: "Failed to apply (exit \(finalExitCode))")
                    } else {
                        detail = LocalizedText(zh: finalStderr, en: finalStderr)
                    }
                    self.recordStrategyResult(action: actionLabel, detail: detail, success: false)
                    return
                } else {
                    let detail = finalStdout.isEmpty
                        ? humanSummary
                        : LocalizedText(zh: finalStdout, en: finalStdout)
                    self.recordStrategyResult(action: actionLabel, detail: detail, success: true)
                }
                self.refreshNow(forceMetadata: false)
            }
        }
    }

    private static func extractHelperJSON(from text: String) -> [String: Any]? {
        guard let start = text.firstIndex(of: "{"),
              let end = text.lastIndex(of: "}"),
              start <= end else { return nil }
        let slice = String(text[start...end])
        guard let data = slice.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func smuResponseLabel(_ resp: UInt32) -> String {
        switch resp {
        case 0x01: return " OK"
        case 0xFC: return " CmdRejectedBusy"
        case 0xFD: return " CmdRejectedPrereq"
        case 0xFE: return " UnknownCmd"
        case 0xFF: return " Failed"
        default: return ""
        }
    }

    private func recordStrategyResult(action: LocalizedText, detail: LocalizedText, success: Bool) {
        lastStrategyMessageText = LocalizedText(
            zh: "\(action.zh)：\(detail.zh)",
            en: "\(action.en): \(detail.en)"
        )
        lastStrategySuccess = success
        strategyLog.insert(StrategyLogEntry(timestamp: Date(), action: action, detail: detail, success: success), at: 0)
        if strategyLog.count > 30 {
            strategyLog.removeLast()
        }
    }
}
