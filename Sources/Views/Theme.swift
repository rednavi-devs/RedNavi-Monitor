import SwiftUI
import AppKit

enum LayoutMetrics {
    static let minWindowWidth: CGFloat = 780
    static let minWindowHeight: CGFloat = 540
    static let defaultWindowWidth: CGFloat = 1140
    static let defaultWindowHeight: CGFloat = 740

    static func padding(for containerWidth: CGFloat) -> CGFloat {
        containerWidth < 680 ? 12 : 18
    }

    static func innerWidth(for containerWidth: CGFloat) -> CGFloat {
        max(260, containerWidth - padding(for: containerWidth) * 2)
    }

    static func kpiColumns(for width: CGFloat, preferred: Int, minTileWidth: CGFloat = 155, spacing: CGFloat = 10) -> [GridItem] {
        let count: Int
        if preferred == 4 {
            count = width >= 820 ? 4 : (width >= 420 ? 2 : 1)
        } else if preferred == 3 {
            count = width >= 660 ? 3 : (width >= 400 ? 2 : 1)
        } else {
            count = max(1, min(preferred, Int((width + spacing) / (minTileWidth + spacing))))
        }
        return Array(repeating: GridItem(.flexible(minimum: 0), spacing: spacing), count: count)
    }
}

struct ResponsiveScrollContainer<Content: View>: View {
    let content: (CGFloat) -> Content

    init(@ViewBuilder content: @escaping (CGFloat) -> Content) {
        self.content = content
    }

