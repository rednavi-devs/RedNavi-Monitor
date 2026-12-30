import Foundation

// MARK: - Navigation

enum SidebarTab: String, CaseIterable, Identifiable, Sendable {
    case overview
    case system
    case drivers
    case thermals
    case strategy
    case video
    case processes

    var id: String { rawValue }

    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .overview: return lang.pick("總覽", "Overview")
        case .system: return lang.pick("系統資源", "System")
        case .drivers: return lang.pick("雙驅動對照", "Dual Drivers")
        case .thermals: return lang.pick("頻率與風扇", "Clocks & Fan")
        case .strategy: return lang.pick("策略切換", "Strategy")
        case .video: return lang.pick("視頻硬解編碼", "Video & VCN")
        case .processes: return lang.pick("進程監測", "Processes")
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.67percent"
        case .system: return "desktopcomputer"
        case .drivers: return "square.split.2x1"
        case .thermals: return "thermometer.medium"
        case .strategy: return "slider.horizontal.3"
        case .video: return "play.rectangle.on.rectangle"
        case .processes: return "list.bullet.rectangle.portrait"
        }
    }
}

// MARK: - Driver Profile Classification

enum DriverProfileKind: String, Sendable {
    case privateP4 = "private_p4"
    case upstream = "upstream"
    case unknown = "unknown"

    func displayName(_ lang: AppLanguage) -> String {
        switch self {
        case .privateP4: return lang.pick("私有驅動 (Navi33P4)", "Private (Navi33P4)")
        case .upstream: return lang.pick("上游驅動 (RedNavi)", "Upstream (RedNavi)")
        case .unknown: return lang.pick("未知 RedNavi 驅動", "Unknown RedNavi")
        }
    }

    func shortName(_ lang: AppLanguage) -> String {
        switch self {
        case .privateP4: return lang.pick("私有 P4", "Private P4")
        case .upstream: return lang.pick("上游", "Upstream")
        case .unknown: return lang.pick("未知", "Unknown")
        }
    }
}

enum TelemetrySource: String, Sendable {
    case smuDirect
    case ioregPrivate
    case ioregUpstream
    case accelStats
    case unavailable

    func label(_ lang: AppLanguage) -> String {
        switch self {
        case .smuDirect: return lang.pick("SMU 即時直讀 (UAPI 15)", "SMU Direct (UAPI 15)")
        case .ioregPrivate: return lang.pick("IORegistry (私有快照)", "IORegistry (Private Snapshot)")
        case .ioregUpstream: return lang.pick("IORegistry (上游 smu-power)", "IORegistry (Upstream smu-power)")
        case .accelStats: return "Accel2 PerformanceStatistics"
        case .unavailable: return lang.pick("未提供", "Unavailable")
        }
    }
}

struct KextInfo: Identifiable, Hashable, Sendable {
    let id: String // bundle id
    let bundleID: String
    let version: String
    let uuid: String
    let loadAddress: String
    let sizeHex: String
    let roleLabel: String
}

struct RepoBaseline: Sendable {
    let label: String
    let path: String
    let branch: String
    let commit: String
    let uapiVersion: String
    let summary: String
    let exists: Bool
}

struct CapabilityItem: Identifiable, Sendable {
    let id: String
    let name: String
    let bit: UInt32
    let enabled: Bool
    let note: String
}

struct FanCurvePoint: Identifiable, Sendable {
    let id: Int
    let tempC: Double
    let pwmPct: Double
}

