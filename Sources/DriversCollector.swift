import Foundation
import IOKit

/// Collects live state from ALL RedNaviProbe / RedNaviAccel2 / RedNaviUsageSubmitter nodes
/// simultaneously, supporting both Private (org.rednavi.Navi33P4, UAPI 15) and Upstream
/// (org.rednavi.RedNavi, UAPI 11 / arch-generic) schemas side-by-side.
final class DriversCollector {
    private var telHandles: [UInt64: OpaquePointer] = [:]
    private var lastKextRefresh: Date = .distantPast
    private var cachedKexts: [KextInfo] = []
    private var cachedRepos: [RepoBaseline] = []
    private var cachedBundles: [String] = []
    private var lastBundleRefresh: Date = .distantPast
    private var lastTableRefreshAt: [UInt64: Date] = [:]

    deinit {
        for (_, handle) in telHandles {
            rn_tel_close(handle)
        }
        telHandles.removeAll()
    }

    struct CollectionResult: Sendable {
        var instances: [DriverInstanceSnapshot]
        var processes: [ProcessUsageEntry]
        var kexts: [KextInfo]
        var repos: [RepoBaseline]
        var gpuBundles: [String]
    }

    func collect(forceMetadataRefresh: Bool = false) -> CollectionResult {
        let now = Date()
        if forceMetadataRefresh || cachedKexts.isEmpty || now.timeIntervalSince(lastKextRefresh) > 10 {
            cachedKexts = fetchLoadedKexts()
            lastKextRefresh = now
        }
        if forceMetadataRefresh || cachedRepos.isEmpty {
            cachedRepos = scanWorkspaceRepos()
        }
        if forceMetadataRefresh || cachedBundles.isEmpty || now.timeIntervalSince(lastBundleRefresh) > 30 {
            cachedBundles = scanGpuBundles()
            lastBundleRefresh = now
        }

        let accelList = readRegistryNodes(matchingClass: "RedNaviAccel2")
        let probeList = readRegistryNodes(matchingClass: "RedNaviProbe")
        let usageList = readRegistryNodes(matchingClass: "RedNaviUsageSubmitter")

        var activeIDs = Set<UInt64>()
        var snapshots: [DriverInstanceSnapshot] = []

        for (index, probe) in probeList.enumerated() {
            let entryID = probe.entryID
            activeIDs.insert(entryID)
            let props = probe.properties

            let bundleID = stringValue(props["CFBundleIdentifier"]) ?? "unknown"
            let matchCat = stringValue(props["IOMatchCategory"]) ?? "--"
            let kind: DriverProfileKind
            if bundleID.contains("Navi33P4") || matchCat.contains("P4") {
                kind = .privateP4
            } else if bundleID == "org.rednavi.RedNavi" || props["smu-power-status"] != nil || props["ladder33"] != nil {
                kind = .upstream
            } else {
                kind = .unknown
            }

            let asicDict = props["asic"] as? [String: Any]
            let modelName = stringValue(asicDict?["model"]) ?? "AMD Radeon (RedNavi)"
            let pciDebug = readParentPciDebug(entryID: entryID) ?? "3:0:0"

            var snap = DriverInstanceSnapshot(
                entryID: entryID,
                kind: kind,
                bundleID: bundleID,
                matchCategory: matchCat,
                modelName: modelName,
                pciDebug: pciDebug,
                uapiLabel: kind == .privateP4 ? "UAPI 15" : (kind == .upstream ? "UAPI 11" : "Unknown"),
                telemetrySource: .unavailable
            )

            // Match paired RedNaviAccel2 (same count/index or single GPU fallback).
            let accelProps: [String: Any]? = index < accelList.count ? accelList[index].properties : accelList.first?.properties

            // Populate IORegistry baseline (always available without opening user client).
            populateDisplay(from: props, accel: accelProps, into: &snap)
            populateVcnInit(from: props, into: &snap)
            populateMemoryAndVm(from: props, into: &snap)
            if let accelProps {
                populateAccelStats(from: accelProps, into: &snap)
            }

            // Populate profile-specific IORegistry telemetry.
            if kind == .upstream {
                populateUpstreamRegistry(from: props, into: &snap)
            } else {
                populatePrivateRegistry(from: props, into: &snap)
            }

            // Try direct live RN_UC_SMU_TELEMETRY over RN_UC_TYPE_CONTROL (0 VMID, read-only).
            tryQueryDirectSmu(entryID: entryID, now: now, into: &snap)

            snapshots.append(snap)
        }

        // Close stale handles if any probe disappeared.
        let staleIDs = telHandles.keys.filter { !activeIDs.contains($0) }
        for id in staleIDs {
            if let h = telHandles.removeValue(forKey: id) {
                rn_tel_close(h)
            }
            lastTableRefreshAt.removeValue(forKey: id)
        }

        let processes = parseUsageSubmitters(usageList)
        return CollectionResult(
            instances: snapshots,
            processes: processes,
            kexts: cachedKexts,
            repos: cachedRepos,
            gpuBundles: cachedBundles
        )
    }

    // MARK: - Direct SMU IOKit Bridge