    var body: some View {
        GeometryReader { proxy in
            let available = max(0, proxy.size.width)
            let pad = LayoutMetrics.padding(for: available)
            let inner = max(0, available - pad * 2)
            ScrollView(.vertical) {
                content(inner)
                    .padding(pad)
                    .frame(width: available, alignment: .leading)
            }
            .frame(width: available, height: proxy.size.height, alignment: .topLeading)
            .clipped()
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}

struct AdaptiveTwoColumn<Left: View, Right: View>: View {
    let width: CGFloat
    let breakpoint: CGFloat
    let spacing: CGFloat
    let left: Left
    let right: Right

    init(
        width: CGFloat,
        breakpoint: CGFloat = 700,
        spacing: CGFloat = 12,
        @ViewBuilder left: () -> Left,
        @ViewBuilder right: () -> Right
    ) {
        self.width = width
        self.breakpoint = breakpoint
        self.spacing = spacing
        self.left = left()
        self.right = right()
    }

    var body: some View {
        if width >= breakpoint {
            HStack(alignment: .top, spacing: spacing) {
                left.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                right.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: spacing) {
                left.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                right.frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0
        var maxRowWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: maxWidth.isFinite ? maxWidth : nil, height: nil))
            if rowWidth > 0 && rowWidth + spacing + size.width > maxWidth {
                totalHeight += rowHeight + lineSpacing
                maxRowWidth = max(maxRowWidth, rowWidth)
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth = rowWidth > 0 ? (rowWidth + spacing + size.width) : size.width
                rowHeight = max(rowHeight, size.height)
            }
        }
        if rowHeight > 0 {
            totalHeight += rowHeight
            maxRowWidth = max(maxRowWidth, rowWidth)
        }
        return CGSize(width: maxWidth.isFinite ? min(maxWidth, maxRowWidth) : maxRowWidth, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

struct WindowMinSizeAccessor: NSViewRepresentable {
    let minWidth: CGFloat
    let minHeight: CGFloat

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            apply(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            apply(to: nsView.window)
        }
    }

    private func apply(to window: NSWindow?) {
        guard let window else { return }
        let target = NSSize(width: minWidth, height: minHeight)
        if window.contentMinSize != target {
            window.contentMinSize = target
        }
        let minFrame = window.frameRect(forContentRect: NSRect(origin: .zero, size: target)).size
        if window.minSize != minFrame {
            window.minSize = minFrame
        }
        var frame = window.frame
        var adjusted = false
        if frame.size.width < minFrame.width {
            frame.size.width = minFrame.width
            adjusted = true
        }
        if frame.size.height < minFrame.height {
            frame.size.height = minFrame.height
            adjusted = true
        }
        if adjusted {
            if let screen = window.screen ?? NSScreen.main {
                let visible = screen.visibleFrame
                if frame.maxX > visible.maxX { frame.origin.x = max(visible.minX, visible.maxX - frame.width) }
                if frame.minY < visible.minY { frame.origin.y = visible.minY }
            }
            window.setFrame(frame, display: true)
        }
    }
}

enum Palette {
    static let accent = Color(red: 0.90, green: 0.28, blue: 0.24)       // Radeon crimson
    static let privateBadge = Color(red: 0.62, green: 0.36, blue: 0.95) // Private P4 violet
    static let upstreamBadge = Color(red: 0.18, green: 0.62, blue: 0.94)// Upstream blue
    static let healthy = Color(red: 0.16, green: 0.76, blue: 0.48)
    static let warning = Color(red: 0.95, green: 0.64, blue: 0.14)
    static let critical = Color(red: 0.93, green: 0.26, blue: 0.26)
    static let video = Color(red: 0.14, green: 0.72, blue: 0.85)
    static let power = Color(red: 0.96, green: 0.56, blue: 0.16)
    static let memory = Color(red: 0.40, green: 0.56, blue: 0.98)
    static let fan = Color(red: 0.28, green: 0.78, blue: 0.68)

    static func tempColor(_ c: Int?) -> Color {
        guard let c else { return .secondary }
        if c >= 92 { return critical }
        if c >= 78 { return warning }
        return healthy
    }

    static func utilColor(_ pct: Int?) -> Color {
        guard let pct else { return .secondary }
        if pct >= 85 { return accent }
        if pct >= 55 { return warning }
        return upstreamBadge
    }

    static func presetColor(_ preset: StrategyPreset) -> Color {
        switch preset {
        case .silent: return fan
        case .balanced: return upstreamBadge
        case .performance: return accent
        }
    }
}

enum Fmt {
    static func int(_ v: Int?, suffix: String = "") -> String {
        guard let v else { return "--" }
        return "\(v)\(suffix)"
    }

    static func uint64(_ v: UInt64?, suffix: String = "") -> String {
        guard let v else { return "--" }
        return "\(v)\(suffix)"
    }

    static func bytesGB(_ bytes: UInt64?) -> String {
        guard let bytes else { return "--" }
        let gb = Double(bytes) / (1024.0 * 1024.0 * 1024.0)
        return String(format: "%.2f GB", gb)
    }

    static func bytesMB(_ bytes: UInt64?) -> String {
        guard let bytes else { return "--" }
        let mb = Double(bytes) / (1024.0 * 1024.0)
        return String(format: "%.0f MB", mb)
    }

    static func bytesAuto(_ bytes: UInt64) -> String {
        let tb = 1024.0 * 1024.0 * 1024.0 * 1024.0
        let gb = 1024.0 * 1024.0 * 1024.0
        let mb = 1024.0 * 1024.0
        let d = Double(bytes)
        if d >= tb { return String(format: "%.2f TB", d / tb) }
        if d >= gb { return String(format: "%.2f GB", d / gb) }
        if d >= mb { return String(format: "%.0f MB", d / mb) }
        return String(format: "%.0f KB", d / 1024.0)
    }

    static func rateParts(_ bytesPerSec: Double) -> (value: String, unit: String) {
        let mbs = bytesPerSec / (1024.0 * 1024.0)
        if mbs >= 100 { return (String(format: "%.0f", mbs), "MB/s") }
        if mbs >= 10 { return (String(format: "%.1f", mbs), "MB/s") }
        if mbs >= 0.05 { return (String(format: "%.2f", mbs), "MB/s") }
        let kbs = bytesPerSec / 1024.0
        if kbs >= 1 { return (String(format: "%.0f", kbs), "KB/s") }
        return ("0.0", "MB/s")
    }

    static func rateMBs(_ bytesPerSec: Double) -> String {
        let p = rateParts(bytesPerSec)
        return "\(p.value) \(p.unit)"
    }

    static func uptime(_ seconds: TimeInterval, lang: AppLanguage) -> String {
        let total = max(0, Int(seconds))
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let mins = (total % 3600) / 60
        if days > 0 {
            return lang.pick("\(days)天 \(hours)時 \(mins)分", "\(days)d \(hours)h \(mins)m")
        }
        return lang.pick("\(hours)時 \(mins)分", "\(hours)h \(mins)m")
    }

    static func timeHMS(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: date)
    }

    static func pcieLink(rate: Int?, width: Int?) -> String {
        guard let rate, let width else { return "--" }
        return "Gen\(rate) ×\(width)"
    }

    static func menuBarText(for snap: DriverInstanceSnapshot?, style: String, vcnPct: Int?) -> String {
        guard let snap else { return "GPU --" }
        let t = snap.effectiveHotspotC.map { "\($0)°C" } ?? "--°C"
        let clk = snap.effectiveGfxMhz.map { "\($0)MHz" } ?? "--"
        let rpm = snap.fanRpm.map { "\($0)RPM" } ?? "--"
        let pwr = snap.effectivePowerW.map { "\($0)W" } ?? "--"
        let vcn = (vcnPct ?? snap.effectiveVcnPct).map { "VCN \($0)%" } ?? "VCN --"
        switch style {
        case "iconOnly":
            return ""
        case "tempPower":
            return "\(t) · \(pwr) · \(clk)"
        case "full":
            return "\(t) · \(clk) · \(rpm) · \(vcn)"
        case "compact":
            return "\(t) · \(clk)"
        default:
            return "\(t) · \(clk)"
        }
    }
}

struct DashboardCard<Content: View>: View {
    let title: String?
    let symbol: String?
    let trailing: AnyView?
    let content: Content

    init(
        _ title: String? = nil,
        symbol: String? = nil,
        trailing: AnyView? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.symbol = symbol
        self.trailing = trailing
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title {
                if let trailing {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) {
                            cardTitleView(title)
                            Spacer(minLength: 8)
                            trailing
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            cardTitleView(title)
                            trailing
                        }
                    }
                } else {
                    cardTitleView(title)
                }
            }
            content
        }
        .padding(14)
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private func cardTitleView(_ title: String) -> some View {
        HStack(spacing: 7) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct MetricTile: View {
    let title: String
    let value: String
    let unit: String
    let subtitle: String?
    let symbol: String
    let tint: Color
    var progress: Double? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            if let progress {
                ProgressView(value: max(0, min(1, progress)))
                    .tint(tint)
                    .controlSize(.small)
            }
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(.regularMaterial)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 1)
        )
    }
}

struct StatusPill: View {
    let text: String
    let color: Color
    var dot: Bool = true

    var body: some View {
        HStack(spacing: 5) {
            if dot {
                Circle()
                    .fill(color)
                    .frame(width: 6.5, height: 6.5)
            }
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(Capsule().fill(color.opacity(0.14)))
    }
}

struct KeyValueRow: View {
    let key: String
    let value: String
    var valueColor: Color = .primary

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(key)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            Text(value)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.76)
                .truncationMode(.middle)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