struct DisplayStatus: Sendable {
    var width: Int = 0
    var height: Int = 0
    var refreshHz: Double = 0
    var pitchBytes: Int = 0
    var transport: String = "--"
    var monitorName: String = "--"
    var vrrSupported: Bool = false
    var vrrEnabled: Bool = false
    var vrrRange: String = "--"
    var fbReady: Bool = false
    var directCapable: Bool = false
    var vblIrqCount: UInt64 = 0
    var vblMode: Int = 0
    // Upstream display counters
    var upstreamBringupMode: String?
    var upstreamAbiStatus: String?
    var upstreamNativeClient: Bool?
    var upstreamTxCount: UInt64?
    var upstreamTxSkipped: UInt64?
    var upstreamTxLastCopyNs: UInt64?
    var upstreamTxCopyMode: String?
    var upstreamCacheOk: UInt64?
    var upstreamCacheZero: UInt64?
    var upstreamCacheError: UInt64?
    // Private Accel2 counters
    var accelFrames: UInt64?
    var accelPerformed: UInt64?
    var accelSubmitted: UInt64?
    var accelValidated: UInt64?
    var accelDcnFlips: UInt64?
    var accelDisplayReady: Bool?
}

struct VcnInitStatus: Sendable {
    var present: Bool = false
    var ok: Bool = false
    var ipVersion: String = "--"
    var fwVersionHex: String = "--"
    var step: Int = 0
    var pspOk: Bool = false
    var smuRc: Int = -1
    var sramOk: Bool = false
    var pgfsmStatusHex: String = "--"
    var powerBefore: Int = 0
    var powerAfter: Int = 0
    var testFenceMatched: Bool = false
    var vcpuResets: Int = 0
}

struct DriverInstanceSnapshot: Identifiable, Sendable {
    var id: UInt64 { entryID }
    let entryID: UInt64
    let kind: DriverProfileKind
    let bundleID: String
    let matchCategory: String
    let modelName: String
    let pciDebug: String
    let uapiLabel: String
    var telemetrySource: TelemetrySource
    var smuDirectAvailable: Bool = false
    var smuDirectError: String?
    var capsMask: UInt32 = 0
    var capsQueried: Bool = false

    // Telemetry state
    var validMask: UInt32 = 0
    var quarantined: Bool = false
    var ifVersionOk: Bool = false
    var smuVersionHex: String = "--"
    var driverIfVersionHex: String = "--"
    var metricsCounter: UInt32 = 0
    var throttlerMask: UInt32 = 0
    var runningFeaturesLo: UInt32 = 0
    var runningFeaturesHi: UInt32 = 0
    var upstreamStatus: String?
    var upstreamDiagnostic: String?
    var upstreamPolicyStatus: String?
    var upstreamFanStatus: String?
    var upstreamLadder: String?
    var upstreamProvisional: Bool?
    var upstreamCounterDrops: UInt32?

    // Clocks (MHz) - nil means unavailable, never fake 0
    var gfxClkMhz: Int?
    var gfxClkTargetMhz: Int?
    var gfxClkPreDsMhz: Int?
    var gfxClkPostDsMhz: Int?
    var accelGfxClkMhz: Int?
    var socClkMhz: Int?
    var uclkMhz: Int?
    var uclkPreDsMhz: Int?
    var uclkPostDsMhz: Int?
    var fclkMhz: Int?
    var vclk0Mhz: Int?
    var dclk0Mhz: Int?

    // Activity (%)
    var gfxActivityPct: Int?
    var accelUtilPct: Int?
    var uclkActivityPct: Int?
    var vcn0ActivityPct: Int?
    var vcn1ActivityPct: Int?
    var accelVcnActivityPct: Int?
    var accelSdmaActivityPct: Int?
    var completedJobsPct: Int?
    var accelVcnSubmits: UInt64?
    var accelSdmaSubmits: UInt64?
    var contextVideoCount: Int?
    var finishVideoWaitTime: UInt64?
    var swapCompleteVideoWaitTime: UInt64?

    // Power (W) & Voltages (mV)
    var socketPowerW: Int?
    var boardPowerW: Int?
    var accelTotalPowerW: Int?
    var vddGfxMv: Int?
    var vddSocMv: Int?
    var vmempMv: Int?

