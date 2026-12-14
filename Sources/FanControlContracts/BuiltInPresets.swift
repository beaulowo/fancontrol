import Foundation

public enum BuiltInPresets {
    public static let autoID = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    public static let silentID = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
    public static let balancedID = UUID(uuidString: "00000000-0000-4000-8000-000000000003")!
    public static let performanceID = UUID(uuidString: "00000000-0000-4000-8000-000000000004")!
    public static let maxCoolingID = UUID(uuidString: "00000000-0000-4000-8000-000000000005")!
    public static let quickCustomID = UUID(uuidString: "00000000-0000-4000-8000-000000000099")!
    /// 기본 프리셋이 아닌 프리셋은 이 이름으로 하나만 둔다.
    public static let customName = "사용자 설정"
    public static let customSymbolName = "slider.horizontal.3"

    /// 비어 있는 사용자 설정 칸. 내용은 호출하는 쪽에서 채운다.
    public static func newCustomPreset() -> FanPreset {
        FanPreset(id: quickCustomID, name: customName, symbolName: customSymbolName)
    }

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
                symbolName: "leaf",
                isBuiltIn: true,
                syncAllFans: true,
                defaultMode: .sensorCurve(
                    FanCurve(
                        sensorID: "virtual:cpu_max",
                        points: [
                            CurvePoint(id: UUID(uuidString: "10000000-0000-4000-8000-000000000001")!, temperatureC: 62, rpm: 2350),
                            CurvePoint(id: UUID(uuidString: "10000000-0000-4000-8000-000000000002")!, temperatureC: 74, rpm: 2650),
                            CurvePoint(id: UUID(uuidString: "10000000-0000-4000-8000-000000000003")!, temperatureC: 84, rpm: 4000),
                            CurvePoint(id: UUID(uuidString: "10000000-0000-4000-8000-000000000004")!, temperatureC: 92, rpm: 6000),
                            CurvePoint(id: UUID(uuidString: "10000000-0000-4000-8000-000000000005")!, temperatureC: 98, rpm: 7800),
                        ],
                        hysteresisC: 4.0,
                        maxRampRPMPerSecond: 150,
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
                            CurvePoint(id: UUID(uuidString: "20000000-0000-4000-8000-000000000001")!, temperatureC: 50, rpm: 2350),
                            CurvePoint(id: UUID(uuidString: "20000000-0000-4000-8000-000000000002")!, temperatureC: 68, rpm: 2650),
                            CurvePoint(id: UUID(uuidString: "20000000-0000-4000-8000-000000000003")!, temperatureC: 78, rpm: 3900),
                            CurvePoint(id: UUID(uuidString: "20000000-0000-4000-8000-000000000004")!, temperatureC: 86, rpm: 5600),
                            CurvePoint(id: UUID(uuidString: "20000000-0000-4000-8000-000000000005")!, temperatureC: 94, rpm: 7800),
                        ],
                        hysteresisC: 3.0,
                        maxRampRPMPerSecond: 220,
                        allowZeroRPMBelowFirstPoint: false
                    )
                )
            ),
            FanPreset(
                id: performanceID,
                name: "성능",
                symbolName: "gauge.with.dots.needle.100percent",
                isBuiltIn: true,
                syncAllFans: true,
                defaultMode: .sensorCurve(
                    FanCurve(
                        sensorID: "virtual:cpu_max",
                        points: [
                            CurvePoint(id: UUID(uuidString: "30000000-0000-4000-8000-000000000001")!, temperatureC: 45, rpm: 2700),
                            CurvePoint(id: UUID(uuidString: "30000000-0000-4000-8000-000000000002")!, temperatureC: 62, rpm: 3100),
                            CurvePoint(id: UUID(uuidString: "30000000-0000-4000-8000-000000000003")!, temperatureC: 74, rpm: 4800),
                            CurvePoint(id: UUID(uuidString: "30000000-0000-4000-8000-000000000004")!, temperatureC: 82, rpm: 6400),
                            CurvePoint(id: UUID(uuidString: "30000000-0000-4000-8000-000000000005")!, temperatureC: 89, rpm: 7826),
                        ],
                        hysteresisC: 2.5,
                        maxRampRPMPerSecond: 350,
                        allowZeroRPMBelowFirstPoint: false
                    )
                )
            ),
            FanPreset(
                id: maxCoolingID,
                name: "최대 냉각",
                symbolName: "snowflake",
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
