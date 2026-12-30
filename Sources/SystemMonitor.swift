import Foundation
import Darwin
import IOKit

/// Collects universal macOS CPU, RAM, mounted volume, and physical disk I/O telemetry
/// using native Mach, sysctl, Foundation, and IOKit APIs (no root privileges, no subprocesses).
final class SystemMonitor {
    private struct CpuTickSnapshot {
        var user: UInt32
        var system: UInt32
        var idle: UInt32
        var nice: UInt32
    }

    private struct DriveCounterSnapshot {
        var readBytes: UInt64
        var writeBytes: UInt64
        var readOps: UInt64
        var writeOps: UInt64
    }

    private var prevCpuTicks: [CpuTickSnapshot] = []
    private var prevDriveCounters: [UInt64: DriveCounterSnapshot] = [:]
    private var prevSampleDate: Date?
    private var cachedVolumes: [DiskVolumeInfo] = []
    private var lastVolumeScan: Date = .distantPast

    // Static hardware info (queried once)
    private let cpuBrand: String
    private let cpuArch: String
    private let physicalCores: Int
    private let logicalCores: Int
    private let maxFreqHz: UInt64?
    private let totalMemoryBytes: UInt64

    init() {
        self.cpuBrand = Self.sysctlString("machdep.cpu.brand_string") ?? Self.defaultCpuBrand()
        #if arch(arm64)
        self.cpuArch = "arm64"
        #elseif arch(x86_64)
        self.cpuArch = "x86_64"
        #else
        self.cpuArch = "unknown"
        #endif
        self.physicalCores = Self.sysctlInt("hw.physicalcpu") ?? ProcessInfo.processInfo.processorCount
        self.logicalCores = Self.sysctlInt("hw.logicalcpu") ?? ProcessInfo.processInfo.processorCount
        if let f = Self.sysctlUInt64("hw.cpufrequency_max"), f > 0 {
            self.maxFreqHz = f
        } else if let f = Self.sysctlUInt64("hw.cpufrequency"), f > 0 {
            self.maxFreqHz = f
        } else {
            self.maxFreqHz = nil
        }
        self.totalMemoryBytes = ProcessInfo.processInfo.physicalMemory
    }

    func collect(forceVolumeRefresh: Bool = false) -> SystemMetricsSnapshot {
        let now = Date()
        let dt: Double
        if let prev = prevSampleDate {
            dt = max(0.2, now.timeIntervalSince(prev))
        } else {
            dt = 0
        }

        let cpu = readCpuMetrics()
        let memory = readMemoryMetrics()

        if forceVolumeRefresh || cachedVolumes.isEmpty || now.timeIntervalSince(lastVolumeScan) >= 3.0 {
            cachedVolumes = readMountedVolumes()
            lastVolumeScan = now
        }

        let (drives, rBps, wBps, rIops, wIops) = readDiskDrives(dt: dt)
        prevSampleDate = now

        return SystemMetricsSnapshot(
            cpu: cpu,
            memory: memory,
            volumes: cachedVolumes,
            drives: drives,
            totalReadBytesPerSec: rBps,
            totalWriteBytesPerSec: wBps,
            totalReadIops: rIops,
            totalWriteIops: wIops
        )
    }

    // MARK: - CPU (host_processor_info + getloadavg)

