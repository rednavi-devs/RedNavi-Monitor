// swiftc Sources/{Localization,Models}.swift Tests/GfxClock.swift -o build/test-gfx-clock && build/test-gfx-clock
import Foundation

@main
struct GfxClockTest {
    static func main() {
        func sample(_ kind: DriverProfileKind) -> DriverInstanceSnapshot {
            DriverInstanceSnapshot(entryID: 1, kind: kind, bundleID: "", matchCategory: "",
                                   modelName: "", pciDebug: "", uapiLabel: "", telemetrySource: .smuDirect)
        }

        var p = sample(.privateP4)
        p.gfxClkTargetMhz = 2099
        p.activeSoftMaxMhz = 2100
        precondition(p.effectiveGfxMhz == nil)
        p.gfxClkMhz = 1200
        p.gfxClkPreDsMhz = 2146
        p.gfxClkPostDsMhz = 2143
        p.accelGfxClkMhz = 1534
        precondition(p.effectiveGfxMhz == 2143)
        p.gfxClkPostDsMhz = 0
        precondition(p.effectiveGfxMhz == 2146)
        p.gfxClkPostDsMhz = 65535
        p.gfxClkPreDsMhz = 0
        precondition(p.effectiveGfxMhz == 1534)
        p.telemetrySource = .accelStats
        p.gfxClkPreDsMhz = 284
        precondition(p.effectiveGfxMhz == 1534)
        p.accelGfxClkMhz = nil
        p.gfxClkPreDsMhz = nil
        precondition(p.effectiveGfxMhz == 1200)
        p.gfxClkMhz = 0
        precondition(p.effectiveGfxMhz == nil)

        var up = sample(.upstream)
        up.gfxClkMhz = 900
        up.gfxClkPostDsMhz = 1200
        precondition(up.effectiveGfxMhz == 900)
        print("GFXCLK tests passed")
    }
}
