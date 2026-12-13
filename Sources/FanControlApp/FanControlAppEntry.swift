import AppKit
import FanControlContracts
import FanControlCore
import FanControlUI
import SwiftUI

@MainActor
final class AppContainer {
    static let shared = AppContainer()

    let service: LiveFanControlService
    let viewModel: FanControlViewModel

    private init() {
        let liveService = LiveFanControlService()
        self.service = liveService
        self.viewModel = FanControlViewModel(service: liveService)
    }
}

@MainActor
final class FanControlAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        let showDockIcon = AppContainer.shared.viewModel.preferences.showDockIcon
        applyActivationPolicy(showDockIcon: showDockIcon)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let service = AppContainer.shared.service
        Task { @MainActor in
            await service.stopAndRestoreIfNeeded()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applyActivationPolicy(showDockIcon: Bool) {
        let desired: NSApplication.ActivationPolicy = showDockIcon ? .regular : .accessory
        if NSApp.activationPolicy() != desired {
            NSApp.setActivationPolicy(desired)
        }
    }
}

@main
struct FanControlAppEntry: App {
    @NSApplicationDelegateAdaptor(FanControlAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

    private let container = AppContainer.shared

    var body: some Scene {
        Window("FanControl", id: "dashboard") {
            FanControlDashboardView(viewModel: container.viewModel)
                .onChange(of: container.viewModel.preferences.showDockIcon) { _, showDockIcon in
                    appDelegate.applyActivationPolicy(showDockIcon: showDockIcon)
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 1080, height: 720)
        .windowResizability(.contentMinSize)

        MenuBarExtra {
            FanControlMenuBarPopover(viewModel: container.viewModel) {
                openDashboardWindow()
            }
        } label: {
            FanControlMenuBarLabel(viewModel: container.viewModel)
                .onChange(of: container.viewModel.preferences.showDockIcon) { _, showDockIcon in
                    appDelegate.applyActivationPolicy(showDockIcon: showDockIcon)
                }
        }
        .menuBarExtraStyle(.window)
    }

    @MainActor
    private func openDashboardWindow() {
        NSApp.activate()
        openWindow(id: "dashboard")
        for window in NSApp.windows where window.identifier?.rawValue == "dashboard" || window.title == "FanControl" {
            window.makeKeyAndOrderFront(nil)
        }
    }
}
