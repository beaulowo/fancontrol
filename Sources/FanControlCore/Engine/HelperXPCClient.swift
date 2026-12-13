import FanControlContracts
import Foundation
import ServiceManagement
import Synchronization

private struct HelperError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

final class ReplyGate: Sendable {
    private let pending: Mutex<CheckedContinuation<Void, Error>?>
    init(_ continuation: CheckedContinuation<Void, Error>) { pending = Mutex(continuation) }
    func finish(_ success: Bool, _ message: String?) {
        let continuation = pending.withLock { value in
            defer { value = nil }
            return value
        }
        if success {
            continuation?.resume()
        } else {
            continuation?.resume(throwing: HelperError(message: message ?? "팬 제어 도우미 연결 실패"))
        }
    }
}

@MainActor struct HelperXPCClient {
    private let daemon = SMAppService.daemon(plistName: FanControlConstants.helperDaemonPlistName)

    nonisolated static func bundleHasHelperFiles(in bundleURL: URL = Bundle.main.bundleURL) -> Bool {
        let fm = FileManager.default
        let plistPath = bundleURL.appending(
            path: "Contents/Library/LaunchDaemons/\(FanControlConstants.helperDaemonPlistName)"
        ).path
        let helperPath = bundleURL.appending(path: "Contents/MacOS/FanControlHelper").path
        return fm.fileExists(atPath: plistPath) && fm.fileExists(atPath: helperPath)
    }

    nonisolated static func mapStatus(
        _ rawStatus: SMAppService.Status,
        bundleHasHelperFiles: Bool
    ) -> HelperStatus {
        switch rawStatus {
        case .enabled:
            .enabled
        case .notRegistered:
            .notRegistered
        case .requiresApproval:
            .requiresApproval
        case .notFound:
            bundleHasHelperFiles
                ? .notRegistered
                : .unavailable("앱 번들 내부에 팬 제어 도우미가 없습니다.")
        @unknown default:
            .unavailable("팬 제어 도우미 상태를 확인할 수 없습니다.")
        }
    }

    var status: HelperStatus {
        Self.mapStatus(daemon.status, bundleHasHelperFiles: Self.bundleHasHelperFiles())
    }

    func register() throws {
        do {
            try daemon.register()
        } catch {
            // macOS often throws Operation not permitted while recording the daemon as requiresApproval.
            let current = daemon.status
            if current == .requiresApproval || current == .enabled {
                return
            }
            throw error
        }
    }
    func unregister() async throws { try await daemon.unregister() }
    func openSettings() { SMAppService.openSystemSettingsLoginItems() }
    var loginEnabled: Bool { SMAppService.mainApp.status == .enabled }
    func setLogin(_ enabled: Bool) throws {
        if enabled == loginEnabled { return }
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }

    typealias Reply = @Sendable (Bool, String?) -> Void
    private func request(_ invoke: (FanControlHelperXPCProtocol, @escaping Reply) -> Void)
        async throws
    {
        let connection = NSXPCConnection(
            machServiceName: FanControlConstants.helperMachServiceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: FanControlHelperXPCProtocol.self)
        defer { connection.invalidate() }
        try await withCheckedThrowingContinuation { continuation in
            let gate = ReplyGate(continuation)
            connection.invalidationHandler = { gate.finish(false, nil) }
            connection.interruptionHandler = { gate.finish(false, nil) }
            connection.resume()
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
                gate.finish(false, "팬 제어 도우미 응답 시간 초과")
            }
            let proxy = connection.remoteObjectProxyWithErrorHandler {
                gate.finish(false, $0.localizedDescription)
            }
            guard let service = proxy as? FanControlHelperXPCProtocol else {
                gate.finish(false, nil)
                return
            }
            invoke(service) { gate.finish($0, $1) }
        }
    }
    func set(_ index: Int, rpm: Double?) async throws {
        try await request { service, reply in
            if let rpm {
                service.setFanManual(fanIndex: index, targetRPM: rpm, reply: reply)
            } else {
                service.setFanAuto(fanIndex: index, reply: reply)
            }
        }
    }
    func restore() async throws { try await request { $0.restoreAllFansAuto(reply: $1) } }
    func heartbeat(_ safety: SafetyConfig, peak: Double) async throws {
        try await request { service, reply in
            service.sendHeartbeat(
                watchdogTimeoutSeconds: safety.watchdogTimeoutSeconds, peakTempC: peak,
                emergencyThresholdC: safety.emergencyThresholdC,
                emergencyEnabled: safety.emergencyOverrideEnabled
            ) { ok, _, error in reply(ok, error) }
        }
    }
}
