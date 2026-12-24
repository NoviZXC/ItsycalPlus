//
//  Updater.swift
//  ItsycalPlus
//

import AppKit
import Sparkle

/// Looks for new versions on GitHub, and installs them, with Sparkle. It only
/// connects if the user allows it. Sparkle only installs updates signed with
/// the private key that matches SUPublicEDKey in Info.plist.
@MainActor @Observable
final class Updater: NSObject {
    static let shared = Updater()

    /// A new version that's waiting for the user, or to be installed.
    private(set) var newVersion: String?
    private(set) var checksAutomatically = false
    private(set) var installsAutomatically = false
    private(set) var canCheck = false

    /// Whether the app can close and open again without the user noticing.
    @ObservationIgnored var isIdle: () -> Bool = { false }
    @ObservationIgnored private var install: (() -> Void)?
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var observations: [NSKeyValueObservation] = []

    func start() {
        guard controller == nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        self.controller = controller
        let update: @Sendable () -> Void = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.reload() } }
        }
        observations = [
            controller.updater.observe(\.automaticallyChecksForUpdates) { _, _ in update() },
            controller.updater.observe(\.automaticallyDownloadsUpdates) { _, _ in update() },
            controller.updater.observe(\.canCheckForUpdates) { _, _ in update() },
        ]
        reload()
    }

    private func reload() {
        guard let updater = controller?.updater else { return }
        checksAutomatically = updater.automaticallyChecksForUpdates
        installsAutomatically = updater.automaticallyDownloadsUpdates
        canCheck = updater.canCheckForUpdates
    }

    func setChecksAutomatically(_ checks: Bool) {
        controller?.updater.automaticallyChecksForUpdates = checks
        reload()
    }

    func setInstallsAutomatically(_ installs: Bool) {
        controller?.updater.automaticallyDownloadsUpdates = installs
        reload()
    }

    /// Looks for a new version now, or shows the one that was found. If it
    /// was already downloaded, installs it.
    func check() {
        if let install { install() } else { controller?.checkForUpdates(nil) }
    }

    /// Installs an update that was downloaded automatically. Sparkle would
    /// wait for the app to quit, but a menu bar app rarely does.
    func installIfIdle() {
        guard let install, checksAutomatically, installsAutomatically, isIdle() else { return }
        install()
    }
}

extension Updater: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        install = immediateInstallHandler
        newVersion = item.displayVersionString
        return true
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        // It can't be installed anymore, for example because it failed.
        install = nil
        newVersion = nil
    }
}

extension Updater: @MainActor SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Unless the app was just opened or nobody is using the Mac, Sparkle's
    /// window would open behind the others. Show the update in the panel.
    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        immediateFocus
    }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        newVersion = handleShowingUpdate ? nil : update.displayVersionString
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        newVersion = nil
    }

    func standardUserDriverWillFinishUpdateSession() {
        newVersion = nil
    }
}
