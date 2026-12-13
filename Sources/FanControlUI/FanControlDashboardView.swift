import SwiftUI
import FanControlContracts

enum DashboardSection: String, CaseIterable, Identifiable, Hashable {
    case overview, curves, sensors, presets, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .overview: return "개요"
        case .curves: return "팬 & 커브"
        case .sensors: return "센서"
        case .presets: return "프리셋 & 자동화"
        case .settings: return "설정"
        }
    }

    var symbol: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.33percent"
        case .curves: return "chart.xyaxis.line"
        case .sensors: return "thermometer.variable"
        case .presets: return "slider.horizontal.3"
        case .settings: return "gearshape"
        }
    }
}

public struct FanControlDashboardView: View {
    @Bindable private var viewModel: FanControlViewModel
    @State private var section: DashboardSection = .overview
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    public init(viewModel: FanControlViewModel) {
        self.viewModel = viewModel
    }

    /// 특정 화면에서 시작한다. 미리보기와 화면 검증용.
    init(viewModel: FanControlViewModel, initialSection: DashboardSection) {
        self.viewModel = viewModel
        _section = State(initialValue: initialSection)
    }

    public var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            List(selection: $section) {
                ForEach(DashboardSection.allCases) { item in
                    Label(item.title, systemImage: item.symbol)
                        .tag(item)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 260)
            .safeAreaInset(edge: .bottom) {
                SidebarStatus(viewModel: viewModel)
                    .padding(12)
            }
        } detail: {
            detail
                .navigationTitle(section.title)
        }
        .frame(minWidth: 960, minHeight: 640)
        .frame(idealWidth: 1080, idealHeight: 720)
        .alert(
            "작업을 완료하지 못했습니다",
            isPresented: Binding(
                get: { viewModel.alertMessage != nil },
                set: { if !$0 { viewModel.alertMessage = nil } }
            ),
            actions: { Button("확인", role: .cancel) {} },
            message: { Text(viewModel.alertMessage ?? "") }
        )
    }

    @ViewBuilder
    private var detail: some View {
        switch section {
        case .overview: OverviewView(viewModel: viewModel, showCurves: { section = .curves })
        case .curves: CurveSectionView(viewModel: viewModel)
        case .sensors: SensorsView(viewModel: viewModel)
        case .presets: PresetsView(viewModel: viewModel)
        case .settings: SettingsView(viewModel: viewModel)
        }
    }
}

private struct SidebarStatus: View {
    let viewModel: FanControlViewModel

    var body: some View {
        let live = viewModel.snapshot.isControlLive && viewModel.helperStatus.isLiveCapable
        HStack(spacing: 8) {
            Image(systemName: live ? "checkmark.shield" : "exclamationmark.shield")
                .foregroundStyle(live ? Color.green : Color.orange)
                .imageScale(.large)
            VStack(alignment: .leading, spacing: 1) {
                Text(live ? "팬 제어 가능" : "읽기 전용")
                    .font(.callout.weight(.medium))
                // 괄호 앞에서 줄을 나눠 "MacBook Pro / (Apple M5 Pro)"처럼 의미 단위로 끊는다.
                Text(viewModel.snapshot.machineModel.replacingOccurrences(of: " (", with: "\n("))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("대시보드") {
    FanControlDashboardView(viewModel: FanControlViewModel(service: PreviewMockService()))
        .frame(width: 1080, height: 720)
}
