import Foundation
import SwiftUI

// MARK: - App Language

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case zhHant = "zh-Hant"
    case en = "en"

    var id: String { rawValue }

    var nativeName: String {
        switch self {
        case .zhHant: return "繁體中文"
        case .en: return "English"
        }
    }

    var shortCode: String {
        switch self {
        case .zhHant: return "中"
        case .en: return "EN"
        }
    }

    var subtitle: String {
        switch self {
        case .zhHant: return "Traditional Chinese"
        case .en: return "英文介面"
        }
    }

    static var systemDefault: AppLanguage {
        let preferred = Locale.preferredLanguages.first?.lowercased() ?? ""
        return preferred.hasPrefix("zh") ? .zhHant : .en
    }

    func pick(_ zh: String, _ en: String) -> String {
        switch self {
        case .zhHant: return zh
        case .en: return en
        }
    }
}

private struct AppLanguageKey: EnvironmentKey {
    static let defaultValue: AppLanguage = .zhHant
}

extension EnvironmentValues {
    var appLanguage: AppLanguage {
        get { self[AppLanguageKey.self] }
        set { self[AppLanguageKey.self] = newValue }
    }
}

// MARK: - Structured Bilingual Message

struct LocalizedText: Sendable, Equatable {
    let zh: String
    let en: String

    func text(in lang: AppLanguage) -> String {
        lang.pick(zh, en)
    }
}

// MARK: - Domain Localization Helpers

enum L10n {
    static func menuBarStyleName(_ style: String, lang: AppLanguage) -> String {
        switch style {
        case "compact": return lang.pick("溫度·頻率", "Temp · Clock")
        case "tempPower": return lang.pick("溫度·功耗·頻率", "Temp · Power · Clock")
        case "full": return lang.pick("完整 (+風扇/VCN)", "Full (+Fan/VCN)")
        case "iconOnly": return lang.pick("僅圖示", "Icon Only")
        default: return lang.pick("溫度·頻率", "Temp · Clock")
        }
    }

    static func codecNote(id: String, lang: AppLanguage) -> String {
        switch id {
        case "avc1": return lang.pick("通用播放與錄影", "General playback & recording")
        case "hvc1": return lang.pick("4K HDR 主流編解碼", "Mainstream 4K HDR codec")
        case "vp09": return lang.pick("網頁串流常見格式", "Common web streaming format")
        case "av01": return lang.pick("RX 7600 VCN 4.0 支援 AV1", "RX 7600 VCN 4.0 supports AV1")
        case "apcn": return lang.pick("專業剪輯格式", "Professional editing format")
        default: return ""
        }
    }

    static func videoRole(name: String, vcnSubmits: UInt64, lang: AppLanguage) -> String {
        let lower = name.lowercased()
        if lower.contains("vtencoder") {
            return vcnSubmits > 0
                ? lang.pick("硬體編碼 (VCN)", "HW Encode (VCN)")
                : lang.pick("編碼服務 (Encoder)", "Encoder Service")
        }
        if lower.contains("vtdecoder") {
            return vcnSubmits > 0
                ? lang.pick("硬體解碼 (VCN)", "HW Decode (VCN)")
                : lang.pick("解碼服務 (Decoder)", "Decoder Service")
        }
        if lower.contains("rednavivideo") {
            return lang.pick("RedNavi 視頻擴展", "RedNavi Video Ext")
        }
        if lower.contains("mediaanalysis") {
            return lang.pick("媒體分析", "Media Analysis")
        }
        if vcnSubmits > 0 {
            return lang.pick("VCN 活躍進程", "VCN Active Process")
        }
        return lang.pick("視頻應用", "Video App")
    }

    static func kextRole(bundleID: String, lang: AppLanguage) -> String {
        if bundleID == "org.rednavi.Navi33P4" { return lang.pick("私有核心驅動", "Private Kernel") }
        if bundleID == "org.rednavi.RedNavi" { return lang.pick("上游核心驅動", "Upstream Kernel") }
        if bundleID == "org.rednavi.RedNaviFB" { return lang.pick("顯示 Framebuffer", "Framebuffer") }
        if bundleID == "org.rednavi.RedNaviAccel2" { return lang.pick("Metal 加速器", "Metal Accel") }
        if bundleID == "com.apple.kext.AMDSupport" { return lang.pick("Apple 支援框架", "Apple Support") }
        return lang.pick("相關擴展", "Extension")
    }

    static func repoLabel(path: String, fallback: String, lang: AppLanguage) -> String {
        if path.contains("arch-generic") {
            return lang.pick("上游基準 (arch-generic)", "Upstream Baseline (arch-generic)")
        }
        if path.hasSuffix("/driver") {
            return lang.pick("上游 GOP 分支 (driver)", "Upstream GOP Branch (driver)")
        }
        if path.contains("RedNavi_navi33") {
            return lang.pick("私有開發樹 (RedNavi_navi33)", "Private Dev Tree (RedNavi_navi33)")
        }
        return fallback
    }

    static func repoSummary(path: String, fallback: String, lang: AppLanguage) -> String {
        if path.contains("arch-generic") {
            return lang.pick("SMU 動態調頻 / 100Hz 安全重置", "SMU governor / 100Hz safe reset")
        }
        if path.hasSuffix("/driver") {
            return lang.pick("RX 7600 GOP + SMU33 觀測補丁", "RX 7600 GOP + SMU33 telemetry")
        }
        if path.contains("RedNavi_navi33") {
            return lang.pick("Navi33P4 / VCN 4.0 / DPM 控制", "Navi33P4 / VCN 4.0 / DPM control")
        }
        return fallback
    }

    static func capabilityNote(id: String, lang: AppLanguage) -> String {
        switch id {
        case "gpuclk": return lang.pick("硬體時間戳記查詢", "Hardware timestamp query")
        case "prt": return lang.pick("稀疏頁表映射", "Sparse page-table mapping")
        case "share": return lang.pick("跨進程 BO/Syncobj", "Cross-process BO/Syncobj")
        case "smutel": return lang.pick("即時溫度/功耗/風扇", "Live temp / power / fan")
        case "smudpm": return lang.pick("策略/頻率/PPT 控制", "Policy / clock / PPT control")
        case "disprole": return lang.pick("顯示租約權限", "Display lease privilege")
        case "dispenf": return lang.pick("核心強制權限", "Kernel-enforced privilege")
        case "shsurf": return lang.pick("IOSurface VRAM 共享", "IOSurface VRAM sharing")
        case "async": return lang.pick("非同步顯示翻頁", "Async display flips")
        case "mtypeuc": return lang.pick("非快取頁屬性", "Uncached page attributes")
        case "cchain": return lang.pick("連鎖計算命令", "Chained compute commands")
        case "sdma": return lang.pick("使用者態 SDMA 佇列", "Userspace SDMA queue")
        default: return ""
        }
    }

    static func smuDirectError(_ raw: String?, lang: AppLanguage) -> String? {
        guard let raw else { return nil }
        if lang == .zhHant { return raw }
        if raw.contains("IOServiceOpen") {
            return raw.replacingOccurrences(of: "失敗", with: "failed")
        }
        if raw.contains("RN_UC_CAPS") {
            return raw.replacingOccurrences(of: "失敗", with: "failed")
        }
        if raw.contains("RN_UC_SMU_TELEMETRY") {
            return raw.replacingOccurrences(of: "失敗", with: "failed")
        }
        if raw.contains("RN_CAP_SMU_TELEMETRY") {
            return "RN_CAP_SMU_TELEMETRY not enabled by this driver"
        }
        return raw
    }
}
