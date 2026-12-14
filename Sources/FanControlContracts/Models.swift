import Foundation

public enum FanControlMode: Codable, Sendable, Equatable, Hashable {
    case auto
    case constant(rpm: Int)
    case sensorCurve(FanCurve)
}

public struct CurvePoint: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: UUID
    public var temperatureC: Double
    public var rpm: Int

    public init(id: UUID = UUID(), temperatureC: Double, rpm: Int) {
        self.id = id
        self.temperatureC = temperatureC
        self.rpm = rpm
    }
}

public struct FanCurve: Codable, Sendable, Equatable, Hashable {
    public var sensorID: String
    public var points: [CurvePoint]
    public var hysteresisC: Double
    public var maxRampRPMPerSecond: Int
    public var allowZeroRPMBelowFirstPoint: Bool

    public init(
        sensorID: String,
        points: [CurvePoint],
        hysteresisC: Double = 2.0,
        maxRampRPMPerSecond: Int = 800,
        allowZeroRPMBelowFirstPoint: Bool = false
    ) {
        self.sensorID = sensorID
        self.points = points
        self.hysteresisC = hysteresisC
        self.maxRampRPMPerSecond = maxRampRPMPerSecond
        self.allowZeroRPMBelowFirstPoint = allowZeroRPMBelowFirstPoint
    }
}

public struct FanSnapshot: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: Int
    public var name: String
    public var actualRPM: Double
    public var targetRPM: Double
    public var computedTargetRPM: Double?
    public var minRPM: Double
    public var maxRPM: Double
    public var dutyCyclePercent: Double?
    public var powerWatts: Double?
    public var hardwareModeRaw: UInt8
    public var appliedMode: FanControlMode
    public var isOverriddenByEmergency: Bool

    public init(
        id: Int,
        name: String,
        actualRPM: Double,
        targetRPM: Double,
        computedTargetRPM: Double? = nil,
        minRPM: Double,
        maxRPM: Double,
        dutyCyclePercent: Double? = nil,
        powerWatts: Double? = nil,
        hardwareModeRaw: UInt8 = 0,
        appliedMode: FanControlMode = .auto,
        isOverriddenByEmergency: Bool = false
    ) {
        self.id = id
        self.name = name
        self.actualRPM = actualRPM
        self.targetRPM = targetRPM
        self.computedTargetRPM = computedTargetRPM
        self.minRPM = minRPM
        self.maxRPM = maxRPM
        self.dutyCyclePercent = dutyCyclePercent
        self.powerWatts = powerWatts
        self.hardwareModeRaw = hardwareModeRaw
        self.appliedMode = appliedMode
        self.isOverriddenByEmergency = isOverriddenByEmergency
    }
}

public enum SensorCategory: String, CaseIterable, Codable, Sendable, Equatable, Hashable, Identifiable {
    case virtual
    case cpu
    case gpu
    case ssd
    case battery
    case power
    case system

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .virtual: return "요약"
        case .cpu: return "CPU"
        case .gpu: return "GPU"
        case .ssd: return "SSD"
        case .battery: return "배터리"
        case .power: return "전력"
        case .system: return "시스템"
        }
    }

    public var symbolName: String {
        switch self {
        case .virtual: return "thermometer.variable"
        case .cpu: return "cpu"
        case .gpu: return "memorychip"
        case .ssd: return "internaldrive"
        case .battery: return "battery.100percent"
        case .power: return "bolt.fill"
        case .system: return "macbook"
        }
    }
}

public enum SensorKind: String, Codable, Sendable, Equatable, Hashable {
    case temperature
    case power
}

public struct SensorReading: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var displayName: String
    public var rawKey: String?
    public var category: SensorCategory
    public var kind: SensorKind
    public var value: Double
    public var minSessionValue: Double
    public var maxSessionValue: Double
    public var isComposite: Bool

    public init(
        id: String,
        displayName: String,
        rawKey: String? = nil,
        category: SensorCategory,
        kind: SensorKind = .temperature,
        value: Double,
        minSessionValue: Double? = nil,
        maxSessionValue: Double? = nil,
        isComposite: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.rawKey = rawKey
        self.category = category
        self.kind = kind
        self.value = value
        self.minSessionValue = minSessionValue ?? value
        self.maxSessionValue = maxSessionValue ?? value
        self.isComposite = isComposite
    }
}

