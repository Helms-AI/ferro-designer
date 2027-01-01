import AppKit
import SwiftUI

/// Centers the window's close, minimize and zoom buttons in the top bar, as in every Ferro app.
struct TitlebarChromeConfigurator: NSViewRepresentable {
    let barHeight: CGFloat

    func makeCoordinator() -> Coordinator {
        Coordinator(barHeight: barHeight)
    }

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        DispatchQueue.main.async {
            if let window = view.window {
                context.coordinator.attach(to: window)
            }
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.barHeight = barHeight
        DispatchQueue.main.async {
            if let window = nsView.window {
                context.coordinator.attach(to: window)
            }
        }
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.detachObservers()
    }

    @MainActor
    final class Coordinator: NSObject {
        var barHeight: CGFloat
        private weak var window: NSWindow?
        private weak var observedTitlebarContainer: NSView?
        private var observers: [NSObjectProtocol] = []
        private var isUpdating = false

        init(barHeight: CGFloat) {
            self.barHeight = barHeight
            super.init()
        }

        func attach(to window: NSWindow) {
            if self.window !== window {
                detachObservers()
                self.window = window
                window.styleMask.insert(.fullSizeContentView)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .hidden
                window.isMovableByWindowBackground = false

                let center = NotificationCenter.default
                let names: [Notification.Name] = [
                    NSWindow.didResizeNotification,
                    NSWindow.didEndLiveResizeNotification,
                    NSWindow.didBecomeKeyNotification,
                    NSWindow.didResignKeyNotification,
                    NSWindow.didExitFullScreenNotification,
                ]
                for name in names {
                    let obs = center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                        Task { @MainActor in
                            self?.applyLayout()
                        }
                    }
                    observers.append(obs)
                }
            }

            if let closeButton = window.standardWindowButton(.closeButton),
               let titlebarContainer = closeButton.superview?.superview,
               observedTitlebarContainer !== titlebarContainer {
                observedTitlebarContainer = titlebarContainer
                titlebarContainer.postsFrameChangedNotifications = true
                let obs = NotificationCenter.default.addObserver(
                    forName: NSView.frameDidChangeNotification,
                    object: titlebarContainer,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor in
                        self?.applyLayout()
                    }
                }
                observers.append(obs)
            }

            applyLayout()
        }

        func detachObservers() {
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers.removeAll()
            observedTitlebarContainer = nil
        }

        private func applyLayout() {
            guard !isUpdating, let window else { return }
            guard let closeBtn = window.standardWindowButton(.closeButton),
                  let minBtn = window.standardWindowButton(.miniaturizeButton),
                  let zoomBtn = window.standardWindowButton(.zoomButton),
                  let titlebarView = closeBtn.superview,
                  let titlebarContainer = titlebarView.superview,
                  let parent = titlebarContainer.superview else {
                return
            }

            isUpdating = true
            defer { isUpdating = false }

            let targetY = parent.isFlipped ? 0 : (parent.bounds.height - barHeight)
            let desiredContainerFrame = NSRect(
                x: 0,
                y: targetY,
                width: parent.bounds.width,
                height: barHeight
            )
            if abs(titlebarContainer.frame.origin.y - desiredContainerFrame.origin.y) > 0.5 ||
                abs(titlebarContainer.frame.size.height - desiredContainerFrame.size.height) > 0.5 ||
                abs(titlebarContainer.frame.size.width - desiredContainerFrame.size.width) > 0.5 {
                titlebarContainer.frame = desiredContainerFrame
            }

            let desiredTitlebarBounds = titlebarContainer.bounds
            if abs(titlebarView.frame.size.width - desiredTitlebarBounds.width) > 0.5 ||
                abs(titlebarView.frame.size.height - desiredTitlebarBounds.height) > 0.5 ||
                abs(titlebarView.frame.origin.x) > 0.5 ||
                abs(titlebarView.frame.origin.y) > 0.5 {
                titlebarView.frame = desiredTitlebarBounds
            }

            let buttonPositions: [(NSButton, CGFloat)] = [
                (closeBtn, 14),
                (minBtn, 34),
                (zoomBtn, 54),
            ]
            for (btn, x) in buttonPositions {
                let y = round((titlebarView.bounds.height - btn.frame.height) / 2.0)
                if abs(btn.frame.origin.x - x) > 0.5 || abs(btn.frame.origin.y - y) > 0.5 {
                    btn.setFrameOrigin(NSPoint(x: x, y: y))
                }
            }
        }
    }
}
