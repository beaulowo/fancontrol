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
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                .overlay(alignment: .bottom) {
                    ZStack {
                        if let notice = viewModel.customNotice {
                            CustomPresetToast(
                                notice: notice,
                                undo: { viewModel.undoCustomChange() },
                                dismiss: { viewModel.dismissCustomNotice(notice.id) }
                            )
                            .padding(.bottom, 24)
                            // 나타난 길로 사라진다. 동작 줄이기에서는 제자리에서 흐려지기만 한다.
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                        }
                    }
                    // 안내에만 애니메이션을 건다. 같은 클릭으로 바뀐 화면 내용까지 함께 움직이지 않게 한다.
                    .animation(
                        reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.35, bounce: 0),
                        value: viewModel.customNotice?.id)
                }
        }
        .onAppear { viewModel.undoManager = undoManager }
        .onChange(of: undoManager) { _, manager in viewModel.undoManager = manager }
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

/// 사용자 설정이 바뀌었다는 짧은 안내. 포인터를 올려 두는 동안에는 사라지지 않는다.
/// 안내가 사라져도 ⌘Z로 되돌릴 수 있다.
private struct CustomPresetToast: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let notice: CustomPresetNotice
    let undo: () -> Void
    let dismiss: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 14) {
            Text(notice.message)
                .fontWeight(.medium)
            Button("되돌리기", action: undo)
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .modifier(SolidOrGlass(shape: Capsule(), reduceTransparency: reduceTransparency))
        .onHover { isHovering = $0 }
        .task(id: notice.id) {
            while true {
                guard (try? await Task.sleep(for: .seconds(6))) != nil else { return }
                if !isHovering {
                    dismiss()
                    return
                }
            }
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
