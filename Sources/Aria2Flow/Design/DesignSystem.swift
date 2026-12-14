import Aria2Core
import SwiftUI

enum FlowMotion {
    static let snappy = Animation.spring(response: 0.26, dampingFraction: 0.86)
    static let smooth = Animation.spring(response: 0.36, dampingFraction: 0.84)
    static let gentle = Animation.easeInOut(duration: 0.20)
}

enum FlowPalette {
    /// Unified single brand cobalt matching AppIcon (`#155EEF`, sRGB 0.082 / 0.369 / 0.937).
    static let accent = Color(.sRGB, red: 0.082, green: 0.369, blue: 0.937, opacity: 1.0)
    static let success = Color(red: 0.18, green: 0.74, blue: 0.48)
    static let warning = Color(red: 0.93, green: 0.62, blue: 0.16)
    static let danger = Color(red: 0.92, green: 0.28, blue: 0.30)

    static let hairline = Color.primary.opacity(0.08)
    static let subtleFill = Color.primary.opacity(0.035)
    static let hoverFill = Color.primary.opacity(0.06)

    static func statusColor(_ status: DownloadStatus, isSeeder: Bool = false) -> Color {
        switch status {
        case .active: return isSeeder ? success : accent
        case .waiting, .paused: return warning
        case .complete: return success
        case .error, .removed: return danger
        }
    }
}

/// Clean custom capsule progress track with smooth progress transitions and 0% idle CPU.
struct FlowProgressBar: View {
    let progress: Double
    let tint: Color
    let isActive: Bool
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            let clamped = min(1.0, max(0.0, progress))
            let fillWidth = max(clamped > 0 ? height : 0, geo.size.width * clamped)

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))

                Capsule()
                    .fill(tint)
                    .frame(width: fillWidth)
                    .animation(FlowMotion.smooth, value: clamped)
            }
        }
        .frame(height: height)
    }
}

/// Zero-MainActor-CPU status dot using a native Core Animation `CALayer` pulse
/// (avoids SwiftUI `.repeatForever` triggering 120Hz `NSWindow layoutIfNeeded` cycles).
struct PulseDot: View {
    let color: Color
    let isPulsing: Bool
    var size: CGFloat = 7

    var body: some View {
        ZStack {
            if isPulsing {
                CoreAnimationPulseRing(color: NSColor(color), size: size)
                    .frame(width: size * 2.2, height: size * 2.2)
            }
            Circle()
                .fill(color)
                .frame(width: size, height: size)
        }
        .frame(width: size * 2.2, height: size * 2.2)
    }
}

private struct CoreAnimationPulseRing: NSViewRepresentable {
    let color: NSColor
    let size: CGFloat

    func makeNSView(context: Context) -> PulseRingNSView {
        PulseRingNSView(color: color, dotSize: size)
    }

    func updateNSView(_ nsView: PulseRingNSView, context: Context) {
        nsView.update(color: color, dotSize: size)
    }

    final class PulseRingNSView: NSView {
        private let ringLayer = CALayer()
        private var dotSize: CGFloat

        init(color: NSColor, dotSize: CGFloat) {
            self.dotSize = dotSize
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = false
            ringLayer.backgroundColor = color.withAlphaComponent(0.38).cgColor
            ringLayer.cornerRadius = dotSize / 2
            layer?.addSublayer(ringLayer)
            startPulseAnimation()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            ringLayer.bounds = CGRect(x: 0, y: 0, width: dotSize, height: dotSize)
            ringLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
            ringLayer.cornerRadius = dotSize / 2
        }

        func update(color: NSColor, dotSize: CGFloat) {
            self.dotSize = dotSize
            ringLayer.backgroundColor = color.withAlphaComponent(0.38).cgColor
            ringLayer.cornerRadius = dotSize / 2
            if ringLayer.animation(forKey: "flowPulse") == nil {
                startPulseAnimation()
            }
        }

        private func startPulseAnimation() {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 1.0
            scale.toValue = 2.15

            let opacity = CABasicAnimation(keyPath: "opacity")
            opacity.fromValue = 0.7
            opacity.toValue = 0.0

            let group = CAAnimationGroup()
            group.animations = [scale, opacity]
            group.duration = 1.6
            group.repeatCount = .infinity
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            group.isRemovedOnCompletion = false
            ringLayer.add(group, forKey: "flowPulse")
        }
    }
}

/// Sliding glass pill segmented control powered by `matchedGeometryEffect`.
struct SlidingPillControl<Item: Hashable & Identifiable>: View {
    let items: [Item]
    @Binding var selection: Item
    let title: (Item) -> String
    @Namespace private var pillNS

