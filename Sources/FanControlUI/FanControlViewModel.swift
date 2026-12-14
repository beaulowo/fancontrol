import Foundation
import Observation
import SwiftUI
import FanControlContracts

/// 서비스 상태를 SwiftUI에 노출하는 단일 진입점.
/// 서비스는 값 타입 스냅샷을 내보내므로 onUpdate마다 복사해 두면
/// Observation이 실제로 바뀐 프로퍼티만 무효화한다.
@MainActor
@Observable
public final class FanControlViewModel {
    @ObservationIgnored private let service: any FanControlServiceProtocol

    public private(set) var snapshot: SystemSnapshot
    public private(set) var history: [TelemetrySample]
    public private(set) var configuration: AppConfiguration

    /// 사용자에게 보여줄 마지막 오류. 알림으로 표시한 뒤 nil로 되돌린다.
    public var alertMessage: String?
    public private(set) var isHelperBusy = false

    /// 대시보드 창의 실행 취소 관리자. 사용자 설정이 바뀐 것을 ⌘Z로 되돌릴 수 있게 한다.
    @ObservationIgnored public weak var undoManager: UndoManager?
    /// 기본 프리셋을 고치거나 복사해 사용자 설정이 방금 바뀌었음을 알리는 안내.
    private(set) var customNotice: CustomPresetNotice?

    public init(service: any FanControlServiceProtocol) {
        self.service = service
        self.snapshot = service.currentSnapshot
        self.history = service.history
        self.configuration = service.configuration
        service.onUpdate = { [weak self] in
            self?.pull()
        }
        service.start()
    }

    private func pull() {
        let newSnapshot = service.currentSnapshot
        if newSnapshot != snapshot { snapshot = newSnapshot }
        let newConfiguration = service.configuration
        if newConfiguration != configuration { configuration = newConfiguration }
        let newHistory = service.history
        if newHistory.last?.id != history.last?.id || newHistory.count != history.count {
            history = newHistory
        }
    }

    // MARK: - 파생 상태

    public var fans: [FanSnapshot] { snapshot.fans }
    public var sensors: [SensorReading] { snapshot.sensors }
    public var helperStatus: HelperStatus { snapshot.helperStatus }
    public var preferences: AppPreferences { configuration.preferences }
    public var presets: [FanPreset] { configuration.presets }
    public var activePresetID: UUID { snapshot.activePresetID }

    public var activePreset: FanPreset? {
        configuration.presets.first { $0.id == snapshot.activePresetID }
            ?? configuration.presets.first { $0.id == configuration.selectedPresetID }
    }

    /// 하나뿐인 사용자 설정. 아직 만들지 않았으면 nil.
    public var customPreset: FanPreset? { configuration.presets.first { !$0.isBuiltIn } }

    public var temperatureSensors: [SensorReading] {
        snapshot.sensors.filter { $0.kind == .temperature }
    }

    public var pinnedSensors: [SensorReading] {
        configuration.preferences.pinnedSensorIDs.compactMap { id in
            snapshot.sensors.first { $0.id == id }
        }
    }

    public func sensor(_ id: String) -> SensorReading? {
        snapshot.sensors.first { $0.id == id }
    }

    public func preset(_ id: UUID?) -> FanPreset? {
        guard let id else { return nil }
        return configuration.presets.first { $0.id == id }
    }

    public func isPinned(_ sensorID: String) -> Bool {
        configuration.preferences.pinnedSensorIDs.contains(sensorID)
    }

    /// 지정한 팬에 현재 프리셋이 적용하는 모드.
    public func presetMode(forFan fanIndex: Int) -> FanControlMode {
        activePreset?.mode(forFan: fanIndex) ?? .auto
    }

    // MARK: - 표시 형식

    public func formatTemperature(_ celsius: Double?) -> String {
        guard let celsius else { return "—" }
        return configuration.preferences.temperatureUnit.format(
            celsius,
            decimals: configuration.preferences.showDecimalTemperature
        )
    }

    public func formatValue(_ reading: SensorReading, _ value: Double? = nil) -> String {
        let v = value ?? reading.value
        switch reading.kind {
        case .temperature: return formatTemperature(v)
        case .power: return Format.watts(v)
        }
    }

    // MARK: - 동작

    public func selectPreset(_ id: UUID) { service.selectPreset(id) }

    public func savePreset(_ preset: FanPreset) { service.savePreset(preset) }

    public func deletePreset(_ id: UUID) { service.deletePreset(id) }

