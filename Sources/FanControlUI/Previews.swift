import SwiftUI
import FanControlContracts

#Preview("개요") {
    NavigationStack {
        OverviewView(viewModel: FanControlViewModel(service: PreviewMockService()), showCurves: {})
    }
    .frame(width: 870, height: 900)
}

#Preview("개요: 읽기 전용") {
    let service = PreviewMockService()
    let viewModel = FanControlViewModel(service: service)
    return NavigationStack {
        OverviewView(viewModel: viewModel, showCurves: {})
    }
    .frame(width: 870, height: 900)
    .task { try? await service.unregisterHelper() }
}

#Preview("팬 & 커브") {
    let service = PreviewMockService()
    service.selectPreset(BuiltInPresets.balancedID)
    return NavigationStack {
        CurveSectionView(viewModel: FanControlViewModel(service: service))
    }
    .frame(width: 870, height: 820)
}

#Preview("센서") {
    NavigationStack {
        SensorsView(viewModel: FanControlViewModel(service: PreviewMockService()))
    }
    .frame(width: 870, height: 640)
}

#Preview("프리셋 & 자동화") {
    NavigationStack {
        PresetsView(viewModel: FanControlViewModel(service: PreviewMockService()))
    }
    .frame(width: 870, height: 760)
}

#Preview("설정") {
    NavigationStack {
        SettingsView(viewModel: FanControlViewModel(service: PreviewMockService()))
    }
    .frame(width: 870, height: 760)
}
