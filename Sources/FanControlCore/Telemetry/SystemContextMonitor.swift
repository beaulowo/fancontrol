import AppKit
import FanControlContracts
import IOKit.ps

@MainActor public enum SystemContextMonitor {
    private static func sysctlString(_ key: String) -> String {
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return "" }
        var data = [UInt8](repeating: 0, count: size)
        guard sysctlbyname(key, &data, &size, nil, 0) == 0 else { return "" }
        return String(decoding: data.prefix(while: { $0 != 0 }), as: UTF8.self)
    }
    public static let model = sysctlString("hw.model")
    public static let chip = sysctlString("machdep.cpu.brand_string")
    public static var power: PowerSourceState {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        let source = IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String
        return source == kIOPSBatteryPowerValue ? .battery : .acPower
    }
    public static var lowPower: Bool { ProcessInfo.processInfo.isLowPowerModeEnabled }
    public static var thermal: ThermalPressureLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .serious
        }
    }
    public static var conflicts: [ConflictingAppInfo] {
        NSWorkspace.shared.runningApplications.compactMap { app in
            guard let id = app.bundleIdentifier, id.lowercased() == "com.crystalidea.macsfancontrol"
            else { return nil }
            return ConflictingAppInfo(
                bundleIdentifier: id, displayName: app.localizedName ?? id, pid: app.processIdentifier)
        }
    }
    static var runningBundleIDs: Set<String> {
        Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }
    public static func runningUserApplications() -> [RunningAppSummary] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications.compactMap { app -> RunningAppSummary? in
            guard app.activationPolicy == .regular, let id = app.bundleIdentifier,
                seen.insert(id).inserted
            else { return nil }
            return RunningAppSummary(bundleIdentifier: id, name: app.localizedName ?? id)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