    private func tryQueryDirectSmu(entryID: UInt64, now: Date, into snap: inout DriverInstanceSnapshot) {
        var handle = telHandles[entryID]
        if handle == nil {
            var kr: Int32 = 0
            if let opened = rn_tel_open(entryID, &kr) {
                telHandles[entryID] = opened
                handle = opened
            } else {
                snap.smuDirectAvailable = false
                snap.smuDirectError = String(format: "IOServiceOpen 失敗 (0x%08x)", UInt32(bitPattern: kr))
                return
            }
        }
        guard let h = handle else { return }

        var caps = rn_uc_caps()
        let capsKr = rn_tel_caps(h, &caps)
        if capsKr == 0 {
            snap.capsMask = caps.caps
            snap.capsQueried = true
        } else {
            // Reopen once on next tick if invalidated.
            rn_tel_close(h)
            telHandles.removeValue(forKey: entryID)
            snap.smuDirectAvailable = false
            snap.smuDirectError = String(format: "RN_UC_CAPS 失敗 (0x%08x)", UInt32(bitPattern: capsKr))
            return
        }

        guard (caps.caps & RN_CAP_SMU_TELEMETRY) != 0 else {
            snap.smuDirectAvailable = false
            snap.smuDirectError = "此驅動未啟用 RN_CAP_SMU_TELEMETRY"
            return
        }

        // Refresh static PPTable/ODTable infrequently (first time or every 60s).
        let needTableRefresh: UInt32
        if let last = lastTableRefreshAt[entryID], now.timeIntervalSince(last) < 60 {
            needTableRefresh = 0
        } else {
            needTableRefresh = 1
        }

        var tel = rn_uc_smu_telemetry()
        let telKr = rn_tel_smu_read(h, needTableRefresh, &tel)
        if telKr != 0 {
            snap.validMask = tel.valid_mask
            snap.quarantined = (tel.valid_mask & RN_SMU_TEL_QUARANTINED) != 0
            snap.smuDirectAvailable = false
            snap.smuDirectError = String(format: "RN_UC_SMU_TELEMETRY 失敗 (0x%08x)", UInt32(bitPattern: telKr))
            return
        }

        if needTableRefresh == 1 {
            lastTableRefreshAt[entryID] = now
        }

        snap.smuDirectAvailable = true
        snap.smuDirectError = nil
        if (tel.valid_mask & RN_SMU_TEL_METRICS) != 0 {
            snap.telemetrySource = .smuDirect
        }
        snap.validMask = tel.valid_mask
        snap.quarantined = (tel.valid_mask & RN_SMU_TEL_QUARANTINED) != 0
        snap.ifVersionOk = (tel.valid_mask & RN_SMU_TEL_IF_VER_OK) != 0
        snap.smuVersionHex = String(format: "0x%06x", tel.smu_version)
        snap.driverIfVersionHex = String(format: "0x%02x", tel.driver_if_version)
        snap.metricsCounter = tel.metrics_counter
        snap.throttlerMask = tel.throttler_mask
        snap.runningFeaturesLo = tel.running_features_lo
        snap.runningFeaturesHi = tel.running_features_hi

        if (tel.valid_mask & RN_SMU_TEL_METRICS) != 0 {
            snap.gfxClkMhz = Int(tel.curr_gfxclk_mhz)
            snap.gfxClkTargetMhz = Int(tel.avg_gfxclk_target_mhz)
            snap.gfxClkPreDsMhz = Int(tel.avg_gfxclk_pre_ds_mhz)
            snap.gfxClkPostDsMhz = Int(tel.avg_gfxclk_post_ds_mhz)
            snap.socClkMhz = Int(tel.curr_socclk_mhz)
            snap.uclkMhz = Int(tel.curr_uclk_mhz)
            snap.uclkPreDsMhz = Int(tel.avg_uclk_pre_ds_mhz)
            snap.uclkPostDsMhz = Int(tel.avg_uclk_post_ds_mhz)
            snap.fclkMhz = Int(tel.curr_fclk_mhz)
            snap.vclk0Mhz = Int(tel.curr_vclk0_mhz)
            snap.dclk0Mhz = Int(tel.curr_dclk0_mhz)

            snap.gfxActivityPct = clampPct(Int(tel.gfx_activity_pct))
            snap.uclkActivityPct = clampPct(Int(tel.uclk_activity_pct))
            snap.vcn0ActivityPct = clampPct(Int(tel.vcn0_activity_pct))
            snap.vcn1ActivityPct = clampPct(Int(tel.vcn1_activity_pct))

            snap.socketPowerW = validRange(Int(tel.avg_socket_power_w), 0...1000)
            snap.boardPowerW = validRange(Int(tel.avg_board_power_w), 0...1000)
            snap.vddGfxMv = validRange(Int(tel.avg_vddgfx_mv), 1...2500)
            snap.vddSocMv = validRange(Int(tel.avg_vddsoc_mv), 1...2500)
            snap.vmempMv = validRange(Int(tel.avg_vmemp_mv), 1...2500)

            snap.tempEdgeC = validRange(Int(tel.temp_edge_c), 1...160)
            snap.tempHotspotC = validRange(Int(tel.temp_hotspot_c), 1...160)
            snap.tempMemC = validRange(Int(tel.temp_mem_c), 1...160)
            snap.tempVrGfxC = validRange(Int(tel.temp_vrgfx_c), 1...160)
            snap.tempVrSocC = validRange(Int(tel.temp_vrsoc_c), 1...160)
            snap.tempVrMem0C = validRange(Int(tel.temp_vrmem0_c), 1...160)
            snap.tempVrMem1C = validRange(Int(tel.temp_vrmem1_c), 1...160)
            snap.tempIntakeC = validRange(Int(tel.temp_fan_intake_c), 1...120)

            snap.fanRpm = validRange(Int(tel.avg_fan_rpm), 0...20000)
            snap.fanPwmPct = clampPct(Int(tel.avg_fan_pwm_pct))
            snap.pcieRate = validRange(Int(tel.pcie_rate), 1...6)
            snap.pcieWidth = validRange(Int(tel.pcie_width), 1...16)
        }

        if (tel.valid_mask & RN_SMU_TEL_PPTABLE) != 0 {
            snap.ppTableValid = true
            snap.ppPptLimitAcW = validRange(Int(tel.pp_ppt_limit_ac_w), 1...1000)
            snap.ppSwShutdownC = validRange(Int(tel.pp_sw_shutdown_temp_c), 50...150)
            snap.ppHwCtfLimitC = validRange(Int(tel.pp_hw_ctf_limit_c), 50...150)
            snap.ppTempLimitEdgeC = validRange(Int(tel.pp_temp_limit_edge_c), 50...150)
            snap.ppTempLimitHotspotC = validRange(Int(tel.pp_temp_limit_hotspot_c), 50...150)
            snap.ppTempLimitMemC = validRange(Int(tel.pp_temp_limit_mem_c), 50...150)
            snap.ppFanStopHotspotC = validRange(Int(tel.pp_fan_stop_temp_hotspot_c), 0...120)
            snap.ppFanStartHotspotC = validRange(Int(tel.pp_fan_start_temp_hotspot_c), 0...120)
            snap.ppFanTargetHotspotC = validRange(Int(tel.pp_fan_target_temp_hotspot_c), 0...120)
            snap.ppFanPwmMin = clampPct(Int(tel.pp_fan_pwm_min))
            snap.ppFanMaxRpm = validRange(Int(tel.pp_fan_max_rpm), 100...20000)
            snap.ppAcousticTargetRpm = validRange(Int(tel.pp_acoustic_target_rpm), 0...20000)
            snap.ppAcousticLimitRpm = validRange(Int(tel.pp_acoustic_limit_rpm), 0...20000)
            snap.ppFanZeroRpmEnabled = tel.pp_fan_zero_rpm_en != 0
        }

        if (tel.valid_mask & RN_SMU_TEL_OVERDRIVE) != 0 {
            snap.odValid = true
            snap.odFanMode = Int(tel.od_fan_mode)
            snap.odFanZeroRpmEnabled = tel.od_fan_zero_rpm_en != 0
            snap.odFanZeroRpmStopTempC = Int(tel.od_fan_zero_rpm_stop_temp_c)
            snap.odFanTargetTempC = Int(tel.od_fan_target_temp_c)
            snap.odMaxOpTempC = Int(tel.od_max_op_temp_c)

            var curve: [FanCurvePoint] = []
            withUnsafePointer(to: tel.od_fan_temp_points) { tPtr in
                withUnsafePointer(to: tel.od_fan_pwm_points) { pPtr in
                    tPtr.withMemoryRebound(to: UInt8.self, capacity: 6) { temps in
                        pPtr.withMemoryRebound(to: UInt8.self, capacity: 6) { pwms in
                            for i in 0..<6 {
                                let t = Int(temps[i])
                                let p = Int(pwms[i])
                                if t > 0 && t <= 125 && p <= 100 {
                                    curve.append(FanCurvePoint(id: i, tempC: Double(t), pwmPct: Double(p)))
                                }
                            }
                        }
                    }
                }
            }
            if !curve.isEmpty {
                snap.odFanCurve = curve.sorted { $0.tempC < $1.tempC }
            }
        }

        if (tel.valid_mask & RN_SMU_TEL_DPM) != 0 {
            snap.dpmValid = true
            snap.dpmGfxMinMhz = Int(tel.dpm_gfx_min_mhz)
            snap.dpmGfxMaxMhz = Int(tel.dpm_gfx_max_mhz)
            snap.dpmSocMinMhz = Int(tel.dpm_soc_min_mhz)
            snap.dpmSocMaxMhz = Int(tel.dpm_soc_max_mhz)
            snap.dpmUclkMinMhz = Int(tel.dpm_uclk_min_mhz)
            snap.dpmUclkMaxMhz = Int(tel.dpm_uclk_max_mhz)
            snap.dpmFclkMinMhz = Int(tel.dpm_fclk_min_mhz)
            snap.dpmFclkMaxMhz = Int(tel.dpm_fclk_max_mhz)
            snap.activeSoftMinMhz = Int(tel.active_gfxclk_soft_min_mhz)
            snap.activeSoftMaxMhz = Int(tel.active_gfxclk_soft_max_mhz)
            snap.govEnabled = tel.gov_enabled != 0
            snap.govTier = Int(tel.gov_tier)
            snap.govBusyPct = clampPct(Int(tel.gov_busy_pct))
            snap.govTargetMhz = Int(tel.gov_target_mhz)
            snap.govTransitions = Int(tel.gov_transitions)
        }
    }

