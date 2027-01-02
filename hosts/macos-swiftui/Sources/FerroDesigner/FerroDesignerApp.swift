import SwiftUI
import AppKit
import FerroDesignerKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var onWillTerminate: (() -> Void)?
    private var sigtermSource: DispatchSourceSignal?
    private var sigintSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        installSignalHandlers()
        NSApp.setActivationPolicy(.regular)
        guard StudioLaunch.comesToFront() else {
            DispatchQueue.main.async { NSApp.windows.forEach { $0.orderBack(nil) } }
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            for window in NSApp.windows {
                window.makeKeyAndOrderFront(nil)
            }
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        onWillTerminate?()
        LiveRepoSessionManager.terminateAllRegisteredSync()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func installSignalHandlers() {
        signal(SIGTERM, SIG_IGN)
        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term.setEventHandler { [weak self] in
            self?.onWillTerminate?()
            LiveRepoSessionManager.terminateAllRegisteredSync()
            exit(0)
        }
        term.resume()
        sigtermSource = term

        signal(SIGINT, SIG_IGN)
        let intr = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        intr.setEventHandler { [weak self] in
            self?.onWillTerminate?()
            LiveRepoSessionManager.terminateAllRegisteredSync()
            exit(0)
        }
        intr.resume()
        sigintSource = intr
    }
}

@main
struct FerroDesignerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = StudioStore()

    init() {
        BrandAssets.registerFonts()
    }

    private func refreshAppearance() {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let workspace = NSWorkspace.shared
        store.sharedPalette = try? SharedThemeHome.configured?.palette(
            systemDark: dark, highContrast: workspace.accessibilityDisplayShouldIncreaseContrast,
            reducedMotion: workspace.accessibilityDisplayShouldReduceMotion
        )
    }

    var body: some Scene {
        WindowGroup(BuildIdentity.name) {
            StudioShellView(store: store)
                .frame(minWidth: WorkspaceLayoutState.minWindowWidth, minHeight: WorkspaceLayoutState.minWindowHeight)
                .preferredColorScheme(store.activePalette.isDark ? .dark : .light)
                .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)) { _ in
                    refreshAppearance()
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    refreshAppearance()
                }
                .onAppear {
                    refreshAppearance()
                    let capturedStore = store
                    appDelegate.onWillTerminate = { [weak capturedStore] in
                        capturedStore?.stopWorkspaceWatcher()
                        capturedStore?.stopToolBridge()
                        capturedStore?.stopLiveRepoPreviewSync()
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    store.stopWorkspaceWatcher()
                    store.stopToolBridge()
                    store.stopLiveRepoPreviewSync()
                }
                .task {
                    store.specimenRenderer = { [weak store] ds, lightMode in
                        store.flatMap { ReleaseSpecimenRenderer.png(for: ds, palette: $0.activePalette, lightMode: lightMode) }
                    }
                    await store.bootstrap(servingTools: true)
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1360, height: 860)
        .commands {
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { store.undo() }
                    .keyboardShortcut("z", modifiers: [.command])
                    .disabled(!store.canUndo)
                Button("Redo") { store.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                    .disabled(!store.canRedo)
            }
            CommandGroup(replacing: .saveItem) {
                Button("Save Design System") { store.saveActiveDesignSystemToDisk() }
                    .keyboardShortcut("s", modifiers: [.command])
                    .disabled(store.activeDesignSystem == nil)
            }
            CommandMenu("Studio") {
                Button("Projects") { store.navigate(to: .projects) }
                    .keyboardShortcut("1", modifiers: [.command])
                Button("Design System") { store.navigate(to: .designSystem) }
                    .keyboardShortcut("2", modifiers: [.command])
                Button("App Designer") { store.navigate(to: .appDesigner) }
                    .keyboardShortcut("3", modifiers: [.command])
                Button("Asset Forge") { store.navigate(to: .assetForge) }
                    .keyboardShortcut("4", modifiers: [.command])
                Button("Brand") { store.navigate(to: .brand) }
                    .keyboardShortcut("5", modifiers: [.command])
                Button("Knowledge") { store.navigate(to: .knowledge) }
                    .keyboardShortcut("6", modifiers: [.command])
                Divider()
                Button("Refresh Harnesses") {
                    Task { await store.refreshHarnesses() }
                }
                .keyboardShortcut("r", modifiers: [.command])
                Button("Toggle Assistant Drawer") {
                    withAnimation(.easeOut(duration: 0.2)) {
                        store.aiDrawerOpen.toggle()
                    }
                }
                .keyboardShortcut("k", modifiers: [.command])
            }
        }
    }
}
