import AppKit
import SwiftUI

/// Coordinates smooth native NSWindow resizing & titlebar polish when switching between Minimal and Full Review modes.
struct WindowModeConfigurator: NSViewRepresentable {
    let mode: AppViewMode

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                context.coordinator.apply(mode: mode, to: window, animate: false)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = nsView.window {
                context.coordinator.apply(mode: mode, to: window, animate: true)
            }
        }
    }

    @MainActor
    final class Coordinator {
        private var lastMode: AppViewMode?
        private var savedMinimalSize = NSSize(width: 420, height: 320)
        private var savedFullSize = NSSize(width: 1040, height: 640)

        func apply(mode: AppViewMode, to window: NSWindow, animate: Bool) {
            if let prev = lastMode, prev != mode {
                // Save current size for the mode we're leaving
                if prev == .minimal {
                    savedMinimalSize = window.frame.size
                } else {
                    savedFullSize = window.frame.size
                }
            }

            let isModeChange = (lastMode != mode)
            lastMode = mode

            window.isMovableByWindowBackground = (mode == .minimal)
            window.minSize = mode == .minimal
                ? NSSize(width: 360, height: 240)
                : NSSize(width: 840, height: 520)

            guard isModeChange else { return }

            let targetSize = mode == .minimal ? savedMinimalSize : savedFullSize
            let current = window.frame

            // Anchor top-left corner so expanding/collapsing feels grounded
            var newOrigin = NSPoint(
                x: current.origin.x,
                y: current.maxY - targetSize.height
            )

            // Keep inside visible screen bounds
            if let screen = window.screen ?? NSScreen.main {
                let visible = screen.visibleFrame
                if newOrigin.x + targetSize.width > visible.maxX {
                    newOrigin.x = max(visible.minX, visible.maxX - targetSize.width)
                }
                if newOrigin.y < visible.minY {
                    newOrigin.y = visible.minY
                }
            }

            let targetFrame = NSRect(origin: newOrigin, size: targetSize)
            window.setFrame(targetFrame, display: true, animate: animate)
        }
    }
}