    // MARK: - Private IORegistry Fallback

    private func populatePrivateRegistry(from props: [String: Any], into snap: inout DriverInstanceSnapshot) {
        if let m = props["navi33-smu-metrics"] as? [String: Any] {
            if snap.telemetrySource == .unavailable {
                snap.telemetrySource = .ioregPrivate
            }
            if let v = intValue(m["smu_version"]) { snap.smuVersionHex = String(format: "0x%06x", v) }
            if let v = intValue(m["driver_if_version"]) { snap.driverIfVersionHex = String(format: "0x%02x", v) }
            snap.ifVersionOk = (intValue(m["driver_if_match"]) ?? 0) != 0
            if let v = intValue(m["metrics_counter"]) { snap.metricsCounter = UInt32(clamping: v) }
            if let v = intValue(m["throttler_mask"]) { snap.throttlerMask = UInt32(clamping: v) }
            if let v = intValue(m["running_lo"]) { snap.runningFeaturesLo = UInt32(clamping: v) }
            if let v = intValue(m["running_hi"]) { snap.runningFeaturesHi = UInt32(clamping: v) }
            snap.gfxClkMhz = intValue(m["curr_gfxclk_mhz"])
            snap.gfxClkTargetMhz = intValue(m["avg_gfxclk_target_mhz"])
            snap.gfxClkPreDsMhz = intValue(m["avg_gfxclk_pre_ds_mhz"])
            snap.socClkMhz = intValue(m["curr_socclk_mhz"])
            snap.uclkMhz = intValue(m["curr_uclk_mhz"])
            snap.uclkPreDsMhz = intValue(m["avg_uclk_pre_ds_mhz"])
            snap.fclkMhz = intValue(m["curr_fclk_mhz"])
            snap.socketPowerW = intValue(m["avg_socket_power_w"])
            snap.boardPowerW = intValue(m["avg_board_power_w"])
            snap.vddGfxMv = intValue(m["avg_vddgfx_mv"])
            snap.tempEdgeC = validRange(intValue(m["temp_edge_c"]), 1...160)
            snap.tempHotspotC = validRange(intValue(m["temp_hotspot_c"]), 1...160)
            snap.tempMemC = validRange(intValue(m["temp_mem_c"]), 1...160)
            snap.tempVrGfxC = validRange(intValue(m["temp_vrgfx_c"]), 1...160)
            snap.tempVrSocC = validRange(intValue(m["temp_vrsoc_c"]), 1...160)
            snap.fanRpm = intValue(m["avg_fan_rpm"])
            snap.fanPwmPct = clampPct(intValue(m["avg_fan_pwm_pct"]))
        }

        if let d = props["navi33-smu-dpm"] as? [String: Any] {
            snap.dpmValid = true
            snap.dpmGfxMinMhz = intValue(d["gfx_min_mhz"])
            snap.dpmGfxMaxMhz = intValue(d["gfx_max_mhz"])
            snap.dpmSocMinMhz = intValue(d["soc_min_mhz"])
            snap.dpmSocMaxMhz = intValue(d["soc_max_mhz"])
            snap.dpmUclkMinMhz = intValue(d["uclk_min_mhz"])
            snap.dpmUclkMaxMhz = intValue(d["uclk_max_mhz"])
            snap.dpmFclkMinMhz = intValue(d["fclk_min_mhz"])
            snap.dpmFclkMaxMhz = intValue(d["fclk_max_mhz"])
        }

        if let g = props["navi33-smu-gov"] as? [String: Any] {
            snap.govEnabled = (intValue(g["enabled"]) ?? 0) != 0
            snap.govTier = intValue(g["tier"])
            snap.govFloorMhz = intValue(g["floor_mhz"])
            snap.govCeilMhz = intValue(g["ceil_mhz"])
            snap.govBusyPct = clampPct(intValue(g["busy_pct"]))
            snap.govSmoothBusyPct = clampPct(intValue(g["smooth_busy_pct"]))
            snap.govTargetMhz = intValue(g["target_mhz"])
            snap.govTransitions = intValue(g["transitions"])
            snap.govSmuErrors = intValue(g["smu_errors"])
            if snap.ppTempLimitHotspotC == nil {
                snap.ppTempLimitHotspotC = intValue(g["thermal_emergency_c"]).map { $0 + 5 }
            }
        }

        if let p = props["navi33-smu-pptable"] as? [String: Any] {
            snap.ppTableValid = (intValue(p["pptable_valid"]) ?? 0) != 0
            snap.ppPptLimitAcW = intValue(p["ppt_limit_ac_w"])
            snap.ppSwShutdownC = intValue(p["sw_shutdown_temp_c"])
            snap.ppHwCtfLimitC = intValue(p["hw_ctf_limit_c"])
            snap.ppTempLimitEdgeC = intValue(p["temp_limit_edge_c"])
            snap.ppTempLimitHotspotC = intValue(p["temp_limit_hotspot_c"])
            snap.ppTempLimitMemC = intValue(p["temp_limit_mem_c"])
            snap.ppFanStopHotspotC = intValue(p["fan_stop_hotspot_c"])
            snap.ppFanStartHotspotC = intValue(p["fan_start_hotspot_c"])
            snap.ppFanTargetHotspotC = intValue(p["fan_target_hotspot_c"])
            snap.ppFanPwmMin = intValue(p["fan_pwm_min"])
            snap.ppFanMaxRpm = intValue(p["fan_max_rpm"])
            snap.ppAcousticTargetRpm = intValue(p["acoustic_target_rpm"])
            snap.ppAcousticLimitRpm = intValue(p["acoustic_limit_rpm"])
            snap.ppFanZeroRpmEnabled = (intValue(p["fan_zero_rpm_enable"]) ?? 0) != 0
            snap.odValid = (intValue(p["overdrive_valid"]) ?? 0) != 0
            snap.odFanMode = intValue(p["od_fan_mode"])
            snap.odFanTargetTempC = intValue(p["od_fan_target_temp_c"])
            snap.odFanZeroRpmEnabled = (intValue(p["od_fan_zero_rpm_enable"]) ?? 0) != 0
            snap.odFanZeroRpmStopTempC = intValue(p["od_fan_zero_rpm_stop_temp_c"])
            snap.odMaxOpTempC = intValue(p["od_max_op_temp_c"])
        }
    }

