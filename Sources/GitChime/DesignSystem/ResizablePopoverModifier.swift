import AppKit
import GitChimeCore
import SwiftUI

enum GCScreenMetrics {
    @MainActor
    static func fallbackVisibleSize() -> CGSize? {
        let mouseLocation = NSEvent.mouseLocation
        if let screenUnderMouse = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) }) {
            return screenUnderMouse.visibleFrame.size
        }
        return NSScreen.main?.visibleFrame.size
    }
}

private final class GCWindowScreenObserverNSView: NSView {
    var onScreenSizeChange: ((CGSize) -> Void)?
    private weak var observedWindow: NSWindow?
    private var lastReportedSize: CGSize?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let previous = observedWindow {
            NotificationCenter.default.removeObserver(
                self,
                name: NSWindow.didChangeScreenNotification,
                object: previous
            )
            observedWindow = nil
        }

        guard let window else { return }
        observedWindow = window
        reportScreenSize(for: window)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowScreenDidChange(_:)),
            name: NSWindow.didChangeScreenNotification,
            object: window
        )
    }

    @objc private func handleWindowScreenDidChange(_ notification: Notification) {
        guard let window = notification.object as? NSWindow ?? self.window else { return }
        reportScreenSize(for: window)
    }

    private func reportScreenSize(for window: NSWindow) {
        let size = window.screen?.visibleFrame.size ?? GCScreenMetrics.fallbackVisibleSize()
        guard let size, size != lastReportedSize else { return }
        lastReportedSize = size
        DispatchQueue.main.async { [weak self] in
            self?.onScreenSizeChange?(size)
        }
    }
}

private struct GCWindowScreenObserver: NSViewRepresentable {
    let onScreenSizeChange: (CGSize) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = GCWindowScreenObserverNSView()
        view.onScreenSizeChange = onScreenSizeChange
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if let observerView = nsView as? GCWindowScreenObserverNSView {
            observerView.onScreenSizeChange = onScreenSizeChange
        }
    }
}

private struct ActiveResizeDrag: Equatable {
    let axis: PopoverResizeAxis
    let startScreenPoint: NSPoint
    let startDisplaySize: PopoverDimensions
    let liveCustomSize: PopoverCustomSize
}

struct GCResizablePopoverModifier: ViewModifier {
    @Binding var customWidth: Double?
    @Binding var customHeight: Double?

    @State private var visibleScreenSize: CGSize?
    @State private var currentDrag: ActiveResizeDrag?
    @GestureState private var isGestureActive = false

    private let edgeThickness: CGFloat = 6
    private let cornerSize: CGFloat = 14

    private var currentScreenSize: CGSize? {
        visibleScreenSize ?? GCScreenMetrics.fallbackVisibleSize()
    }

    private var resolvedDimensions: PopoverDimensions {
        let screenW = currentScreenSize.map { Double($0.width) }
        let screenH = currentScreenSize.map { Double($0.height) }

        let effectiveCustomWidth = (isGestureActive ? currentDrag?.liveCustomSize.width : nil) ?? customWidth
        let effectiveCustomHeight = (isGestureActive ? currentDrag?.liveCustomSize.height : nil) ?? customHeight

        return PopoverSizePolicy.resolvedSize(
            customWidth: effectiveCustomWidth,
            customHeight: effectiveCustomHeight,
            visibleScreenWidth: screenW,
            visibleScreenHeight: screenH
        )
    }