public struct TelemetrySample: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var timestamp: Date
    public var fanRPMs: [Int: Double]
    public var fanTargetRPMs: [Int: Double]
    public var cpuMaxTempC: Double?
    public var gpuMaxTempC: Double?
    public var ssdTempC: Double?
    public var batteryTempC: Double?
    public var systemPowerWatts: Double?
    public var sensorValues: [String: Double]

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        fanRPMs: [Int: Double] = [:],
        fanTargetRPMs: [Int: Double] = [:],
        cpuMaxTempC: Double? = nil,
        gpuMaxTempC: Double? = nil,
        ssdTempC: Double? = nil,
        batteryTempC: Double? = nil,
        systemPowerWatts: Double? = nil,
        sensorValues: [String: Double] = [:]
    ) {
        self.id = id
        self.timestamp = timestamp
        self.fanRPMs = fanRPMs
        self.fanTargetRPMs = fanTargetRPMs
        self.cpuMaxTempC = cpuMaxTempC
        self.gpuMaxTempC = gpuMaxTempC
        self.ssdTempC = ssdTempC
        self.batteryTempC = batteryTempC
        self.systemPowerWatts = systemPowerWatts
        self.sensorValues = sensorValues
    }
}

public struct FanPreset: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: UUID
    public var name: String
    public var customDetail: String?
    public var symbolName: String
    public var isBuiltIn: Bool
    public var syncAllFans: Bool
    public var defaultMode: FanControlMode
    public var perFanModes: [Int: FanControlMode]

    public init(
        id: UUID = UUID(),
        name: String,
        symbolName: String = "fan",
        isBuiltIn: Bool = false,
        syncAllFans: Bool = true,
        defaultMode: FanControlMode = .auto,
        perFanModes: [Int: FanControlMode] = [:]
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.isBuiltIn = isBuiltIn
        self.syncAllFans = syncAllFans
        self.defaultMode = defaultMode
        self.perFanModes = perFanModes
    }

    public func mode(forFan fanIndex: Int) -> FanControlMode {
        if syncAllFans {
            return defaultMode
        }
        return perFanModes[fanIndex] ?? defaultMode
    }

    /// 모든 팬을 시스템 자동 제어에 맡긴다. 기본 '자동'과 같은 동작이다.
    public var isAutoOnly: Bool {
        defaultMode == .auto && (syncAllFans || perFanModes.values.allSatisfy { $0 == .auto })
    }
}

public enum PowerSourceState: String, Codable, Sendable, Equatable, Hashable {
    case acPower
    case battery
    case lowPowerMode

    public var localizedTitle: String {
        switch self {
        case .acPower: return "전원 어댑터"
        case .battery: return "배터리"
        case .lowPowerMode: return "저전력 모드"
        }
    }

    public var symbolName: String {
        switch self {
        case .acPower: return "bolt.fill"
        case .battery: return "battery.100percent"
        case .lowPowerMode: return "battery.100percent"
        }
    }
}

public enum ThermalPressureLevel: String, Codable, Sendable, Equatable, Hashable {
    case nominal
    case fair
    case serious
    case critical

    public var localizedTitle: String {
        switch self {
        case .nominal: return "여유"
        case .fair: return "보통"
        case .serious: return "높음"
        case .critical: return "위험"
        }
    }
}

public struct AppPresetRule: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: UUID
    public var bundleIdentifier: String
    public var appName: String
    public var presetID: UUID
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        bundleIdentifier: String,
        appName: String,
        presetID: UUID,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.appName = appName
        self.presetID = presetID
        self.isEnabled = isEnabled
    }
}