    // MARK: - Upstream IORegistry Telemetry (org.rednavi.RedNavi / arch-generic)

    private func populateUpstreamRegistry(from props: [String: Any], into snap: inout DriverInstanceSnapshot) {
        snap.upstreamStatus = stringValue(props["smu-power-status"])
        snap.upstreamPolicyStatus = stringValue(props["smu-policy-status"])
        snap.upstreamFanStatus = stringValue(props["smu-fan-status"])
        snap.upstreamLadder = stringValue(props["ladder33"])
        snap.upstreamProvisional = boolValue(props["smu-telemetry-provisional"])

        if let smuInfo = props["smu-info"] as? [String: Any] {
            if let ver = intValue(smuInfo["smu_version_arg"]) { snap.smuVersionHex = String(format: "0x%06x", ver) }
            if let drvIf = intValue(smuInfo["driver_if_version_arg"]) { snap.driverIfVersionHex = String(format: "0x%02x", drvIf) }
        }

        if let diag = props["smu-power-diagnostic"] as? [String: Any] {
            let stages = ["setup", "mailbox", "addr_hi", "addr_lo", "transfer", "decode", "counter"]
            var parts: [String] = []
            if let st = intValue(diag["stage"]), st >= 0, st < stages.count {
                parts.append(stages[st])
            }
            for flag in ["empty_prefix", "all_ones_prefix", "counter_regression", "inconsistent_temperatures"] {
                if intValue(diag[flag]) == 1 { parts.append(flag) }
            }
            for k in ["previous_counter", "counter", "repeats", "bad_edge", "bad_hotspot", "bad_socket"] {
                if let val = intValue(diag[k]) { parts.append("\(k)=\(val)") }
            }
            if !parts.isEmpty {
                snap.upstreamDiagnostic = parts.joined(separator: ", ")
            }
        }

        if let p = props["smu-power"] as? [String: Any] {
            snap.telemetrySource = .ioregUpstream
            if let c = intValue(p["counter"]) { snap.metricsCounter = UInt32(clamping: c) }
            if let cd = intValue(p["counter_drops"]) { snap.upstreamCounterDrops = UInt32(clamping: cd) }
            snap.tempEdgeC = validRange(intValue(p["temp_edge_c"]), 1...160)
            snap.tempHotspotC = validRange(intValue(p["temp_hotspot_c"]), 1...160)
            snap.tempMemC = validRange(intValue(p["temp_mem_c"]), 1...160)
            snap.socketPowerW = validRange(intValue(p["socket_power_w"]), 1...1000)
            snap.boardPowerW = validRange(intValue(p["board_power_w"]), 1...1000)
            snap.gfxClkPostDsMhz = validRange(intValue(p["gfxclk_mhz"]), 0...6000)
            snap.gfxClkMhz = validRange(intValue(p["gfxclk_current_mhz"]), 0...6000) ?? snap.gfxClkPostDsMhz
            snap.uclkPostDsMhz = validRange(intValue(p["uclk_mhz"]), 0...6000)
            snap.uclkMhz = validRange(intValue(p["uclk_current_mhz"]), 0...6000) ?? snap.uclkPostDsMhz
            snap.fclkMhz = validRange(intValue(p["fclk_mhz"]), 0...6000)
            snap.socClkMhz = validRange(intValue(p["socclk_mhz"]), 0...6000)
            snap.fanRpm = validRange(intValue(p["fan_rpm"]), 0...20000)
            snap.fanPwmPct = clampPct(intValue(p["fan_pwm_pct"]))
            snap.gfxActivityPct = clampPct(intValue(p["gfx_activity_pct"]))
            snap.uclkActivityPct = clampPct(intValue(p["uclk_activity_pct"]))
            snap.completedJobsPct = clampPct(intValue(p["completed_jobs_pct"]))
            snap.vddGfxMv = validRange(intValue(p["vdd_gfx_mv"]), 1...2500)
            snap.vddSocMv = validRange(intValue(p["vdd_soc_mv"]), 1...2500)
            snap.vmempMv = validRange(intValue(p["vdd_mem_mv"]), 1...2500)
            snap.upstreamPolicyMode = intValue(p["policy_mode"])
            snap.upstreamPolicyBand = intValue(p["policy_band"])
            snap.upstreamRequestedMaxMhz = intValue(p["gfxclk_requested_max_mhz"])
            snap.activeSoftMaxMhz = snap.upstreamRequestedMaxMhz
            if let dp = intValue(p["display_priority"]) { snap.upstreamDisplayPriority = dp != 0 }
            snap.upstreamBackgroundYields = uint64Value(p["background_yields"])
        }

        if let g = props["navi33-smu-gov"] as? [String: Any] {
            snap.govEnabled = (intValue(g["enabled"]) ?? 0) != 0
            snap.govTier = intValue(g["tier"])
            snap.govBusyPct = clampPct(intValue(g["busy_pct"]))
            snap.govTargetMhz = intValue(g["target_mhz"])
            snap.govTransitions = intValue(g["transitions"])
        }
    }

