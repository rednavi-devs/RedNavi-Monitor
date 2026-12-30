import SwiftUI
import AppKit

/// Manages the native borderless macOS floating / desktop-layer widget NSPanel.
@MainActor
final class DesktopWidgetController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?
    private weak var store: MonitorStore?
    private var openMainWindowAction: (() -> Void)?
    private var isUpdatingFrame = false

    private static let originXKey = "desktopWidgetOriginX"
    private static let originYKey = "desktopWidgetOriginY"

    func attach(to store: MonitorStore, openMainWindow: @escaping () -> Void) {
        self.store = store
        self.openMainWindowAction = openMainWindow
        store.onWidgetSettingsChanged = { [weak self] in
            Task { @MainActor [weak self] in
                self?.sync()
            }
        }
        sync()
    }

    func openMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let existing = NSApp.windows.first(where: { $0 !== panel && $0.canBecomeMain && !($0 is NSPanel) }) {
            existing.makeKeyAndOrderFront(nil)
            return
        }
        openMainWindowAction?()
    }

    func sync() {
        guard let store else { return }
        if store.desktopWidgetEnabled {
            ensurePanel(store: store)
            applyAppearanceAndLevel(store: store)
            if let panel, !panel.isVisible {
                panel.orderFront(nil)
            }
        } else {
            panel?.orderOut(nil)
        }
    }

    func cycleSize() {
        guard let store else { return }
        let all = DesktopWidgetSize.allCases
        if let idx = all.firstIndex(of: store.desktopWidgetSize) {
            store.desktopWidgetSize = all[(idx + 1) % all.count]
        }
    }

    func togglePlacement() {
        guard let store else { return }
        store.desktopWidgetPlacement = (store.desktopWidgetPlacement == .desktop) ? .floating : .desktop
    }

    func hide() {
        store?.desktopWidgetEnabled = false
    }

    private func ensurePanel(store: MonitorStore) {
        if panel != nil { return }

        let size = store.desktopWidgetSize.dimensions
        let origin = restoredOrigin(for: size)
        let rect = NSRect(origin: origin, size: size)

        let p = NSPanel(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.titleVisibility = .hidden
        p.titlebarAppearsTransparent = true
        p.isFloatingPanel = false
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.acceptsMouseMovedEvents = true
        p.delegate = self

        let rootView = DesktopWidgetView(store: store, controller: self)
        let hosting = NSHostingView(rootView: rootView)
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.clear.cgColor
        p.contentView = hosting

        self.panel = p
    }

    private func applyAppearanceAndLevel(store: MonitorStore) {
        guard let panel else { return }

        let targetLevel: NSWindow.Level
        let behavior: NSWindow.CollectionBehavior
        switch store.desktopWidgetPlacement {
        case .desktop:
            let desktopIconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
            targetLevel = NSWindow.Level(rawValue: desktopIconLevel + 1)
            behavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        case .floating:
            targetLevel = .floating
            behavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        }

        if panel.level != targetLevel {
            panel.level = targetLevel
        }
        panel.collectionBehavior = behavior
        panel.isMovableByWindowBackground = !store.desktopWidgetLocked

        let targetSize = store.desktopWidgetSize.dimensions
        if abs(panel.frame.width - targetSize.width) > 0.5 || abs(panel.frame.height - targetSize.height) > 0.5 {
            // Keep top-left corner anchored while resizing.
            let oldFrame = panel.frame
            var newOrigin = NSPoint(x: oldFrame.origin.x, y: oldFrame.maxY - targetSize.height)
            newOrigin = clampOrigin(newOrigin, size: targetSize)
            isUpdatingFrame = true
            panel.setFrame(NSRect(origin: newOrigin, size: targetSize), display: true, animate: true)
            isUpdatingFrame = false
            saveOrigin(newOrigin)
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard !isUpdatingFrame, let panel else { return }
        saveOrigin(panel.frame.origin)
    }

    private func restoredOrigin(for size: CGSize) -> NSPoint {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: Self.originXKey) != nil && defaults.object(forKey: Self.originYKey) != nil {
            let pt = NSPoint(
                x: defaults.double(forKey: Self.originXKey),
                y: defaults.double(forKey: Self.originYKey)
            )
            return clampOrigin(pt, size: size)
        }
        // Default: top-right corner of the primary screen with clean margin.
        if let visible = NSScreen.main?.visibleFrame {
            return NSPoint(x: visible.maxX - size.width - 24, y: visible.maxY - size.height - 24)
        }
        return NSPoint(x: 40, y: 40)
    }

    private func clampOrigin(_ origin: NSPoint, size: CGSize) -> NSPoint {
        let screens = NSScreen.screens
        let visible = screens.first(where: { $0.visibleFrame.intersects(NSRect(origin: origin, size: size)) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let x = min(max(visible.minX + 8, origin.x), max(visible.minX + 8, visible.maxX - size.width - 8))
        let y = min(max(visible.minY + 8, origin.y), max(visible.minY + 8, visible.maxY - size.height - 8))
        return NSPoint(x: x, y: y)
    }

    private func saveOrigin(_ origin: NSPoint) {
        let defaults = UserDefaults.standard
        defaults.set(Double(origin.x), forKey: Self.originXKey)
        defaults.set(Double(origin.y), forKey: Self.originYKey)
    }
}