    /// 기본 프리셋을 사용자 설정에 복사한다. 이미 있던 사용자 설정은 덮어쓰고 되돌릴 수 있게 알린다.
    public func copyIntoCustomPreset(_ id: UUID) {
        let previous = customSlotState
        _ = service.copyIntoCustomPreset(id)
        noteCustomChange(from: previous, created: "사용자 설정에 복사했습니다")
    }

    /// 대시보드와 커브 편집기에서 쓰는 모드 변경. 동기화 중이면 모든 팬에 적용한다.
    /// 기본 프리셋을 고치면 서비스가 사용자 설정에 옮겨 적는다.
    public func setMode(_ mode: FanControlMode, forFan fanIndex: Int?) {
        let target: Int? = (activePreset?.syncAllFans ?? true) ? nil : fanIndex
        // 이미 그 값이면 아무것도 바꾸지 않는다. 선택된 칸을 다시 누르거나 슬라이더를 제자리에 놓아도
        // 기본 프리셋이 사용자 설정에 복사되어 덮어쓰지 않게 한다.
        if let preset = activePreset {
            let current = target.map { preset.mode(forFan: $0) } ?? preset.defaultMode
            if current == mode { return }
        }
        let previous = customSlotState
        let editsBuiltIn = activePreset?.isBuiltIn == true
        service.updateFanMode(fanIndex: target, mode: mode)
        if editsBuiltIn { noteCustomChange(from: previous, created: "사용자 설정에 저장했습니다") }
    }

    /// 모든 팬 동기화 전환. 기본 프리셋은 그대로 두고 사용자 설정에 옮겨 적은 뒤 바꾼다.
    public func setSyncAllFans(_ sync: Bool) {
        guard var preset = activePreset, preset.syncAllFans != sync else { return }
        let previous = customSlotState
        let editsBuiltIn = preset.isBuiltIn
        if editsBuiltIn {
            var custom = customPreset ?? BuiltInPresets.newCustomPreset()
            custom.defaultMode = preset.defaultMode
            custom.perFanModes = preset.perFanModes
            preset = custom
        }
        if !sync {
            for fan in snapshot.fans where preset.perFanModes[fan.id] == nil {
                preset.perFanModes[fan.id] = preset.defaultMode
            }
        }
        preset.syncAllFans = sync
        service.savePreset(preset)
        if preset.id != snapshot.activePresetID {
            service.selectPreset(preset.id)
        }
        if editsBuiltIn { noteCustomChange(from: previous, created: "사용자 설정에 저장했습니다") }
    }

    // MARK: - 사용자 설정 되돌리기

    private static let undoActionName = "사용자 설정 변경"

    private var customSlotState: CustomSlotState {
        CustomSlotState(custom: customPreset, selectedID: configuration.selectedPresetID)
    }

    /// 사용자 설정이 실제로 바뀌었으면 되돌릴 수 있게 기록하고 안내를 띄운다.
    private func noteCustomChange(from previous: CustomSlotState, created: String) {
        guard previous.custom != customPreset else { return }
        registerUndo(restoring: previous)
        let notice = CustomPresetNotice(
            message: previous.custom == nil ? created : "이전 사용자 설정을 덮어썼습니다",
            previous: previous)
        customNotice = notice
        AccessibilityNotification.Announcement(notice.message).post()
    }

    private func registerUndo(restoring state: CustomSlotState) {
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { viewModel in
            viewModel.restore(state)
        }
        undoManager.setActionName(Self.undoActionName)
    }

    /// 사용자 설정과 선택을 이전 상태로 돌린다. 되돌린 동작도 다시 실행할 수 있게 기록한다.
    private func restore(_ state: CustomSlotState) {
        let current = customSlotState
        if let custom = state.custom {
            service.savePreset(custom)
        } else if let existing = current.custom {
            service.deletePreset(existing.id)
        }
        if state.selectedID != configuration.selectedPresetID {
            service.selectPreset(state.selectedID)
        }
        registerUndo(restoring: current)
        customNotice = nil
    }

    /// 안내의 되돌리기 버튼. 실행 취소 목록 맨 위가 이 변경이면 그것을 쓰고, 아니면 직접 되돌린다.
    func undoCustomChange() {
        guard let notice = customNotice else { return }
        if let undoManager, undoManager.canUndo, undoManager.undoActionName == Self.undoActionName {
            undoManager.undo()
        } else {
            restore(notice.previous)
        }
        customNotice = nil
    }

    func dismissCustomNotice(_ id: UUID) {
        if customNotice?.id == id { customNotice = nil }
    }