    // MARK: - Accel2 PerformanceStatistics

    private func populateAccelStats(from accel: [String: Any], into snap: inout DriverInstanceSnapshot) {
        if let totalMB = uint64Value(accel["VRAM,totalMB"]) {
            snap.vramTotalBytes = totalMB * 1024 * 1024
        }
        guard let ps = accel["PerformanceStatistics"] as? [String: Any] else { return }
        if snap.telemetrySource == .unavailable {
            snap.telemetrySource = .accelStats
        }
        snap.accelUtilPct = clampPct(intValue(ps["Device Utilization %"]) ?? intValue(ps["GPU Activity(%)"]))
        snap.accelTempC = validRange(intValue(ps["Temperature(C)"]), 1...160)
        snap.accelTotalPowerW = validRange(intValue(ps["Total Power(W)"]), 0...1000)
        snap.accelGfxClkMhz = validRange(intValue(ps["Core Clock(MHz)"]), 1...6000)
        if snap.gfxClkMhz == nil { snap.gfxClkMhz = snap.accelGfxClkMhz }
        if snap.uclkMhz == nil { snap.uclkMhz = validRange(intValue(ps["Memory Clock(MHz)"]), 1...6000) }
        if snap.fanRpm == nil { snap.fanRpm = validRange(intValue(ps["Fan Speed(RPM)"]), 0...20000) }
        if snap.fanPwmPct == nil { snap.fanPwmPct = clampPct(intValue(ps["Fan Speed(%)"])) }
        snap.accelVcnActivityPct = clampPct(intValue(ps["VCN Activity(%)"]))
        snap.accelVcnSubmits = uint64Value(ps["VCN Submits"])
        snap.accelSdmaActivityPct = clampPct(intValue(ps["SDMA Activity(%)"]))
        snap.accelSdmaSubmits = uint64Value(ps["SDMA Submits"])
        snap.contextVideoCount = intValue(ps["contextVideoCount"])
        snap.finishVideoWaitTime = uint64Value(ps["finishVideoWaitTime"])
        snap.swapCompleteVideoWaitTime = uint64Value(ps["swapCompleteVideoWaitTime"])
        snap.vramUsedBytes = uint64Value(ps["vramUsedBytes"])
        snap.vramFreeBytes = uint64Value(ps["vramFreeBytes"])
        snap.gartSizeBytes = uint64Value(ps["gartSizeBytes"])
        snap.gartUsedBytes = uint64Value(ps["gartUsedBytes"])
        snap.gartFreeBytes = uint64Value(ps["gartFreeBytes"])
        snap.surfaceCount = intValue(ps["surfaceCount"])
        snap.textureCount = intValue(ps["textureCount"])
        snap.recoveryCount = intValue(ps["recoveryCount"])
    }

