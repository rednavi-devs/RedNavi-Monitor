import Foundation
import VideoToolbox
import CoreMedia
import Darwin

/// Probes macOS VideoToolbox hardware decode/encode capabilities and discovers active
/// VTDecoder/VTEncoder / media processes cross-referenced with RedNaviUsageSubmitter VCN counts.
final class VideoMonitor {
    private var cachedCodecs: [VideoCodecCapability] = []
    private var cachedDecoderPlugins: [String] = []
    private var lastCodecScan: Date = .distantPast

    func probeCodecs(force: Bool = false) -> [VideoCodecCapability] {
        let now = Date()
        if !force && !cachedCodecs.isEmpty && now.timeIntervalSince(lastCodecScan) < 30 {
            return cachedCodecs
        }

        let hwEncoders = queryHardwareEncoders()
        let targets: [(String, CMVideoCodecType, String, String)] = [
            ("H.264 / AVC", kCMVideoCodecType_H264, "avc1", "通用播放與錄影"),
            ("HEVC / H.265", kCMVideoCodecType_HEVC, "hvc1", "4K HDR 主流編解碼"),
            ("VP9", kCMVideoCodecType_VP9, "vp09", "網頁串流常見格式"),
            ("AV1", kCMVideoCodecType_AV1, "av01", "RX 7600 VCN 4.0 支援 AV1"),
            ("Apple ProRes 422", kCMVideoCodecType_AppleProRes422, "apcn", "專業剪輯格式")
        ]

        cachedCodecs = targets.map { (name, fourcc, tag, note) in
            let hwDec = rn_vt_is_hw_decode_supported(fourcc) != 0
            let enc = hwEncoders[fourcc]
            return VideoCodecCapability(
                id: tag,
                name: name,
                fourCC: tag,
                hwDecode: hwDec,
                hwEncode: enc != nil,
                encoderName: enc,
                note: note
            )
        }
        lastCodecScan = now
        return cachedCodecs
    }

    func scanInstalledVideoPlugins() -> [String] {
        if !cachedDecoderPlugins.isEmpty { return cachedDecoderPlugins }
        let paths = [
            "/Library/Video/Plug-Ins",
            NSHomeDirectory() + "/Library/Video/Plug-Ins"
        ]
        var found: [String] = []
        let fm = FileManager.default
        for base in paths {
            if let list = try? fm.contentsOfDirectory(atPath: base) {
                for item in list where item.localizedCaseInsensitiveContains("rednavi") || item.hasSuffix(".bundle") {
                    found.append("\(base)/\(item)")
                }
            }
        }
        cachedDecoderPlugins = found.sorted()
        return cachedDecoderPlugins
    }