public struct AutomationConfig: Codable, Sendable, Equatable, Hashable {
    public var isEnabled: Bool
    public var acPowerPresetID: UUID?
    public var batteryPresetID: UUID?
    public var lowPowerModePresetID: UUID?
    public var appRules: [AppPresetRule]

    public init(
        isEnabled: Bool = false,
        acPowerPresetID: UUID? = nil,
        batteryPresetID: UUID? = nil,
        lowPowerModePresetID: UUID? = nil,
        appRules: [AppPresetRule] = []
    ) {
        self.isEnabled = isEnabled
        self.acPowerPresetID = acPowerPresetID
        self.batteryPresetID = batteryPresetID
        self.lowPowerModePresetID = lowPowerModePresetID
        self.appRules = appRules
    }
}

public struct SafetyConfig: Codable, Sendable, Equatable, Hashable {
    public var emergencyOverrideEnabled: Bool
    public var emergencyThresholdC: Double
    public var emergencyRecoveryDeltaC: Double
    public var restoreAutoOnQuit: Bool
    public var watchdogTimeoutSeconds: Int

    public init(
        emergencyOverrideEnabled: Bool = true,
        emergencyThresholdC: Double = 95.0,
        emergencyRecoveryDeltaC: Double = 5.0,
        restoreAutoOnQuit: Bool = true,
        watchdogTimeoutSeconds: Int = 12
    ) {
        self.emergencyOverrideEnabled = emergencyOverrideEnabled
        self.emergencyThresholdC = emergencyThresholdC
        self.emergencyRecoveryDeltaC = emergencyRecoveryDeltaC
        self.restoreAutoOnQuit = restoreAutoOnQuit
        self.watchdogTimeoutSeconds = watchdogTimeoutSeconds
    }
}

public enum MenuBarDisplayStyle: String, CaseIterable, Codable, Sendable, Equatable, Hashable, Identifiable {
    case iconOnly
    case temperature
    case rpm
    case compactTwoLine

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .iconOnly: return "아이콘만"
        case .temperature: return "온도"
        case .rpm: return "RPM"
        case .compactTwoLine: return "온도 + RPM"
        }
    }
}

public enum TemperatureUnit: String, CaseIterable, Codable, Sendable, Equatable, Hashable, Identifiable {
    case celsius
    case fahrenheit

    public var id: String { rawValue }

    public var symbol: String {
        switch self {
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        }
    }

    public func convert(_ celsius: Double) -> Double {
        switch self {
        case .celsius: return celsius
        case .fahrenheit: return celsius * 9.0 / 5.0 + 32.0
        }
    }

    public func format(_ celsius: Double, decimals: Bool = false) -> String {
        let converted = convert(celsius)
        if decimals {
            return String(format: "%.1f%@", converted, symbol)
        } else {
            return String(format: "%.0f%@", converted, symbol)
        }
    }
}

public struct AppPreferences: Codable, Sendable, Equatable, Hashable {
    public var menuBarStyle: MenuBarDisplayStyle
    public var menuBarSensorID: String
    public var menuBarFanIndex: Int
    public var temperatureUnit: TemperatureUnit
    public var showDecimalTemperature: Bool
    public var showDockIcon: Bool
    public var launchAtLogin: Bool
    public var pollIntervalSeconds: Double
    public var pinnedSensorIDs: [String]
    public var showRawSensorKeys: Bool

    public init(
        menuBarStyle: MenuBarDisplayStyle = .temperature,
        menuBarSensorID: String = "virtual:cpu_max",
        menuBarFanIndex: Int = 0,
        temperatureUnit: TemperatureUnit = .celsius,
        showDecimalTemperature: Bool = false,
        showDockIcon: Bool = true,
        launchAtLogin: Bool = false,
        pollIntervalSeconds: Double = 1.0,
        pinnedSensorIDs: [String] = [
            "virtual:cpu_max",
            "virtual:gpu_max",
            "virtual:ssd_max",
            "virtual:battery_max",
            "smc:power:PSTR"
        ],
        showRawSensorKeys: Bool = false
    ) {
        self.menuBarStyle = menuBarStyle
        self.menuBarSensorID = menuBarSensorID
        self.menuBarFanIndex = menuBarFanIndex
        self.temperatureUnit = temperatureUnit
        self.showDecimalTemperature = showDecimalTemperature
        self.showDockIcon = showDockIcon
        self.launchAtLogin = launchAtLogin
        self.pollIntervalSeconds = pollIntervalSeconds
        self.pinnedSensorIDs = pinnedSensorIDs
        self.showRawSensorKeys = showRawSensorKeys
    }
}