    // MARK: - Display, Memory, VCN

    private func populateDisplay(from props: [String: Any], accel: [String: Any]?, into snap: inout DriverInstanceSnapshot) {
        var d = DisplayStatus()
        d.width = intValue(props["fb-width"]) ?? 0
        d.height = intValue(props["fb-height"]) ?? 0
        d.pitchBytes = intValue(props["fb-pitch"]) ?? 0
        d.monitorName = stringValue(props["monitor-name"]) ?? "--"
        d.fbReady = boolValue(props["rednavi-fb-ready"]) ?? false
        d.directCapable = boolValue(props["rednavi-dcn-direct-capable"]) ?? false

        if let disp = props["navi33-display"] as? [String: Any] {
            if let mhz = intValue(disp["refresh_millihz"]) {
                d.refreshHz = Double(mhz) / 1000.0
            }
            d.transport = stringValue(disp["transport"]) ?? d.transport
            if d.width == 0 { d.width = intValue(disp["width"]) ?? 0 }
            if d.height == 0 { d.height = intValue(disp["height"]) ?? 0 }
        }
        if d.refreshHz == 0, let hz = intValue(props["fb-refresh"]) {
            d.refreshHz = Double(hz)
        }
        if let vrr = props["navi33-vrr"] as? [String: Any] {
            d.vrrSupported = (intValue(vrr["supported"]) ?? 0) != 0
            d.vrrEnabled = (intValue(vrr["enabled"]) ?? 0) != 0
            if let lo = intValue(vrr["min_hz"]), let hi = intValue(vrr["max_hz"]) {
                d.vrrRange = "\(lo)–\(hi) Hz"
            }
        }
        if let vbl = props["navi33-dcn-vbl-irq"] as? [String: Any] {
            d.vblIrqCount = uint64Value(vbl["hw_vbl_irqs"]) ?? 0
            d.vblMode = intValue(vbl["mode"]) ?? 0
        }

        if let accel {
            d.accelFrames = uint64Value(accel["rednavi-accel2-frames"])
            d.accelPerformed = uint64Value(accel["rednavi-accel2-performed"])
            d.accelSubmitted = uint64Value(accel["rednavi-accel2-submitted"])
            d.accelValidated = uint64Value(accel["rednavi-accel2-validated"])
            d.accelDcnFlips = uint64Value(accel["rednavi-accel2-dcn-flips"])
            d.accelDisplayReady = boolValue(accel["rednavi-accel2-display-ready"])

            d.upstreamBringupMode = stringValue(accel["display-bringup-mode"])
            d.upstreamAbiStatus = stringValue(accel["display-abi-status"])
            d.upstreamNativeClient = boolValue(accel["display-native-client"])
            d.upstreamTxCount = uint64Value(accel["display-tx-count"])
            d.upstreamTxSkipped = uint64Value(accel["display-tx-skipped-count"])
            d.upstreamTxLastCopyNs = uint64Value(accel["display-tx-last-copy-ns"])
            d.upstreamTxCopyMode = stringValue(accel["display-tx-copy-mode"])
            d.upstreamCacheOk = uint64Value(accel["display-cache-ok-count"])
            d.upstreamCacheZero = uint64Value(accel["display-cache-zero-count"])
            d.upstreamCacheError = uint64Value(accel["display-cache-error-count"])
        }
        snap.display = d
    }