    var body: some View {
        HStack(spacing: 2) {
            ForEach(items) { item in
                let isSelected = selection == item
                Button {
                    withAnimation(FlowMotion.snappy) {
                        selection = item
                    }
                } label: {
                    Text(title(item))
                        .font(.caption.weight(isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .padding(.horizontal, 8)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(.background)
                                    .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .strokeBorder(FlowPalette.hairline, lineWidth: 0.5)
                                    )
                                    .matchedGeometryEffect(id: "sliding-pill", in: pillNS)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// Tactile monochrome icon button with smooth hover pill & subtle press feedback.
struct QuietIconButton: View {
    let systemImage: String
    let helpText: String
    var roleColor: Color = .primary
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(isHovering ? roleColor : .secondary)
                .frame(width: 26, height: 26)
                .background(
                    isHovering ? Color.primary.opacity(0.09) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(ScalePressButtonStyle())
        .onHover { hovering in
            withAnimation(FlowMotion.gentle) {
                isHovering = hovering
            }
        }
        .help(helpText)
    }
}

struct ScalePressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1.0)
            .opacity(configuration.isPressed ? 0.8 : 1.0)
            .animation(.spring(response: 0.18, dampingFraction: 0.75), value: configuration.isPressed)
    }
}

/// Floating glass toast notification pill.
struct FloatingToastView: View {
    let message: String
    let isError: Bool
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(isError ? FlowPalette.danger : FlowPalette.success)
                .frame(width: 7, height: 7)
            Text(message)
                .font(.callout.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .padding(.leading, 4)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(
                    (isError ? FlowPalette.danger : Color.primary).opacity(0.18),
                    lineWidth: 0.75
                )
        )
        .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
    }
}

/// Clean card container used across Inspector and Onboarding views.
struct FlowCard<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FlowPalette.subtleFill, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(FlowPalette.hairline, lineWidth: 0.75)
        )
    }
}

/// Renders a crisp, Retina-sharp macOS template NSImage matching the dual-wave Aria2Flow brand mark.
enum MenuBarFlowIcon {
    @MainActor
    static let templateImage: NSImage = {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let cg = NSGraphicsContext.current?.cgContext else { return false }
            cg.setShouldAntialias(true)
            cg.setAllowsAntialiasing(true)
            cg.setStrokeColor(NSColor.black.cgColor)
            cg.setLineWidth(1.85)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            func wavePath(center: CGPoint, radius r: CGFloat, halfSpanDegrees: CGFloat) -> CGPath {
                let rad = halfSpanDegrees * .pi / 180.0
                let dx = r * cos((90 - halfSpanDegrees) * .pi / 180.0)
                let dy = r * sin((90 - halfSpanDegrees) * .pi / 180.0)

                let leftCenter = CGPoint(x: center.x - dx, y: center.y - dy)
                let rightCenter = CGPoint(x: center.x + dx, y: center.y + dy)

                let leftStart = (.pi / 2) + rad
                let leftEnd = (.pi / 2) - rad
                let rightStart = (3 * .pi / 2) - rad
                let rightEnd = (3 * .pi / 2) + rad

                let path = CGMutablePath()
                path.addArc(center: leftCenter, radius: r, startAngle: leftStart, endAngle: leftEnd, clockwise: true)
                path.addArc(center: rightCenter, radius: r, startAngle: rightStart, endAngle: rightEnd, clockwise: false)
                return path
            }

            let cx = rect.midX
            let cy = rect.midY
            let r: CGFloat = 3.65
            let vOff: CGFloat = 2.15
            let stagger: CGFloat = 0.55

            cg.addPath(wavePath(center: CGPoint(x: cx - stagger, y: cy + vOff), radius: r, halfSpanDegrees: 44))
            cg.strokePath()

            cg.addPath(wavePath(center: CGPoint(x: cx + stagger, y: cy - vOff), radius: r, halfSpanDegrees: 44))
            cg.strokePath()

            return true
        }
        image.isTemplate = true
        return image
    }()
}

/// Displays the real bundled macOS AppIcon cleanly inside Empty/Onboarding surfaces.
struct AppIconMarkView: View {
    var size: CGFloat = 64

    var body: some View {
        Group {
            if let img = NSApp.applicationIconImage {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .antialiased(true)
            } else {
                RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
                    .fill(FlowPalette.accent)
                    .overlay {
                        Image(systemName: "arrow.down")
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.18), radius: 12, y: 6)
    }
}