    /// 자동 → 고정/커브 전환 시 합리적인 시작값을 채운 모드를 만든다.
    public func mode(_ kind: ModeKind, startingFrom fan: FanSnapshot) -> FanControlMode {
        switch kind {
        case .auto:
            return .auto
        case .constant:
            if case .constant = fan.appliedMode { return fan.appliedMode }
            let base = max(fan.actualRPM, fan.minRPM)
            return .constant(rpm: Int(min(base, fan.maxRPM).rounded()))
        case .curve:
            if case .sensorCurve = fan.appliedMode { return fan.appliedMode }
            if case .sensorCurve(let curve) = activePreset?.defaultMode { return .sensorCurve(curve) }
            if case .sensorCurve(let curve) = preset(BuiltInPresets.balancedID)?.defaultMode {
                return .sensorCurve(curve)
            }
            return .sensorCurve(Self.fallbackCurve)
        }
    }

    public func updateAutomation(_ automation: AutomationConfig) { service.updateAutomation(automation) }

    public func updateSafety(_ safety: SafetyConfig) { service.updateSafety(safety) }

    public func updatePreferences(_ preferences: AppPreferences) { service.updatePreferences(preferences) }

    public func updatePreferences(_ change: (inout AppPreferences) -> Void) {
        var p = configuration.preferences
        change(&p)
        service.updatePreferences(p)
    }

    public func updateSafety(_ change: (inout SafetyConfig) -> Void) {
        var s = configuration.safety
        change(&s)
        service.updateSafety(s)
    }

    public func updateAutomation(_ change: (inout AutomationConfig) -> Void) {
        var a = configuration.automation
        change(&a)
        service.updateAutomation(a)
    }

    public func togglePinnedSensor(_ id: String) { service.togglePinnedSensor(id) }

    public func exportConfigurationJSON() -> Data? {
        do {
            return try service.exportConfigurationJSON()
        } catch {
            alertMessage = "설정을 내보내지 못했습니다. \(error.localizedDescription)"
            return nil
        }
    }

    public func importConfigurationJSON(_ data: Data) {
        do {
            try service.importConfigurationJSON(data)
        } catch {
            alertMessage = "가져온 파일을 읽을 수 없습니다. FanControl에서 내보낸 JSON 파일인지 확인하세요."
        }
    }

    public func registerHelper() async {
        isHelperBusy = true
        defer { isHelperBusy = false }
        do {
            try await service.registerHelper()
        } catch {
            alertMessage = "제어 권한 도우미를 등록하지 못했습니다. \(error.localizedDescription)"
        }
        await service.refreshHelperStatus()
        if helperStatus == .requiresApproval {
            service.openLoginItemsSettings()
        }
    }

    public func unregisterHelper() async {
        isHelperBusy = true
        defer { isHelperBusy = false }
        do {
            try await service.unregisterHelper()
        } catch {
            alertMessage = "제어 권한 도우미를 해제하지 못했습니다. \(error.localizedDescription)"
        }
        await service.refreshHelperStatus()
    }

    public func refreshHelperStatus() async { await service.refreshHelperStatus() }

    public func openLoginItemsSettings() { service.openLoginItemsSettings() }

    public func runningUserApplications() -> [RunningAppSummary] { service.runningUserApplications() }

    public func restoreAllFansToAuto() async { await service.restoreAllFansToAuto() }

    // MARK: - 내부

    static let fallbackCurve = FanCurve(
        sensorID: "virtual:cpu_max",
        points: [
            CurvePoint(temperatureC: 48, rpm: 2400),
            CurvePoint(temperatureC: 66, rpm: 3900),
            CurvePoint(temperatureC: 80, rpm: 5800),
            CurvePoint(temperatureC: 92, rpm: 7800),
        ]
    )
}

struct CustomSlotState: Equatable {
    var custom: FanPreset?
    var selectedID: UUID
}

/// 사용자 설정이 바뀌었다는 안내. 되돌리기에 쓸 이전 상태를 함께 담는다.
struct CustomPresetNotice: Identifiable, Equatable {
    let id = UUID()
    let message: String
    let previous: CustomSlotState
}

/// 팬 모드 세그먼트용 단순 분류.
public enum ModeKind: String, CaseIterable, Identifiable, Sendable {
    case auto, constant, curve

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto: return "자동"
        case .constant: return "고정"
        case .curve: return "커브"
        }
    }

    public init(_ mode: FanControlMode) {
        switch mode {
        case .auto: self = .auto
        case .constant: self = .constant
        case .sensorCurve: self = .curve
        }
    }
}