    // Temperatures (°C)
    var tempEdgeC: Int?
    var tempHotspotC: Int?
    var tempMemC: Int?
    var tempVrGfxC: Int?
    var tempVrSocC: Int?
    var tempVrMem0C: Int?
    var tempVrMem1C: Int?
    var tempIntakeC: Int?
    var accelTempC: Int?

    // Fan & PCIe
    var fanRpm: Int?
    var fanPwmPct: Int?
    var pcieRate: Int?
    var pcieWidth: Int?

    // VRAM & GART
    var vramTotalBytes: UInt64?
    var vramUsedBytes: UInt64?
    var vramFreeBytes: UInt64?
    var gartSizeBytes: UInt64?
    var gartUsedBytes: UInt64?
    var gartFreeBytes: UInt64?
    var surfaceCount: Int?
    var textureCount: Int?
    var recoveryCount: Int?
    var boCount: Int?
    var boBudgetMiB: Int?
    var devPoolFreeMiB: Int?
    var vmClientsActive: Int?
    var vmMappedPages: UInt64?

    // PPTable / Thermal & Fan baselines
    var ppTableValid: Bool = false
    var ppPptLimitAcW: Int?
    var ppSwShutdownC: Int?
    var ppHwCtfLimitC: Int?
    var ppTempLimitEdgeC: Int?
    var ppTempLimitHotspotC: Int?
    var ppTempLimitMemC: Int?
    var ppFanStopHotspotC: Int?
    var ppFanStartHotspotC: Int?
    var ppFanTargetHotspotC: Int?
    var ppFanPwmMin: Int?
    var ppFanMaxRpm: Int?
    var ppAcousticTargetRpm: Int?
    var ppAcousticLimitRpm: Int?
    var ppFanZeroRpmEnabled: Bool?

    // OverDrive fan curve (read-only)
    var odValid: Bool = false
    var odFanMode: Int?
    var odFanZeroRpmEnabled: Bool?
    var odFanZeroRpmStopTempC: Int?
    var odFanTargetTempC: Int?
    var odMaxOpTempC: Int?
    var odFanCurve: [FanCurvePoint] = []

    // DPM ranges & Governor state
    var dpmValid: Bool = false
    var dpmGfxMinMhz: Int?
    var dpmGfxMaxMhz: Int?
    var dpmSocMinMhz: Int?
    var dpmSocMaxMhz: Int?
    var dpmUclkMinMhz: Int?
    var dpmUclkMaxMhz: Int?
    var dpmFclkMinMhz: Int?
    var dpmFclkMaxMhz: Int?
    var activeSoftMinMhz: Int?
    var activeSoftMaxMhz: Int?
    var govEnabled: Bool = false
    var govTier: Int?
    var govFloorMhz: Int?
    var govCeilMhz: Int?
    var govBusyPct: Int?
    var govSmoothBusyPct: Int?
    var govTargetMhz: Int?
    var govTransitions: Int?
    var govSmuErrors: Int?
    var upstreamPolicyMode: Int?
    var upstreamPolicyBand: Int?
    var upstreamRequestedMaxMhz: Int?
    var upstreamDisplayPriority: Bool?
    var upstreamBackgroundYields: UInt64?

    // Display & VCN init
    var display = DisplayStatus()
    var vcnInit = VcnInitStatus()

    var canControlStrategy: Bool {
        kind == .privateP4 && smuDirectAvailable && (capsMask & (1 << 4)) != 0 && !quarantined
    }