    func body(content: Content) -> some View {
        let dimensions = resolvedDimensions
        content
            .frame(width: CGFloat(dimensions.width), height: CGFloat(dimensions.height))
            .background {
                GCWindowScreenObserver { newSize in
                    visibleScreenSize = newSize
                }
                .allowsHitTesting(false)
            }
            .onChange(of: isGestureActive) { active in
                if !active {
                    currentDrag = nil
                }
            }
            .overlay(alignment: .leading) {
                edgeHandle(.leading)
                    .frame(width: edgeThickness)
                    .padding(.vertical, cornerSize)
            }
            .overlay(alignment: .trailing) {
                edgeHandle(.trailing)
                    .frame(width: edgeThickness)
                    .padding(.vertical, cornerSize)
            }
            .overlay(alignment: .bottom) {
                edgeHandle(.bottom)
                    .frame(height: edgeThickness)
                    .padding(.horizontal, cornerSize)
            }
            .overlay(alignment: .bottomLeading) {
                edgeHandle(.bottomLeading)
                    .frame(width: cornerSize, height: cornerSize)
            }
            .overlay(alignment: .bottomTrailing) {
                ZStack(alignment: .bottomTrailing) {
                    resizeGripIndicator
                        .padding(3.5)
                        .allowsHitTesting(false)

                    edgeHandle(.bottomTrailing)
                        .onTapGesture(count: 2) {
                            resetToAutoSize()
                        }
                        .help("드래그하여 창 크기 조절 · 더블클릭 시 모니터 맞춤 자동 크기")
                }
                .frame(width: cornerSize + 4, height: cornerSize + 4)
            }
    }

    private var resizeGripIndicator: some View {
        Canvas { context, size in
            var path = Path()
            let offsets: [CGFloat] = [3, 6.5, 10]
            for offset in offsets {
                path.move(to: CGPoint(x: size.width - offset, y: size.height))
                path.addLine(to: CGPoint(x: size.width, y: size.height - offset))
            }
            context.stroke(path, with: .color(GCColor.textTertiary.opacity(0.55)), lineWidth: 1.1)
        }
        .frame(width: 11, height: 11)
    }

    private func cursor(for axis: PopoverResizeAxis) -> NSCursor {
        switch axis {
        case .leading, .trailing:
            return .resizeLeftRight
        case .bottom:
            return .resizeUpDown
        case .bottomLeading, .bottomTrailing:
            return .crosshair
        }
    }

    private func edgeHandle(_ axis: PopoverResizeAxis) -> some View {
        let edgeCursor = cursor(for: axis)
        return Color.clear
            .contentShape(Rectangle())
            .gcCursor(edgeCursor)
            .gesture(
                DragGesture(minimumDistance: 1)
                    .updating($isGestureActive) { _, state, _ in
                        state = true
                    }
                    .onChanged { _ in
                        let currentPoint = NSEvent.mouseLocation
                        let startPoint: NSPoint
                        let startSize: PopoverDimensions

                        if let existing = currentDrag, existing.axis == axis {
                            startPoint = existing.startScreenPoint
                            startSize = existing.startDisplaySize
                        } else {
                            startPoint = currentPoint
                            startSize = resolvedDimensions
                        }

                        let dx = Double(currentPoint.x - startPoint.x)
                        let dy = Double(startPoint.y - currentPoint.y)
                        let screenW = currentScreenSize.map { Double($0.width) }
                        let screenH = currentScreenSize.map { Double($0.height) }

                        let updatedCustom = PopoverSizePolicy.applyDrag(
                            axis: axis,
                            deltaX: dx,
                            deltaY: dy,
                            startDisplaySize: startSize,
                            existingCustom: PopoverCustomSize(width: customWidth, height: customHeight),
                            visibleScreenWidth: screenW,
                            visibleScreenHeight: screenH
                        )

                        currentDrag = ActiveResizeDrag(
                            axis: axis,
                            startScreenPoint: startPoint,
                            startDisplaySize: startSize,
                            liveCustomSize: updatedCustom
                        )
                    }
                    .onEnded { _ in
                        defer { currentDrag = nil }
                        guard let finalDrag = currentDrag else { return }
                        if axis.adjustsWidth, let w = finalDrag.liveCustomSize.width {
                            customWidth = AppSettings.clampPopoverWidth(w)
                        }
                        if axis.adjustsHeight, let h = finalDrag.liveCustomSize.height {
                            customHeight = AppSettings.clampPopoverHeight(h)
                        }
                    }
            )
    }

    private func resetToAutoSize() {
        customWidth = nil
        customHeight = nil
    }
}

extension View {
    func gcResizablePopover(width: Binding<Double?>, height: Binding<Double?>) -> some View {
        modifier(GCResizablePopoverModifier(customWidth: width, customHeight: height))
    }
}
