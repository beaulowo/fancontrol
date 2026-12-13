import FanControlContracts
import FanControlCore
import Foundation
import Synchronization

final class HelperService: NSObject, NSXPCListenerDelegate, FanControlHelperXPCProtocol, Sendable {
    private let smc: SMCClient
    private let watchdog = Mutex(WatchdogController())
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    init(smc: SMCClient) { self.smc = smc }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection)
        -> Bool
    {
        connection.setCodeSigningRequirement(
            "anchor apple generic and identifier \"\(FanControlConstants.bundleIdentifier)\" and certificate leaf[subject.OU] = \"\(FanControlConstants.teamIdentifier)\""
        )
        connection.exportedInterface = NSXPCInterface(with: FanControlHelperXPCProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func ping(reply: @escaping @Sendable (Bool, String) -> Void) { reply(true, "FanControl") }
    func readHelperDiagnostics(reply: @escaping @Sendable (String) -> Void) {
        do { reply(try smc.probeFanProtocol().smcFanProtocolSummary) } catch {
            reply(error.localizedDescription)
        }
    }

    typealias Reply = @Sendable (Bool, String?) -> Void
    private func perform(_ reply: Reply, body: (inout WatchdogController) throws -> Void) {
        do {
            try watchdog.withLock { try body(&$0) }
            reply(true, nil)
        } catch { reply(false, error.localizedDescription) }
    }
    func setFanManual(fanIndex: Int, targetRPM: Double, reply: @escaping Reply) {
        perform(reply) { state in
            // Even a partially completed write must stay covered by the watchdog.
            state.arm(fanIndex, now: now)
            try smc.setFanManual(fanIndex: fanIndex, targetRPM: targetRPM)
        }
    }
    func setFanAuto(fanIndex: Int, reply: @escaping Reply) {
        perform(reply) { state in
            try smc.setFanAuto(fanIndex: fanIndex)
            state.disarm(fanIndex)
        }
    }
    func restoreAllFansAuto(reply: @escaping Reply) {
        perform(reply) { state in
            try smc.restoreAllFansAuto()
            state = WatchdogController()
        }
    }
    func sendHeartbeat(
        watchdogTimeoutSeconds: Int, peakTempC: Double, emergencyThresholdC: Double,
        emergencyEnabled: Bool, reply: @escaping @Sendable (Bool, Bool, String?) -> Void
    ) {
        watchdog.withLock { $0.heartbeat(now: now, seconds: watchdogTimeoutSeconds) }
        reply(true, emergencyEnabled && peakTempC >= emergencyThresholdC, nil)
    }
    func checkTimeout() {
        do { try watchdog.withLock { try $0.check(now: now) { try smc.restoreAllFansAuto() } } } catch {
            NSLog("Watchdog: %@", error.localizedDescription)
        }
    }
    func shutdown() {
        watchdog.withLock { state in
            if state.armed {
                do { try smc.restoreAllFansAuto() } catch {
                    NSLog("Shutdown: %@", error.localizedDescription)
                }
            }
            exit(0)
        }
    }
}