    // On Navi 33 CurrClock[GFX] may stay at 1200 MHz across multiple DPM
    // levels. Prefer the measured clock including deep sleep. Never show
    // the requested target as a measurement, or clamp averages to SoftMax.
    var effectiveGfxMhz: Int? {
        guard kind == .privateP4 else { return gfxClkMhz ?? gfxClkPostDsMhz }
        func valid(_ value: Int?) -> Int? {
            guard let value, (1...6000).contains(value) else { return nil }
            return value
        }
        // The private registry snapshot is from boot. Accel2's cache keeps
        // updating with the governor even when direct telemetry is unavailable.
        if telemetrySource != .smuDirect, let live = valid(accelGfxClkMhz) { return live }
        return valid(gfxClkPostDsMhz) ?? valid(gfxClkPreDsMhz) ?? valid(accelGfxClkMhz) ?? valid(gfxClkMhz)
    }
    var effectiveUclkMhz: Int? { uclkMhz ?? uclkPostDsMhz }
    var effectiveUtilPct: Int? { accelUtilPct ?? gfxActivityPct }
    var effectiveHotspotC: Int? { tempHotspotC ?? accelTempC ?? tempEdgeC }
    var effectivePowerW: Int? { boardPowerW ?? socketPowerW ?? accelTotalPowerW }
    var effectiveVcnPct: Int? {
        if let v0 = vcn0ActivityPct, let v1 = vcn1ActivityPct { return max(v0, v1) }
        return vcn0ActivityPct ?? accelVcnActivityPct
    }

    var validPptRange: ClosedRange<Int> {
        let baseRaw = ppPptLimitAcW ?? 145
        let base = (baseRaw >= 80 && baseRaw <= 250) ? baseRaw : 165
        let minW = max(50, base / 2)
        let maxW = min(220, (base * 115) / 100)
        return minW...max(minW, maxW)
    }

    var capabilityList: [CapabilityItem] {
        [
            CapabilityItem(id: "gpuclk", name: "GPU Clock", bit: 1 << 0, enabled: (capsMask & (1 << 0)) != 0, note: "硬體時間戳記查詢"),
            CapabilityItem(id: "prt", name: "PRT", bit: 1 << 1, enabled: (capsMask & (1 << 1)) != 0, note: "稀疏頁表映射"),
            CapabilityItem(id: "share", name: "Share", bit: 1 << 2, enabled: (capsMask & (1 << 2)) != 0, note: "跨進程 BO/Syncobj"),
            CapabilityItem(id: "smutel", name: "SMU Telemetry", bit: 1 << 3, enabled: (capsMask & (1 << 3)) != 0, note: "即時溫度/功耗/風扇"),
            CapabilityItem(id: "smudpm", name: "SMU DPM Set", bit: 1 << 4, enabled: (capsMask & (1 << 4)) != 0, note: "策略/頻率/PPT 控制"),
            CapabilityItem(id: "disprole", name: "Display Role", bit: 1 << 5, enabled: (capsMask & (1 << 5)) != 0, note: "顯示租約權限"),
            CapabilityItem(id: "dispenf", name: "Role Enforced", bit: 1 << 6, enabled: (capsMask & (1 << 6)) != 0, note: "核心強制權限"),
            CapabilityItem(id: "shsurf", name: "Shared Surface", bit: 1 << 7, enabled: (capsMask & (1 << 7)) != 0, note: "IOSurface VRAM 共享"),
            CapabilityItem(id: "async", name: "DCN Async", bit: 1 << 8, enabled: (capsMask & (1 << 8)) != 0, note: "非同步顯示翻頁"),
            CapabilityItem(id: "mtypeuc", name: "VA MTYPE UC", bit: 1 << 9, enabled: (capsMask & (1 << 9)) != 0, note: "非快取頁屬性"),
            CapabilityItem(id: "cchain", name: "Compute Chain", bit: 1 << 10, enabled: (capsMask & (1 << 10)) != 0, note: "連鎖計算命令"),
            CapabilityItem(id: "sdma", name: "SDMA", bit: 1 << 11, enabled: (capsMask & (1 << 11)) != 0, note: "使用者態 SDMA 佇列")
        ]
    }
}

// MARK: - Rolling History

