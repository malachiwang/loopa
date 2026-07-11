import AppKit
import SwiftUI

/// The widget chrome: a borderless floating panel below the menu-bar icon —
/// rounded rectangle, blur material, shadow, and crucially no NSPopover
/// speech-bubble nub. Behaves like a normal menu-bar utility: toggles from
/// the status item, closes on outside clicks, can take keyboard focus for
/// the token field.
final class WidgetPanel: NSPanel, NSWindowDelegate {
    private var globalClickMonitor: Any?
    private var localEventMonitor: Any?
    private var anchorTopLeft: NSPoint = .zero

    /// Set while a system dialog (file picker) is open so losing key status
    /// doesn't close the panel out from under the user.
    static var holdOpen = false

    init(rootView: AnyView) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        // SwiftUI intrinsic-size changes must not trigger a second AppKit
        // window animation; the panel stays top-pinned and resizes instantly.
        animationBehavior = .none
        delegate = self
        contentViewController = NSHostingController(rootView: PanelChrome(content: rootView))
    }

    override var canBecomeKey: Bool { true }

    var isPresented: Bool { isVisible }

    func present(relativeTo statusButton: NSStatusBarButton) {
        layoutIfNeeded()
        guard let buttonWindow = statusButton.window, let screen = buttonWindow.screen ?? NSScreen.main else { return }
        let buttonFrame = buttonWindow.convertToScreen(statusButton.convert(statusButton.bounds, to: nil))
        let size = frame.size
        var x = buttonFrame.midX - size.width / 2
        x = min(max(x, screen.visibleFrame.minX + 8), screen.visibleFrame.maxX - size.width - 8)
        anchorTopLeft = NSPoint(x: x, y: buttonFrame.minY - 6)
        setFrameTopLeftPoint(anchorTopLeft)
        makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        startMonitors()
    }

    func dismiss() {
        stopMonitors()
        orderOut(nil)
    }

    /// Losing key status (clicking another app's window, cmd-tab) closes the
    /// panel like any menu-bar utility — unless a file picker we spawned is up.
    func windowDidResignKey(_ notification: Notification) {
        guard !Self.holdOpen else { return }
        dismiss()
    }

    /// SwiftUI content growing (disclosure groups) resizes the window from
    /// its bottom-left origin; re-pin the top so it grows downward instead
    /// of climbing into the menu bar.
    func windowDidResize(_ notification: Notification) {
        guard isVisible, anchorTopLeft != .zero else { return }
        setFrameTopLeftPoint(anchorTopLeft)
    }

    /// Monitors live only while the panel is open; both are torn down on
    /// dismiss, so repeated open/close cycles can't leak them.
    private func startMonitors() {
        stopMonitors()
        // Clicks in OTHER apps (desktop, other windows) close the panel.
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard WidgetPanel.holdOpen == false else { return }
            self?.dismiss()
        }
        // Inside our own app: Escape closes; clicks stay local (clicks inside
        // the panel hit the panel's window and are left alone).
        localEventMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                if event.keyCode == 53 { // Escape
                    self.dismiss()
                    return nil
                }
                return event
            }
            // A mouse click routed to some other window of this app.
            if event.window !== self, !Self.holdOpen {
                self.dismiss()
            }
            return event
        }
    }

    private func stopMonitors() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let monitor = localEventMonitor {
            NSEvent.removeMonitor(monitor)
            localEventMonitor = nil
        }
    }
}

/// Rounded blur-material wrapper around the widget content.
private struct PanelChrome: View {
    let content: AnyView

    var body: some View {
        content
            .background(VisualEffectBackground())
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
            )
            .padding(1)
    }
}

private struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}
