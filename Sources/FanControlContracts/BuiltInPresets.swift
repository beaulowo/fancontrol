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
                defaultMode: .adaptive(.silent)
            ),
            FanPreset(
                id: balancedID,
                name: "균형",
                symbolName: "fan",
                isBuiltIn: true,
                syncAllFans: true,
                defaultMode: .adaptive(.balanced)
            ),
            FanPreset(
                id: performanceID,
                name: "성능",
                symbolName: "gauge.with.dots.needle.100percent",
                isBuiltIn: true,
                syncAllFans: true,
                defaultMode: .adaptive(.performance)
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