struct HistorySample: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let gfxClkMhz: Double
    let softMaxMhz: Double
    let softMinMhz: Double
    let uclkMhz: Double
    let fclkMhz: Double
    let socClkMhz: Double
    let vclk0Mhz: Double
    let dclk0Mhz: Double
    let tempEdgeC: Double
    let tempHotspotC: Double
    let tempMemC: Double
    let fanRpm: Double
    let fanPwmPct: Double
    let powerW: Double
    let gpuUtilPct: Double
    let vcnUtilPct: Double
    let vcnSubmitsPerSec: Double
}

// MARK: - Strategy Presets

enum StrategyPreset: String, CaseIterable, Identifiable, Sendable {
    case silent = "silent"
    case balanced = "balanced"
    case performance = "performance"

    var id: String { rawValue }

    func title(_ lang: AppLanguage) -> String {
        switch self {
        case .silent: return lang.pick("靜音模式", "Silent")
        case .balanced: return lang.pick("平衡動態", "Balanced")
        case .performance: return lang.pick("高性能模式", "Performance")
        }
    }

    func shortTitle(_ lang: AppLanguage) -> String {
        switch self {
        case .silent: return lang.pick("靜音", "Silent")
        case .balanced: return lang.pick("平衡", "Balanced")
        case .performance: return lang.pick("高性能", "Perf")
        }
    }

    func subtitle(_ lang: AppLanguage) -> String {
        switch self {
        case .silent: return lang.pick("日常省電 · 限制頻率至 1500 MHz 與低 PPT", "Daily quiet · caps clock at 1500 MHz and lower PPT")
        case .balanced: return lang.pick("日常甜區 · 20 ms 動態調頻至 2100 MHz", "Daily sweet spot · dynamic governor up to 2100 MHz")
        case .performance: return lang.pick("高負載解鎖 · 最高頻率且維持原廠 AC PPT", "Full boost · max clock with factory AC PPT")
        }
    }

    var symbol: String {
        switch self {
        case .silent: return "leaf.fill"
        case .balanced: return "scalemass.fill"
        case .performance: return "bolt.fill"
        }
    }

    struct ResolvedParams: Sendable {
        let mode: String // "gov-on" or "gfx-range"
        let minMhz: Int
        let maxMhz: Int
        let pptW: Int
        let summaryZh: String
        let summaryEn: String

        func summary(_ lang: AppLanguage) -> String {
            lang.pick(summaryZh, summaryEn)
        }
    }

    func resolve(hwMin: Int, hwMax: Int, pptDefault: Int, pptRange: ClosedRange<Int>, useFixed: Bool) -> ResolvedParams {
        let clampedLo = max(200, min(hwMin, hwMax))
        let clampedHi = max(clampedLo, min(3200, hwMax))
        switch self {
        case .silent:
            let cap = min(clampedHi, max(clampedLo + 200, 1500))
            let fixedCap = min(clampedHi, max(clampedLo + 200, 1350))
            let quietPpt = max(pptRange.lowerBound, min(pptRange.upperBound, Int((Double(pptDefault) * 0.65).rounded())))
            if useFixed {
                return ResolvedParams(
                    mode: "gfx-range",
                    minMhz: clampedLo,
                    maxMhz: fixedCap,
                    pptW: quietPpt,
                    summaryZh: "固定 \(clampedLo)–\(fixedCap) MHz · PPT \(quietPpt) W",
                    summaryEn: "Fixed \(clampedLo)–\(fixedCap) MHz · PPT \(quietPpt) W"
                )
            } else {
                let floor = max(clampedLo, min(300, cap))
                return ResolvedParams(
                    mode: "gov-on",
                    minMhz: floor,
                    maxMhz: cap,
                    pptW: quietPpt,
                    summaryZh: "動態 \(floor)–\(cap) MHz · \(quietPpt)W",
                    summaryEn: "Dyn \(floor)–\(cap) MHz · \(quietPpt)W"
                )
            }
        case .balanced:
            let floor = max(clampedLo, min(300, clampedHi))
            let balCap = min(clampedHi, max(floor, 2100))
            let stdPpt = max(pptRange.lowerBound, min(pptRange.upperBound, pptDefault))
            return ResolvedParams(
                mode: "gov-on",
                minMhz: floor,
                maxMhz: balCap,
                pptW: stdPpt,
                summaryZh: "動態 \(floor)–\(balCap) MHz · \(stdPpt)W",
                summaryEn: "Dyn \(floor)–\(balCap) MHz · \(stdPpt)W"
            )
        case .performance:
            let perfFloor = max(clampedLo, min(clampedHi, Int((Double(clampedHi) * 0.66).rounded())))
            let perfDynFloor = max(clampedLo, min(clampedHi, 1000))
            let safePpt = max(pptRange.lowerBound, min(pptRange.upperBound, pptDefault))
            if useFixed {
                return ResolvedParams(
                    mode: "gfx-range",
                    minMhz: perfFloor,
                    maxMhz: clampedHi,
                    pptW: safePpt,
                    summaryZh: "鎖定 \(perfFloor)–\(clampedHi) MHz · \(safePpt)W",
                    summaryEn: "Locked \(perfFloor)–\(clampedHi) MHz · \(safePpt)W"
                )
            } else {
                return ResolvedParams(
                    mode: "gov-on",
                    minMhz: perfDynFloor,
                    maxMhz: clampedHi,
                    pptW: safePpt,
                    summaryZh: "動態 \(perfDynFloor)–\(clampedHi) MHz · \(safePpt)W",
                    summaryEn: "Dyn \(perfDynFloor)–\(clampedHi) MHz · \(safePpt)W"
                )
            }
        }
    }
}