    private func populateVcnInit(from props: [String: Any], into snap: inout DriverInstanceSnapshot) {
        guard let v = props["navi33-vcn"] as? [String: Any] else { return }
        var info = VcnInitStatus()
        info.present = true
        info.ok = (intValue(v["ok"]) ?? 0) != 0
        if let maj = intValue(v["vcn_major"]), let min = intValue(v["vcn_minor"]), let rev = intValue(v["vcn_revision"]) {
            info.ipVersion = "\(maj).\(min).\(rev)"
        }
        if let fw = intValue(v["fw_version"]) {
            info.fwVersionHex = String(format: "0x%08x", UInt32(truncatingIfNeeded: fw))
        }
        info.step = intValue(v["step"]) ?? 0
        info.pspOk = (intValue(v["psp_ok"]) ?? 0) != 0
        info.smuRc = intValue(v["smu_rc"]) ?? -1
        info.sramOk = (intValue(v["sram_ok"]) ?? 0) != 0
        if let pg = intValue(v["pgfsm_status"]) {
            info.pgfsmStatusHex = String(format: "0x%08x", UInt32(truncatingIfNeeded: pg))
        }
        info.powerBefore = intValue(v["power_status_before"]) ?? 0
        info.powerAfter = intValue(v["power_status_after"]) ?? 0
        let exp = uint64Value(v["test_fence_expected"]) ?? 0
        let obs = uint64Value(v["test_fence_observed"]) ?? 1
        info.testFenceMatched = (exp == obs && exp != 0)
        info.vcpuResets = intValue(v["vcpu_resets"]) ?? 0
        snap.vcnInit = info
    }

    private func populateMemoryAndVm(from props: [String: Any], into snap: inout DriverInstanceSnapshot) {
        if let bo = props["navi33-bo-stats"] as? [String: Any] {
            snap.boCount = intValue(bo["bo_count"])
            snap.boBudgetMiB = intValue(bo["bo_budget_mib"])
            snap.devPoolFreeMiB = intValue(bo["dev_pool_free_mib"])
        }
        if let vm = props["navi33-vm"] as? [String: Any] {
            snap.vmClientsActive = intValue(vm["clients_active"])
            snap.vmMappedPages = uint64Value(vm["mapped"])
        }
    }

    // MARK: - Usage Submitters

    private func parseUsageSubmitters(_ nodes: [(entryID: UInt64, properties: [String: Any])]) -> [ProcessUsageEntry] {
        var result: [ProcessUsageEntry] = []
        result.reserveCapacity(nodes.count)
        for node in nodes {
            let p = node.properties
            guard let creator = stringValue(p["IOUserClientCreator"]) else { continue }
            let (pid, name) = parseCreator(creator)
            guard pid > 0 else { continue }
            let gpuNs = uint64Value(p["accumulatedGPUTime"]) ?? 0
            result.append(ProcessUsageEntry(
                pid: pid,
                name: name,
                creator: creator,
                gpuTimeMs: Double(gpuNs) / 1_000_000.0,
                gpuDeltaPct: 0,
                lastSubmittedAbs: uint64Value(p["lastSubmittedTime"]) ?? 0,
                vramBytes: uint64Value(p["vramUsedBytes"]) ?? 0,
                gfxSubmits: uint64Value(p["gfxSubmits"]) ?? 0,
                vcnSubmits: uint64Value(p["vcnSubmits"]) ?? 0,
                sdmaSubmits: uint64Value(p["sdmaSubmits"]) ?? 0,
                vcnPerSec: 0
            ))
        }
        return result.sorted { $0.gpuTimeMs > $1.gpuTimeMs }
    }