    func discoverVideoProcesses(gpuProcesses: [ProcessUsageEntry]) -> [VideoProcessEntry] {
        let gpuByPid = Dictionary(uniqueKeysWithValues: gpuProcesses.map { ($0.pid, $0) })
        var seen = Set<Int32>()
        var results: [VideoProcessEntry] = []

        // 1) Any RedNaviUsageSubmitter entry with VCN submissions or VT/video name
        for p in gpuProcesses {
            let lower = p.name.lowercased()
            let isVideoLike = p.vcnSubmits > 0 ||
                lower.contains("vtdecoder") ||
                lower.contains("vtencoder") ||
                lower.contains("mediaanalysis") ||
                lower.contains("quicktime") ||
                lower.contains("iina") ||
                lower.contains("vlc") ||
                lower.contains("obs") ||
                lower.contains("ffmpeg") ||
                lower.contains("avconference")
            guard isVideoLike else { continue }
            seen.insert(p.pid)
            results.append(VideoProcessEntry(
                pid: p.pid,
                name: p.name,
                role: classifyRole(name: p.name, vcnSubmits: p.vcnSubmits),
                path: processPath(pid: p.pid) ?? "--",
                gpuTimeMs: p.gpuTimeMs,
                vramBytes: p.vramBytes,
                gfxSubmits: p.gfxSubmits,
                vcnSubmits: p.vcnSubmits,
                vcnSubmitsPerSec: p.vcnPerSec,
                isActiveVideo: p.vcnPerSec > 0.05 || (p.vcnSubmits > 0 && p.gpuDeltaPct > 0.1)
            ))
        }

        // 2) Live OS VTDecoderXPCService / VTEncoderXPCService processes even without GPU submitter yet
        var pids = [pid_t](repeating: 0, count: 1024)
        let bytes = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        if bytes > 0 {
            let count = Int(bytes) / MemoryLayout<pid_t>.size
            for i in 0..<count {
                let pid = pids[i]
                guard pid > 0, !seen.contains(pid) else { continue }
                guard let path = processPath(pid: pid) else { continue }
                let lower = path.lowercased()
                if lower.contains("vtdecoderxpcservice") || lower.contains("vtencoderxpcservice") ||
                    lower.contains("rednavivideo") {
                    seen.insert(pid)
                    let name = (path as NSString).lastPathComponent
                    let gpu = gpuByPid[pid]
                    results.append(VideoProcessEntry(
                        pid: pid,
                        name: name,
                        role: classifyRole(name: name, vcnSubmits: gpu?.vcnSubmits ?? 0),
                        path: path,
                        gpuTimeMs: gpu?.gpuTimeMs ?? 0,
                        vramBytes: gpu?.vramBytes ?? 0,
                        gfxSubmits: gpu?.gfxSubmits ?? 0,
                        vcnSubmits: gpu?.vcnSubmits ?? 0,
                        vcnSubmitsPerSec: gpu?.vcnPerSec ?? 0,
                        isActiveVideo: (gpu?.vcnPerSec ?? 0) > 0.05
                    ))
                }
            }
        }

        return results.sorted {
            if $0.isActiveVideo != $1.isActiveVideo { return $0.isActiveVideo }
            if $0.vcnSubmits != $1.vcnSubmits { return $0.vcnSubmits > $1.vcnSubmits }
            return $0.pid < $1.pid
        }
    }

    private func classifyRole(name: String, vcnSubmits: UInt64) -> String {
        let lower = name.lowercased()
        if lower.contains("vtencoder") { return vcnSubmits > 0 ? "硬體編碼 (VCN)" : "編碼服務 (Encoder)" }
        if lower.contains("vtdecoder") { return vcnSubmits > 0 ? "硬體解碼 (VCN)" : "解碼服務 (Decoder)" }
        if lower.contains("rednavivideo") { return "RedNavi 視頻擴展" }
        if lower.contains("mediaanalysis") { return "媒體分析" }
        if vcnSubmits > 0 { return "VCN 活躍進程" }
        return "視頻應用"
    }

    private func processPath(pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let ret = proc_pidpath(pid, &buf, UInt32(buf.count))
        guard ret > 0 else { return nil }
        let bytes = buf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }

    private func queryHardwareEncoders() -> [CMVideoCodecType: String] {
        var out: CFArray?
        let status = VTCopyVideoEncoderList(nil, &out)
        guard status == noErr, let arr = out as? [[String: Any]] else { return [:] }
        var map: [CMVideoCodecType: String] = [:]
        for item in arr {
            let isHW = (item[kVTVideoEncoderList_IsHardwareAccelerated as String] as? Bool) ?? false
            guard isHW else { continue }
            guard let codecNum = item[kVTVideoEncoderList_CodecType as String] as? NSNumber else { continue }
            let codec = CMVideoCodecType(codecNum.uint32Value)
            let name = (item[kVTVideoEncoderList_DisplayName as String] as? String)
                ?? (item[kVTVideoEncoderList_EncoderName as String] as? String)
                ?? "Hardware Encoder"
            if map[codec] == nil {
                map[codec] = name
            }
        }
        return map
    }
}