struct StrategyLogEntry: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let action: LocalizedText
    let detail: LocalizedText
    let success: Bool
}

// MARK: - Video Codec & Processes

struct VideoCodecCapability: Identifiable, Sendable {
    let id: String
    let name: String
    let fourCC: String
    let hwDecode: Bool
    let hwEncode: Bool
    let encoderName: String?
    let note: String
}

struct VideoEventEntry: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let message: LocalizedText
    let isActive: Bool
}

struct VideoProcessEntry: Identifiable, Sendable {
    var id: Int32 { pid }
    let pid: Int32
    let name: String
    let role: String
    let path: String
    let gpuTimeMs: Double
    let vramBytes: UInt64
    let gfxSubmits: UInt64
    let vcnSubmits: UInt64
    let vcnSubmitsPerSec: Double
    let isActiveVideo: Bool
}

struct ProcessUsageEntry: Identifiable, Sendable {
    var id: Int32 { pid }
    let pid: Int32
    let name: String
    let creator: String
    let gpuTimeMs: Double
    let gpuDeltaPct: Double
    let lastSubmittedAbs: UInt64
    let vramBytes: UInt64
    let gfxSubmits: UInt64
    let vcnSubmits: UInt64
    let sdmaSubmits: UInt64
    let vcnPerSec: Double
}

// MARK: - General System Monitoring (CPU / RAM / Disk)

enum MemoryPressureLevel: Int, Sendable {
    case normal = 1
    case warning = 2
    case critical = 4
    case unknown = 0

    func label(_ lang: AppLanguage) -> String {
        switch self {
        case .normal: return lang.pick("正常", "Normal")
        case .warning: return lang.pick("偏高", "Warning")
        case .critical: return lang.pick("緊急", "Critical")
        case .unknown: return lang.pick("未知", "Unknown")
        }
    }
}

struct CpuMetrics: Sendable {
    var brand: String = "--"
    var architecture: String = "--"
    var physicalCores: Int = 0
    var logicalCores: Int = 0
    var maxFreqHz: UInt64?
    var totalUsagePct: Double = 0
    var userPct: Double = 0
    var systemPct: Double = 0
    var nicePct: Double = 0
    var idlePct: Double = 100
    var perCoreUsagePct: [Double] = []
    var loadAvg1: Double = 0
    var loadAvg5: Double = 0
    var loadAvg15: Double = 0
    var uptimeSeconds: TimeInterval = 0
}