    private func parseCreator(_ raw: String) -> (Int32, String) {
        // Format: "pid 208, WindowServer"
        guard raw.hasPrefix("pid ") else { return (0, raw) }
        let rest = raw.dropFirst(4)
        let parts = rest.split(separator: ",", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        let pid = Int32(parts.first ?? "") ?? 0
        let name = parts.count > 1 ? parts[1] : "pid \(pid)"
        return (pid, name)
    }

    // MARK: - Metadata (kexts, workspace repos, GPUBundles)

    private func fetchLoadedKexts() -> [KextInfo] {
        guard let output = runCommand("/usr/sbin/kextstat", args: ["-l"]) else { return [] }
        var items: [KextInfo] = []
        for line in output.split(separator: "\n") {
            let s = String(line)
            if !s.contains("rednavi") && !s.contains("AMDSupport") && !s.contains("RedNavi") {
                continue
            }
            let tokens = s.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard tokens.count >= 7 else { continue }
            let loadAddr = tokens[2]
            let sizeHex = tokens[3]
            let bundleID = tokens[5]
            let version = tokens[6].trimmingCharacters(in: CharacterSet(charactersIn: "()"))
            let uuid = tokens.first(where: { $0.count == 36 && $0.contains("-") }) ?? "--"
            let role: String
            if bundleID == "org.rednavi.Navi33P4" { role = "私有核心驅動" }
            else if bundleID == "org.rednavi.RedNavi" { role = "上游核心驅動" }
            else if bundleID == "org.rednavi.RedNaviFB" { role = "顯示 Framebuffer" }
            else if bundleID == "org.rednavi.RedNaviAccel2" { role = "Metal 加速器" }
            else if bundleID == "com.apple.kext.AMDSupport" { role = "Apple 支援框架" }
            else { role = "相關擴展" }
            items.append(KextInfo(
                id: bundleID,
                bundleID: bundleID,
                version: version,
                uuid: uuid,
                loadAddress: loadAddr,
                sizeHex: sizeHex,
                roleLabel: role
            ))
        }
        return items.sorted { $0.bundleID < $1.bundleID }
    }

    private func scanWorkspaceRepos() -> [RepoBaseline] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates: [(String, String, String)] = [
            ("上游基準 (arch-generic)", "\(home)/rednavi/arch-generic", "SMU 動態調頻 / 100Hz 安全重置"),
            ("上游 GOP 分支 (driver)", "\(home)/rednavi/driver", "RX 7600 GOP + SMU33 觀測補丁"),
            ("私有開發樹 (RedNavi_navi33)", "\(home)/RedNavi_navi33", "Navi33P4 / VCN 4.0 / DPM 控制")
        ]
        let fm = FileManager.default
        return candidates.map { (label, path, summary) in
            guard fm.fileExists(atPath: path) else {
                return RepoBaseline(label: label, path: path, branch: "--", commit: "--", uapiVersion: "--", summary: summary, exists: false)
            }
            let branch = runCommand("/usr/bin/git", args: ["-C", path, "rev-parse", "--abbrev-ref", "HEAD"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "--"
            let commit = runCommand("/usr/bin/git", args: ["-C", path, "log", "-1", "--format=%h %s"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "--"
            var uapi = "--"
            let uapiPath = path + "/RedNavi/rn_uapi.h"
            if let text = try? String(contentsOfFile: uapiPath, encoding: .utf8) {
                for line in text.split(separator: "\n") {
                    if line.contains("#define RN_UAPI_VERSION ") {
                        uapi = "UAPI " + line.replacingOccurrences(of: "#define RN_UAPI_VERSION ", with: "").trimmingCharacters(in: .whitespaces)
                        break
                    }
                }
            }
            return RepoBaseline(label: label, path: path, branch: branch, commit: commit, uapiVersion: uapi, summary: summary, exists: true)
        }
    }

    private func scanGpuBundles() -> [String] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(atPath: "/Library/GPUBundles")) ?? []
        return items.filter { $0.localizedCaseInsensitiveContains("rednavi") }.sorted()
    }

    // MARK: - Low-level IORegistry Helpers

    private func readRegistryNodes(matchingClass className: String) -> [(entryID: UInt64, properties: [String: Any])] {
        guard let matching = IOServiceMatching(className) else { return [] }
        var iter: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iter) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iter) }

        var nodes: [(UInt64, [String: Any])] = []
        while true {
            let service = IOIteratorNext(iter)
            if service == 0 { break }
            defer { IOObjectRelease(service) }
            var entryID: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(service, &entryID)
            var cfDict: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(service, &cfDict, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let dict = cfDict?.takeRetainedValue() as? [String: Any] {
                nodes.append((entryID, dict))
            }
        }
        return nodes
    }

    private func readParentPciDebug(entryID: UInt64) -> String? {
        guard let matching = IORegistryEntryIDMatching(entryID) else { return nil }
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard svc != 0 else { return nil }
        defer { IOObjectRelease(svc) }
        var parent: io_registry_entry_t = 0
        guard IORegistryEntryGetParentEntry(svc, kIOServicePlane, &parent) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(parent) }
        if let val = IORegistryEntryCreateCFProperty(parent, "pcidebug" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String {
            return val
        }
        return nil
    }

    private func runCommand(_ executable: String, args: [String]) -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private func intValue(_ any: Any?) -> Int? {
        if let n = any as? NSNumber { return n.intValue }
        if let i = any as? Int { return i }
        if let u = any as? UInt64 { return Int(clamping: u) }
        return nil
    }

    private func uint64Value(_ any: Any?) -> UInt64? {
        if let n = any as? NSNumber { return n.uint64Value }
        if let u = any as? UInt64 { return u }
        if let i = any as? Int, i >= 0 { return UInt64(i) }
        return nil
    }

    private func stringValue(_ any: Any?) -> String? {
        any as? String
    }

    private func boolValue(_ any: Any?) -> Bool? {
        if let b = any as? Bool { return b }
        if let n = any as? NSNumber { return n.boolValue }
        return nil
    }

    private func clampPct(_ v: Int?) -> Int? {
        guard let v, v >= 0, v <= 100 else { return nil }
        return v
    }

    private func validRange(_ v: Int?, _ range: ClosedRange<Int>) -> Int? {
        guard let v, range.contains(v) else { return nil }
        return v
    }
}
