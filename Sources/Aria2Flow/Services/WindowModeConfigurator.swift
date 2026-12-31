import AppKit
import SwiftUI

/// Coordinates smooth native NSWindow sizing, persistence across closes/launches, and titlebar setup
/// for Minimal and Full Review modes independently.
struct WindowModeConfigurator: NSViewRepresentable {
    let mode: AppViewMode

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = PassthroughObserverView()
        view.onAttachToWindow = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
            coordinator?.apply(mode: mode, to: window, animate: false)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let observer = nsView as? PassthroughObserverView {
            observer.onAttachToWindow = { [weak coordinator = context.coordinator] window in
                coordinator?.attach(to: window)
                coordinator?.apply(mode: mode, to: window, animate: false)
            }
        }
        DispatchQueue.main.async {
            if let window = nsView.window {
                context.coordinator.attach(to: window)
                context.coordinator.apply(mode: mode, to: window, animate: true)
            }
        }
    }

    /// Zero-footprint observer view that never intercepts mouse events or window drags.
    private final class PassthroughObserverView: NSView {
        var onAttachToWindow: ((NSWindow) -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window else { return }
                self.onAttachToWindow?(window)
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        private static let minimalMinSize = NSSize(width: 340, height: 220)
        private static let fullMinSize = NSSize(width: 840, height: 520)
        private static let defaultMinimalSize = NSSize(width: 390, height: 275)
        private static let defaultFullSize = NSSize(width: 1040, height: 640)

        private var lastMode: AppViewMode?
        private weak var observedWindow: NSWindow?
        private var isApplyingProgrammaticFrame = false
        private var programmaticResizeToken = 0
        private lazy var fullModeToolbar: NSToolbar = {
            let toolbar = NSToolbar(identifier: "Aria2FlowFullUnifiedToolbar")
            toolbar.allowsUserCustomization = false
            toolbar.autosavesConfiguration = false
            toolbar.displayMode = .iconOnly
            return toolbar
        }()

        private var savedMinimalSize: NSSize
        private var savedFullSize: NSSize

        override init() {
            self.savedMinimalSize = Self.loadSize(for: .minimal) ?? Self.defaultMinimalSize
            self.savedFullSize = Self.loadSize(for: .full) ?? Self.defaultFullSize
            super.init()
        }

        func attach(to window: NSWindow) {
            Aria2FlowAppDelegate.shared?.registerMainWindow(window)
            guard observedWindow !== window else { return }
            let center = NotificationCenter.default
            if let old = observedWindow {
                center.removeObserver(self, name: NSWindow.didResizeNotification, object: old)
                center.removeObserver(self, name: NSWindow.willCloseNotification, object: old)
            }
            observedWindow = window
            center.addObserver(self, selector: #selector(handleWindowGeometryEvent(_:)), name: NSWindow.didResizeNotification, object: window)
            center.addObserver(self, selector: #selector(handleWindowGeometryEvent(_:)), name: NSWindow.willCloseNotification, object: window)
        }

        @objc private func handleWindowGeometryEvent(_ notification: Notification) {
            recordCurrentWindowSize()
        }

        private func recordCurrentWindowSize() {
            guard !isApplyingProgrammaticFrame,
                  let window = observedWindow,
                  !window.styleMask.contains(.fullScreen),
                  let mode = lastMode else {
                return
            }
            let size = clamped(window.frame.size, for: mode, on: window.screen ?? NSScreen.main)
            if mode == .minimal {
                savedMinimalSize = size
            } else {
                savedFullSize = size
            }
            Self.persist(size: size, for: mode)
        }

        func apply(mode: AppViewMode, to window: NSWindow, animate: Bool) {
            let isModeChange = (lastMode != mode)
            let isFullScreen = window.styleMask.contains(.fullScreen)

            if let prev = lastMode, prev != mode, !isFullScreen {
                let currentSize = clamped(window.frame.size, for: prev, on: window.screen ?? NSScreen.main)
                if prev == .minimal {
                    savedMinimalSize = currentSize
                } else {
                    savedFullSize = currentSize
                }
                Self.persist(size: currentSize, for: prev)
            }

            // Lock out resize persistence BEFORE changing lastMode or window.minSize so synchronous
            // AppKit constraints never clobber the target mode's saved size.
            if isModeChange {
                programmaticResizeToken += 1
                isApplyingProgrammaticFrame = true
            }
            let token = programmaticResizeToken

            lastMode = mode

            if window.titleVisibility != .hidden {
                window.titleVisibility = .hidden
            }
            if !window.titlebarAppearsTransparent {
                window.titlebarAppearsTransparent = true
            }
            if window.titlebarSeparatorStyle != .none {
                window.titlebarSeparatorStyle = .none
            }
            if !window.styleMask.contains(.fullSizeContentView) {
                window.styleMask.insert(.fullSizeContentView)
            }
            if mode == .full {
                if window.toolbar !== fullModeToolbar {
                    window.toolbar = fullModeToolbar
                }
                if window.toolbarStyle != .unifiedCompact {
                    window.toolbarStyle = .unifiedCompact
                }
            } else {
                if window.toolbar != nil {
                    window.toolbar = nil
                }
            }
            let wantsBackgroundDrag = (mode == .minimal)
            if window.isMovableByWindowBackground != wantsBackgroundDrag {
                window.isMovableByWindowBackground = wantsBackgroundDrag
            }
            let targetMinSize = mode == .minimal ? Self.minimalMinSize : Self.fullMinSize
            if window.minSize != targetMinSize {
                window.minSize = targetMinSize
            }

            guard isModeChange else { return }

            if !isFullScreen {
                let screen = window.screen ?? NSScreen.main
                let rawTarget = mode == .minimal ? savedMinimalSize : savedFullSize
                let targetSize = clamped(rawTarget, for: mode, on: screen)
                let current = window.frame

                var newOrigin = NSPoint(
                    x: current.origin.x,
                    y: current.maxY - targetSize.height
                )

                if let visible = screen?.visibleFrame {
                    if newOrigin.x + targetSize.width > visible.maxX {
                        newOrigin.x = max(visible.minX, visible.maxX - targetSize.width)
                    }
                    if newOrigin.x < visible.minX {
                        newOrigin.x = visible.minX
                    }
                    if newOrigin.y < visible.minY {
                        newOrigin.y = visible.minY
                    }
                    if newOrigin.y + targetSize.height > visible.maxY {
                        newOrigin.y = max(visible.minY, visible.maxY - targetSize.height)
                    }
                }

                let targetFrame = NSRect(origin: newOrigin, size: targetSize)
                window.setFrame(targetFrame, display: true, animate: animate)
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + (animate && !isFullScreen ? 0.35 : 0.05)) { [weak self] in
                guard let self, self.programmaticResizeToken == token else { return }
                self.isApplyingProgrammaticFrame = false
            }
        }

        private func clamped(_ size: NSSize, for mode: AppViewMode, on screen: NSScreen?) -> NSSize {
            let minS = mode == .minimal ? Self.minimalMinSize : Self.fullMinSize
            var width = max(minS.width, size.width)
            var height = max(minS.height, size.height)
            if let visible = screen?.visibleFrame {
                width = min(width, visible.width)
                height = min(height, visible.height)
            }
            return NSSize(width: width, height: height)
        }

        private static func keys(for mode: AppViewMode) -> (width: String, height: String) {
            ("aria2flow.windowSize.\(mode.rawValue).width", "aria2flow.windowSize.\(mode.rawValue).height")
        }

        private static func persist(size: NSSize, for mode: AppViewMode) {
            let k = keys(for: mode)
            UserDefaults.standard.set(Double(size.width), forKey: k.width)
            UserDefaults.standard.set(Double(size.height), forKey: k.height)
        }

        private static func loadSize(for mode: AppViewMode) -> NSSize? {
            let k = keys(for: mode)
            let w = UserDefaults.standard.double(forKey: k.width)
            let h = UserDefaults.standard.double(forKey: k.height)
            guard w > 0, h > 0 else { return nil }
            return NSSize(width: w, height: h)
        }
    }
}

/// Placed behind custom integrated titlebar rows so empty titlebar space keeps native macOS
/// window dragging AND handles double-clicking to zoom/fill (or minimize/ignore) according to
/// macOS System Settings (`AppleActionOnDoubleClick`).
struct WindowTitlebarDoubleClickArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        TitlebarDoubleClickNSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class TitlebarDoubleClickNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseUp(with event: NSEvent) {
            guard event.clickCount == 2, let window else {
                super.mouseUp(with: event)
                return
            }
            Self.performDoubleClickAction(on: window)
        }

        @MainActor
        private static func performDoubleClickAction(on window: NSWindow) {
            guard !window.styleMask.contains(.fullScreen) else { return }
            let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
            switch action {
            case "Minimize":
                window.performMiniaturize(nil)
            case "None":
                break
            default:
                // Covers "Maximize", macOS Sequoia+ "Fill", and unset default.
                window.performZoom(nil)
            }
        }
    }
}
