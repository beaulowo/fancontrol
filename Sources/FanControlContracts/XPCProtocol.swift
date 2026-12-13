import Foundation

public enum FanControlConstants {
    public static let bundleIdentifier = "dev.hyd.fancontrol"
    public static let helperMachServiceName = "dev.hyd.fancontrol.helper"
    public static let helperDaemonPlistName = "dev.hyd.fancontrol.helper.plist"
    public static let teamIdentifier = "P499J5G44N"
}

@objc public protocol FanControlHelperXPCProtocol {
    func ping(reply: @escaping @Sendable (Bool, String) -> Void)
    func setFanManual(fanIndex: Int, targetRPM: Double, reply: @escaping @Sendable (Bool, String?) -> Void)
    func setFanAuto(fanIndex: Int, reply: @escaping @Sendable (Bool, String?) -> Void)
    func restoreAllFansAuto(reply: @escaping @Sendable (Bool, String?) -> Void)
    func sendHeartbeat(
        watchdogTimeoutSeconds: Int,
        peakTempC: Double,
        emergencyThresholdC: Double,
        emergencyEnabled: Bool,
        reply: @escaping @Sendable (Bool, Bool, String?) -> Void
    )
    func readHelperDiagnostics(reply: @escaping @Sendable (String) -> Void)
}
