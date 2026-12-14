import Foundation

@MainActor
public protocol FanControlServiceProtocol: AnyObject {
    var currentSnapshot: SystemSnapshot { get }
    var history: [TelemetrySample] { get }
    var configuration: AppConfiguration { get }
    var onUpdate: (@MainActor () -> Void)? { get set }

    func start()
    func stopAndRestoreIfNeeded() async
    func selectPreset(_ presetID: UUID)
    func savePreset(_ preset: FanPreset)
    func deletePreset(_ presetID: UUID)
    /// 기본 프리셋의 내용을 하나뿐인 사용자 설정에 옮겨 적는다. 사용자 설정이 있으면 덮어쓴다.
    func copyIntoCustomPreset(_ presetID: UUID) -> FanPreset?
    func updateFanMode(fanIndex: Int?, mode: FanControlMode)
    func updateAutomation(_ automation: AutomationConfig)
    func updateSafety(_ safety: SafetyConfig)
    func updatePreferences(_ preferences: AppPreferences)
    func togglePinnedSensor(_ sensorID: String)
    func exportConfigurationJSON() throws -> Data
    func importConfigurationJSON(_ data: Data) throws
    func registerHelper() async throws
    func unregisterHelper() async throws
    func refreshHelperStatus() async
    func openLoginItemsSettings()
    func runningUserApplications() -> [RunningAppSummary]
    func restoreAllFansToAuto() async
}
