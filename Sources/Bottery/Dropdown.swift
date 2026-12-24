import Combine
import SwiftUI

@MainActor
final class Dropdown: NSPanel {
    private let openings = PassthroughSubject<Void, Never>()
    private var anchor = NSPoint.zero
    private var outsideClick: Any?
    private var onDismiss: (() -> Void)?
    private let gap: CGFloat = 6

    override var canBecomeKey: Bool { true }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, let editor = firstResponder as? NSTextView, editor.isFieldEditor,
           !editor.visibleRect.contains(editor.convert(event.locationInWindow, from: nil)) {
            makeFirstResponder(nil)
        }
        super.sendEvent(event)
    }

    init(monitor: Monitor) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        level = .floating
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let host = NSHostingController(rootView: Dashboard(monitor: monitor, openings: openings)
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { [weak self] size in
                // Resizing during layout lets AppKit apply the height change twice to the glass.
                DispatchQueue.main.async { self?.resize(to: size) }
            }
            // Keep the header fixed while the panel still has the previous view's height.
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top))
        let initialSize = host.view.intrinsicContentSize
        host.sizingOptions = []
        let container = NSViewController()
        container.addChild(host)
        container.view = backdrop(for: host.view)
        host.view.frame = container.view.bounds
        host.view.autoresizingMask = [.width, .height]
        contentViewController = container
        setContentSize(initialSize)
    }

    private func backdrop(for content: NSView) -> NSView {
        let radius: CGFloat = 18
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = radius
            glass.contentView = content
            // The key panel's shadow follows the backing layer, even when the glass itself is rounded.
            glass.wantsLayer = true
            glass.layer?.cornerCurve = .continuous
            glass.layer?.cornerRadius = radius
            glass.layer?.masksToBounds = true
            return glass
        }
        #endif
        let blur = NSVisualEffectView()
        blur.material = .menu
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = radius
        blur.layer?.masksToBounds = true
        blur.addSubview(content)
        return blur
    }

    func show(below statusButton: NSStatusBarButton, togglesOnMouseUp: Bool = false, onDismiss: @escaping () -> Void) {
        guard let buttonWindow = statusButton.window, let screen = buttonWindow.screen else { return onDismiss() }
        self.onDismiss = onDismiss
        let button = buttonWindow.frame
        let bounds = screen.visibleFrame.insetBy(dx: gap, dy: 0)
        let x = min(max(button.midX - frame.width / 2, bounds.minX), bounds.maxX - frame.width)
        anchor = NSPoint(x: x.rounded(), y: button.minY - gap)
        setFrameTopLeftPoint(anchor)
        makeKeyAndOrderFront(nil)
        openings.send()
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let toggleWindow = togglesOnMouseUp ? buttonWindow : nil
        outsideClick = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self, weak toggleWindow] event in
            self?.handleOutsideClick(event, button: toggleWindow?.frame)
        }
    }

    func handleOutsideClick(_ event: NSEvent, button: NSRect?) {
        // macOS delivers clicks in the system file picker to the global event monitor.
        if NSApp.modalWindow is NSOpenPanel { return }
        // Only the legacy button action will toggle the panel again on mouse-up.
        let point = event.window?.convertPoint(toScreen: event.locationInWindow) ?? event.locationInWindow
        if event.type == .leftMouseDown, button?.contains(point) == true { return }
        orderOut(nil)
    }

    private func resize(to size: CGSize) {
        guard size != frame.size else { return }
        let origin = NSPoint(x: anchor.x, y: anchor.y - size.height)
        setFrame(NSRect(origin: origin, size: size), display: true)
        invalidateShadow()
    }

    override func orderOut(_ sender: Any?) {
        if let outsideClick { NSEvent.removeMonitor(outsideClick) }
        outsideClick = nil
        let dismiss = onDismiss
        onDismiss = nil
        super.orderOut(sender)
        dismiss?()
    }

    override func cancelOperation(_ sender: Any?) {
        orderOut(sender)
    }
}