public enum HelperStatus: Codable, Sendable, Equatable, Hashable {
    case enabled
    case requiresApproval
    case notRegistered
    case unavailable(String)

    public var isLiveCapable: Bool {
        if case .enabled = self { return true }
        return false
    }
}

public struct ConflictingAppInfo: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String { "\(bundleIdentifier):\(pid)" }
    public var bundleIdentifier: String
    public var displayName: String
    public var pid: Int32

    public init(bundleIdentifier: String, displayName: String, pid: Int32) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.pid = pid
    }
}

public struct RunningAppSummary: Identifiable, Codable, Sendable, Equatable, Hashable {
    public var id: String
    public var bundleIdentifier: String
    public var name: String

    public init(id: String? = nil, bundleIdentifier: String, name: String) {
        self.id = id ?? bundleIdentifier
        self.bundleIdentifier = bundleIdentifier
        self.name = name
    }
}

public struct SystemSnapshot: Sendable, Equatable {
    public var timestamp: Date
    public var fans: [FanSnapshot]
    public var sensors: [SensorReading]
    public var powerSource: PowerSourceState
    public var isLowPowerMode: Bool
    public var thermalPressure: ThermalPressureLevel
    public var helperStatus: HelperStatus
    public var isControlLive: Bool
    public var activePresetID: UUID
    public var activeAutomationReason: String?
    public var conflictingApps: [ConflictingAppInfo]
    public var lastControlError: String?
    public var machineModel: String
    public var smcFanProtocolSummary: String

    public init(
        timestamp: Date = Date(),
        fans: [FanSnapshot] = [],
        sensors: [SensorReading] = [],
        powerSource: PowerSourceState = .acPower,
        isLowPowerMode: Bool = false,
        thermalPressure: ThermalPressureLevel = .nominal,
        helperStatus: HelperStatus = .notRegistered,
        isControlLive: Bool = false,
        activePresetID: UUID = BuiltInPresets.autoID,
        activeAutomationReason: String? = nil,
        conflictingApps: [ConflictingAppInfo] = [],
        lastControlError: String? = nil,
        machineModel: String = "Mac",
        smcFanProtocolSummary: String = ""
    ) {
        self.timestamp = timestamp
        self.fans = fans
        self.sensors = sensors
        self.powerSource = powerSource
        self.isLowPowerMode = isLowPowerMode
        self.thermalPressure = thermalPressure
        self.helperStatus = helperStatus
        self.isControlLive = isControlLive
        self.activePresetID = activePresetID
        self.activeAutomationReason = activeAutomationReason
        self.conflictingApps = conflictingApps
        self.lastControlError = lastControlError
        self.machineModel = machineModel
        self.smcFanProtocolSummary = smcFanProtocolSummary
    }
}

public struct AppConfiguration: Codable, Sendable, Equatable {
    public var presets: [FanPreset]
    public var selectedPresetID: UUID
    public var automation: AutomationConfig
    public var safety: SafetyConfig
    public var preferences: AppPreferences

    public init(
        presets: [FanPreset],
        selectedPresetID: UUID,
        automation: AutomationConfig = AutomationConfig(),
        safety: SafetyConfig = SafetyConfig(),
        preferences: AppPreferences = AppPreferences()
    ) {
        self.presets = presets
        self.selectedPresetID = selectedPresetID
        self.automation = automation
        self.safety = safety
        self.preferences = preferences
    }
}