    private func readCpuMetrics() -> CpuMetrics {
        var metrics = CpuMetrics()
        metrics.brand = cpuBrand
        metrics.architecture = cpuArch
        metrics.physicalCores = physicalCores
        metrics.logicalCores = logicalCores
        metrics.maxFreqHz = maxFreqHz
        metrics.uptimeSeconds = ProcessInfo.processInfo.systemUptime

        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 {
            metrics.loadAvg1 = loads[0]
            metrics.loadAvg5 = loads[1]
            metrics.loadAvg15 = loads[2]
        }

        var numCPUs: natural_t = 0
        var cpuInfoPtr: processor_info_array_t?
        var numCpuInfo: mach_msg_type_number_t = 0
        let kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &numCPUs, &cpuInfoPtr, &numCpuInfo)
        guard kr == KERN_SUCCESS, let cpuInfo = cpuInfoPtr else {
            return metrics
        }
        defer {
            let size = vm_size_t(numCpuInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), size)
        }

        let stride = Int(CPU_STATE_MAX)
        let count = Int(numCPUs)
        var current: [CpuTickSnapshot] = []
        current.reserveCapacity(count)

        for i in 0..<count {
            let base = i * stride
            let user = UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_USER)])
            let system = UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_SYSTEM)])
            let idle = UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_IDLE)])
            let nice = UInt32(bitPattern: cpuInfo[base + Int(CPU_STATE_NICE)])
            current.append(CpuTickSnapshot(user: user, system: system, idle: idle, nice: nice))
        }

        if prevCpuTicks.count == current.count && !current.isEmpty {
            var sumUser: UInt64 = 0
            var sumSys: UInt64 = 0
            var sumIdle: UInt64 = 0
            var sumNice: UInt64 = 0
            var perCore: [Double] = []
            perCore.reserveCapacity(count)

            for i in 0..<count {
                let dUser = UInt64(current[i].user &- prevCpuTicks[i].user)
                let dSys = UInt64(current[i].system &- prevCpuTicks[i].system)
                let dIdle = UInt64(current[i].idle &- prevCpuTicks[i].idle)
                let dNice = UInt64(current[i].nice &- prevCpuTicks[i].nice)
                let dTotal = dUser + dSys + dIdle + dNice

                sumUser += dUser
                sumSys += dSys
                sumIdle += dIdle
                sumNice += dNice

                if dTotal > 0 {
                    let busy = Double(dUser + dSys + dNice) / Double(dTotal) * 100.0
                    perCore.append(min(100, max(0, busy)))
                } else {
                    perCore.append(0)
                }
            }

            let grandTotal = sumUser + sumSys + sumIdle + sumNice
            if grandTotal > 0 {
                let denom = Double(grandTotal)
                metrics.userPct = Double(sumUser) / denom * 100.0
                metrics.systemPct = Double(sumSys) / denom * 100.0
                metrics.nicePct = Double(sumNice) / denom * 100.0
                metrics.idlePct = Double(sumIdle) / denom * 100.0
                metrics.totalUsagePct = min(100, max(0, metrics.userPct + metrics.systemPct + metrics.nicePct))
            }
            metrics.perCoreUsagePct = perCore
        } else {
            metrics.perCoreUsagePct = Array(repeating: 0, count: count)
        }

        prevCpuTicks = current
        return metrics
    }

    // MARK: - Memory (host_statistics64 + vm.swapusage + memory pressure)

    private func readMemoryMetrics() -> MemoryMetrics {
        var mem = MemoryMetrics()
        mem.totalBytes = totalMemoryBytes

        var pageSize: vm_size_t = 0
        host_page_size(mach_host_self(), &pageSize)
        let ps = UInt64(pageSize > 0 ? pageSize : 4096)

        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)
        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        if kr == KERN_SUCCESS {
            let internalPages = UInt64(vmStats.internal_page_count)
            let purgeablePages = UInt64(vmStats.purgeable_count)
            let appPages = internalPages > purgeablePages ? (internalPages - purgeablePages) : 0
            let wiredPages = UInt64(vmStats.wire_count)
            let compressedPages = UInt64(vmStats.compressor_page_count)
            let cachedPages = UInt64(vmStats.external_page_count) + purgeablePages
            let freePages = UInt64(vmStats.free_count)

            mem.appBytes = appPages * ps
            mem.wiredBytes = wiredPages * ps
            mem.compressedBytes = compressedPages * ps
            mem.cachedBytes = cachedPages * ps
            mem.freeBytes = freePages * ps
            let used = mem.appBytes + mem.wiredBytes + mem.compressedBytes
            mem.usedBytes = min(totalMemoryBytes, used)
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.stride
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            mem.swapTotalBytes = swap.xsu_total
            mem.swapUsedBytes = swap.xsu_used
        }

        if let level = Self.sysctlInt("kern.memorystatus_vm_pressure_level") {
            mem.pressure = MemoryPressureLevel(rawValue: level) ?? .unknown
        }

        return mem
    }

    // MARK: - Mounted Volumes (Foundation)

    private func readMountedVolumes() -> [DiskVolumeInfo] {
        let keys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeLocalizedNameKey,
            .volumeLocalizedFormatDescriptionKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeIsInternalKey,
            .volumeIsRemovableKey,
            .volumeIsReadOnlyKey,
            .volumeIsLocalKey
        ]
        guard let urls = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: keys,
            options: [.skipHiddenVolumes]
        ) else {
            return []
        }

        var list: [DiskVolumeInfo] = []
        for url in urls {
            let path = url.path
            if path.hasPrefix("/System/Volumes/") && path != "/System/Volumes/Data" {
                continue
            }
            guard let vals = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if vals.volumeIsLocal == false { continue }
            guard let totalInt = vals.volumeTotalCapacity, totalInt > 0 else { continue }
            let total = UInt64(totalInt)

            let isReadOnly = vals.volumeIsReadOnly ?? false
            let avail: UInt64
            if isReadOnly {
                var fs = statfs()
                if statfs(path, &fs) == 0 && fs.f_bsize > 0 {
                    avail = min(total, UInt64(fs.f_bfree) * UInt64(fs.f_bsize))
                } else if let plain = vals.volumeAvailableCapacity, plain >= 0 {
                    avail = min(total, UInt64(plain))
                } else {
                    avail = 0
                }
            } else if let important = vals.volumeAvailableCapacityForImportantUsage, important > 0 {
                avail = min(total, UInt64(important))
            } else if let plain = vals.volumeAvailableCapacity, plain >= 0 {
                avail = min(total, UInt64(plain))
            } else {
                avail = 0
            }
            let used = total > avail ? (total - avail) : 0
            let name = vals.volumeLocalizedName ?? vals.volumeName ?? url.lastPathComponent
            let fmt = vals.volumeLocalizedFormatDescription ?? "--"

            list.append(DiskVolumeInfo(
                name: name.isEmpty ? path : name,
                mountPath: path,
                formatName: fmt,
                totalBytes: total,
                availableBytes: avail,
                usedBytes: used,
                isInternal: vals.volumeIsInternal ?? false,
                isRemovable: vals.volumeIsRemovable ?? false,
                isReadOnly: isReadOnly
            ))
        }

        return list.sorted { a, b in
            if (a.mountPath == "/") != (b.mountPath == "/") { return a.mountPath == "/" }
            if a.isInternal != b.isInternal { return a.isInternal }
            return a.totalBytes > b.totalBytes
        }
    }

    // MARK: - Physical Disk I/O (IOBlockStorageDriver)

    private func readDiskDrives(dt: Double) -> ([DiskDriveStats], Double, Double, Double, Double) {
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else {
            return ([], 0, 0, 0, 0)
        }
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) == KERN_SUCCESS else {
            return ([], 0, 0, 0, 0)
        }
        defer { IOObjectRelease(iter) }

        var drives: [DiskDriveStats] = []
        var activeIDs = Set<UInt64>()
        var sumRBps: Double = 0
        var sumWBps: Double = 0
        var sumRIops: Double = 0
        var sumWIops: Double = 0

        while true {
            let service = IOIteratorNext(iter)
            if service == 0 { break }
            defer { IOObjectRelease(service) }

            var entryID: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(service, &entryID)
            activeIDs.insert(entryID)

            var cfProps: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(service, &cfProps, kCFAllocatorDefault, 0) == KERN_SUCCESS,
                  let props = cfProps?.takeRetainedValue() as? [String: Any],
                  let stats = props["Statistics"] as? [String: Any] else {
                continue
            }

            let readBytes = Self.uint64(stats["Bytes (Read)"])
            let writeBytes = Self.uint64(stats["Bytes (Write)"])
            let readOps = Self.uint64(stats["Operations (Read)"])
            let writeOps = Self.uint64(stats["Operations (Write)"])
            let readErrors = Self.uint64(stats["Errors (Read)"])
            let writeErrors = Self.uint64(stats["Errors (Write)"])

            var rBps: Double = 0
            var wBps: Double = 0
            var rIops: Double = 0
            var wIops: Double = 0
            if dt > 0, let prev = prevDriveCounters[entryID] {
                if readBytes >= prev.readBytes { rBps = Double(readBytes - prev.readBytes) / dt }
                if writeBytes >= prev.writeBytes { wBps = Double(writeBytes - prev.writeBytes) / dt }
                if readOps >= prev.readOps { rIops = Double(readOps - prev.readOps) / dt }
                if writeOps >= prev.writeOps { wIops = Double(writeOps - prev.writeOps) / dt }
            }
            prevDriveCounters[entryID] = DriveCounterSnapshot(
                readBytes: readBytes,
                writeBytes: writeBytes,
                readOps: readOps,
                writeOps: writeOps
            )

            // Read parent IOBlockStorageDevice metadata
            var productName = ""
            var vendorName = ""
            var mediumType = ""
            var interconnect = ""
            var location = ""
            var parent: io_registry_entry_t = 0
            if IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS {
                defer { IOObjectRelease(parent) }
                if let pDev = IORegistryEntryCreateCFProperty(parent, "Device Characteristics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                    productName = (pDev["Product Name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
                    vendorName = (pDev["Vendor Name"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
                    mediumType = (pDev["Medium Type"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
                }
                if let pProto = IORegistryEntryCreateCFProperty(parent, "Protocol Characteristics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                    interconnect = (pProto["Physical Interconnect"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
                    location = (pProto["Physical Interconnect Location"] as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
                }
            }

            // Read child IOMedia metadata (size, BSD name)
            var sizeBytes: UInt64?
            var bsdName: String?
            var child: io_registry_entry_t = 0
            if IORegistryEntryGetChildEntry(service, kIOServicePlane, &child) == KERN_SUCCESS {
                defer { IOObjectRelease(child) }
                if let sz = IORegistryEntryCreateCFProperty(child, "Size" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber {
                    let v = sz.uint64Value
                    if v > 0 { sizeBytes = v }
                }
                if let bsd = IORegistryEntryCreateCFProperty(child, "BSD Name" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
                    bsdName = bsd
                }
            }

            // Skip empty / unattached readers with no media and no I/O
            if sizeBytes == nil && readBytes == 0 && writeBytes == 0 {
                continue
            }

            let displayName: String
            if !productName.isEmpty {
                displayName = (!vendorName.isEmpty && !productName.localizedCaseInsensitiveContains(vendorName))
                    ? "\(vendorName) \(productName)"
                    : productName
            } else if let bsdName {
                displayName = bsdName
            } else {
                displayName = "Storage #\(entryID)"
            }

            sumRBps += rBps
            sumWBps += wBps
            sumRIops += rIops
            sumWIops += wIops

            drives.append(DiskDriveStats(
                entryID: entryID,
                name: displayName,
                interconnect: interconnect.isEmpty ? "--" : interconnect,
                location: location.isEmpty ? "--" : location,
                mediumType: mediumType.isEmpty ? "--" : mediumType,
                bsdName: bsdName,
                sizeBytes: sizeBytes,
                totalReadBytes: readBytes,
                totalWriteBytes: writeBytes,
                readBytesPerSec: rBps,
                writeBytesPerSec: wBps,
                readIops: rIops,
                writeIops: wIops,
                readErrors: readErrors,
                writeErrors: writeErrors
            ))
        }

        let stale = prevDriveCounters.keys.filter { !activeIDs.contains($0) }
        for id in stale { prevDriveCounters.removeValue(forKey: id) }

        drives.sort { a, b in
            let aInt = a.location.localizedCaseInsensitiveContains("Internal")
            let bInt = b.location.localizedCaseInsensitiveContains("Internal")
            if aInt != bInt { return aInt }
            return (a.sizeBytes ?? 0) > (b.sizeBytes ?? 0)
        }

        return (drives, sumRBps, sumWBps, sumRIops, sumWIops)
    }

    // MARK: - Helpers

    private static func uint64(_ any: Any?) -> UInt64 {
        if let n = any as? NSNumber { return n.uint64Value }
        if let u = any as? UInt64 { return u }
        if let i = any as? Int, i >= 0 { return UInt64(i) }
        return 0
    }

    private static func sysctlString(_ name: String) -> String? {
        var size: size_t = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        let bytes = buf.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var val: Int32 = 0
        var size = MemoryLayout<Int32>.stride
        guard sysctlbyname(name, &val, &size, nil, 0) == 0 else { return nil }
        return Int(val)
    }

    private static func sysctlUInt64(_ name: String) -> UInt64? {
        var val: UInt64 = 0
        var size = MemoryLayout<UInt64>.stride
        guard sysctlbyname(name, &val, &size, nil, 0) == 0 else { return nil }
        return val
    }

    private static func defaultCpuBrand() -> String {
        #if arch(arm64)
        return "Apple Silicon"
        #else
        return "x86_64 Processor"
        #endif
    }
}