struct MemoryMetrics: Sendable {
    var totalBytes: UInt64 = 0
    var usedBytes: UInt64 = 0
    var appBytes: UInt64 = 0
    var wiredBytes: UInt64 = 0
    var compressedBytes: UInt64 = 0
    var cachedBytes: UInt64 = 0
    var freeBytes: UInt64 = 0
    var swapTotalBytes: UInt64 = 0
    var swapUsedBytes: UInt64 = 0
    var pressure: MemoryPressureLevel = .unknown

    var usagePct: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100, max(0, (Double(usedBytes) / Double(totalBytes)) * 100.0))
    }
}

struct DiskVolumeInfo: Identifiable, Sendable {
    var id: String { mountPath }
    let name: String
    let mountPath: String
    let formatName: String
    let totalBytes: UInt64
    let availableBytes: UInt64
    let usedBytes: UInt64
    let isInternal: Bool
    let isRemovable: Bool
    let isReadOnly: Bool

    var usagePct: Double {
        guard totalBytes > 0 else { return 0 }
        return min(100, max(0, (Double(usedBytes) / Double(totalBytes)) * 100.0))
    }
}

struct DiskDriveStats: Identifiable, Sendable {
    var id: UInt64 { entryID }
    let entryID: UInt64
    let name: String
    let interconnect: String
    let location: String
    let mediumType: String
    let bsdName: String?
    let sizeBytes: UInt64?
    let totalReadBytes: UInt64
    let totalWriteBytes: UInt64
    let readBytesPerSec: Double
    let writeBytesPerSec: Double
    let readIops: Double
    let writeIops: Double
    let readErrors: UInt64
    let writeErrors: UInt64
}

struct SystemMetricsSnapshot: Sendable {
    var cpu = CpuMetrics()
    var memory = MemoryMetrics()
    var volumes: [DiskVolumeInfo] = []
    var drives: [DiskDriveStats] = []
    var totalReadBytesPerSec: Double = 0
    var totalWriteBytesPerSec: Double = 0
    var totalReadIops: Double = 0
    var totalWriteIops: Double = 0

    var primaryVolume: DiskVolumeInfo? {
        volumes.first(where: { $0.mountPath == "/" || $0.mountPath == "/System/Volumes/Data" }) ?? volumes.first
    }
}

struct SystemHistorySample: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let cpuTotalPct: Double
    let cpuUserPct: Double
    let cpuSystemPct: Double
    let memUsedPct: Double
    let diskReadMBs: Double
    let diskWriteMBs: Double
}

// MARK: - Desktop Widget Configuration

enum DesktopWidgetSize: String, CaseIterable, Identifiable, Sendable {
    case compact
    case small
    case medium

    var id: String { rawValue }

    func label(_ lang: AppLanguage) -> String {
        switch self {
        case .compact: return lang.pick("精簡橫條", "Compact")
        case .small: return lang.pick("小卡片", "Small")
        case .medium: return lang.pick("中卡片", "Medium")
        }
    }

    func shortLabel(_ lang: AppLanguage) -> String {
        switch self {
        case .compact: return lang.pick("橫條", "Bar")
        case .small: return lang.pick("小", "Small")
        case .medium: return lang.pick("中", "Medium")
        }
    }

    var dimensions: CGSize {
        switch self {
        case .compact: return CGSize(width: 400, height: 56)
        case .small: return CGSize(width: 244, height: 238)
        case .medium: return CGSize(width: 432, height: 214)
        }
    }
}

enum DesktopWidgetPlacement: String, CaseIterable, Identifiable, Sendable {
    case desktop
    case floating

    var id: String { rawValue }

    func label(_ lang: AppLanguage) -> String {
        switch self {
        case .desktop: return lang.pick("貼在桌面層", "Desktop Layer")
        case .floating: return lang.pick("永遠置頂", "Always on Top")
        }
    }
}
