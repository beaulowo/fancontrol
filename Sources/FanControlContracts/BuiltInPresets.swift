import Foundation

public enum BuiltInPresets {
    public static let autoID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    public static let silentID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    public static let balancedID = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
    public static let performanceID = UUID(uuidString: "00000000-0000-4000-8000-000000000004")!
    public static let maxCoolingID = UUID(uuidString: "00000000-0000-4000-8000-000000000005")!

    public static func defaultPresets() -> [FanPreset] {
        [
            FanPreset(
                id: autoID,
                name: "자동",
                symbolName: "fan.badge.automatic",
                isBuiltIn: true,
                syncAllFans: true,
                defaultMode: .auto
            ),
            FanPreset(
                id: silentID,
                name: "조용함",
                symbolName: "thermometer.low",
                isBuiltIn: true,
                syncAllFans: true,
                defaultMode: .sensorCurve(
                    FanCurve(
                        sensorID: "virtual:cpu_max",
                        points: [
                            CurvePoint(id: UUID(uuidString: "10000000-0000-4000-8000-000000000001")!, temperatureC: 58, rpm: 2350),
                            CurvePoint(id: UUID(uuidString: "10000000-0000-4000-8000-000000000002")!, temperatureC: 74, rpm: 3400),
                            CurvePoint(id: UUID(uuidString: "10000000-0000-4000-8000-000000000003")!, temperatureC: 88, rpm: 5400),
                            CurvePoint(id: UUID(uuidString: "10000000-0000-4000-8000-000000000004")!, temperatureC: 96, rpm: 7800),
                        ],
                        hysteresisC: 3.0,
                        maxRampRPMPerSecond: 600,
                        allowZeroRPMBelowFirstPoint: true
                    )
                )
            ),
            FanPreset(
                id: balancedID,
                name: "균형",
                symbolName: "fan",
                isBuiltIn: true,
                syncAllFans: true,
                defaultMode: .sensorCurve(
                    FanCurve(
                        sensorID: "virtual:cpu_max",
                        points: [
                            CurvePoint(id: UUID(uuidString: "20000000-0000-4000-8000-000000000001")!, temperatureC: 48, rpm: 2400),
                            CurvePoint(id: UUID(uuidString: "20000000-0000-4000-8000-000000000002")!, temperatureC: 66, rpm: 3900),
                            CurvePoint(id: UUID(uuidString: "20000000-0000-4000-8000-000000000003")!, temperatureC: 80, rpm: 5800),
                            CurvePoint(id: UUID(uuidString: "20000000-0000-4000-8000-000000000004")!, temperatureC: 92, rpm: 7800),
                        ],
                        hysteresisC: 2.0,
                        maxRampRPMPerSecond: 800,
                        allowZeroRPMBelowFirstPoint: false
                    )
                )
            ),
            FanPreset(
                id: performanceID,
                name: "성능",
                symbolName: "thermometer.high",
                isBuiltIn: true,
                syncAllFans: true,
                defaultMode: .sensorCurve(
                    FanCurve(
                        sensorID: "virtual:cpu_max",
                        points: [
                            CurvePoint(id: UUID(uuidString: "30000000-0000-4000-8000-000000000001")!, temperatureC: 40, rpm: 2900),
                            CurvePoint(id: UUID(uuidString: "30000000-0000-4000-8000-000000000002")!, temperatureC: 58, rpm: 4800),
                            CurvePoint(id: UUID(uuidString: "30000000-0000-4000-8000-000000000003")!, temperatureC: 74, rpm: 6800),
                            CurvePoint(id: UUID(uuidString: "30000000-0000-4000-8000-000000000004")!, temperatureC: 86, rpm: 7826),
                        ],
                        hysteresisC: 1.5,
                        maxRampRPMPerSecond: 1200,
                        allowZeroRPMBelowFirstPoint: false
                    )
                )
            ),
            FanPreset(
                id: maxCoolingID,
                name: "최대 냉각",
                symbolName: "bolt.fill",
                isBuiltIn: true,
                syncAllFans: true,
                defaultMode: .constant(rpm: 7826)
            ),
        ]
    }
}

public extension AppConfiguration {
    static func defaultConfiguration() -> AppConfiguration {
        AppConfiguration(
            presets: BuiltInPresets.defaultPresets(),
            selectedPresetID: BuiltInPresets.autoID,
            automation: AutomationConfig(),
            safety: SafetyConfig(),
            preferences: AppPreferences()
        )
    }
}
