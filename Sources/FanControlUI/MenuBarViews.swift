import SwiftUI
import AppKit
import FanControlContracts

// MARK: - 메뉴바 라벨

public struct FanControlMenuBarLabel: View {
    private let viewModel: FanControlViewModel

    public init(viewModel: FanControlViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let prefs = viewModel.preferences
        let temp = viewModel.formatTemperature(viewModel.sensor(prefs.menuBarSensorID)?.value)
        let fan = viewModel.fans.first { $0.id == prefs.menuBarFanIndex } ?? viewModel.fans.first
        let rpm = Format.rpm(fan?.actualRPM)

        Group {
            switch prefs.menuBarStyle {
            case .iconOnly:
                Image(systemName: "fan.fill")
            case .temperature:
                HStack(spacing: 4) {
                    Image(systemName: "fan.fill")
                    Text(temp).monospacedDigit()
                }
            case .rpm:
                HStack(spacing: 4) {
                    Image(systemName: "fan.fill")
                    Text(rpm).monospacedDigit()
                }
            case .compactTwoLine:
                // 메뉴바 항목은 단일 줄 Text/Image만 그대로 그리므로 두 줄 배치는 템플릿 이미지로 렌더링한다.
                Image(nsImage: Self.twoLineImage(top: temp, bottom: "\(rpm) RPM"))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("FanControl")
        .accessibilityValue("\(temp), \(rpm) RPM")
    }

    @MainActor
    private static func twoLineImage(top: String, bottom: String) -> NSImage {
        let content = HStack(spacing: 3) {
            Image(systemName: "fan.fill")
                .font(.system(size: 13, weight: .medium))
            VStack(alignment: .leading, spacing: -1) {
                Text(top)
                Text(bottom)
            }
            // 메뉴바 높이(22pt)에 두 줄을 넣기 위해 이 위치에서만 작은 글꼴을 쓴다.
            .font(.system(size: 9.5, weight: .semibold))
            .monospacedDigit()
        }
        .foregroundStyle(.black)
        .frame(height: 22)
        .fixedSize()

        let renderer = ImageRenderer(content: content)
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        let image = renderer.nsImage ?? NSImage(systemSymbolName: "fan.fill", accessibilityDescription: nil) ?? NSImage()
        image.isTemplate = true
        return image
    }
}

// MARK: - 메뉴바 팝오버

public struct FanControlMenuBarPopover: View {
    private let viewModel: FanControlViewModel
    private let openDashboard: () -> Void

    public init(viewModel: FanControlViewModel, openDashboard: @escaping () -> Void) {
        self.viewModel = viewModel
        self.openDashboard = openDashboard
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header

            notices

            PopoverSection(title: "프리셋") {
                PopoverPresetGrid(viewModel: viewModel)
            } accessory: {
                if let reason = viewModel.snapshot.activeAutomationReason {
                    HStack(spacing: 4) {
                        Text("자동 전환").foregroundStyle(.primary.opacity(0.75))
                        Text(reason).fontWeight(.medium)
                    }
                    .font(.callout)
                    .lineLimit(1)
                    .accessibilityElement(children: .combine)
                }
            }

            if !viewModel.fans.isEmpty {
                PopoverSection(title: "팬") {
                    VStack(spacing: 12) {
                        ForEach(viewModel.fans) { fan in
                            PopoverFanRow(fan: fan, isControlLive: viewModel.snapshot.isControlLive)
                        }
                    }
                }
            }

            if !viewModel.pinnedSensors.isEmpty {
                PopoverSection(title: "센서") {
                    VStack(spacing: 6) {
                        ForEach(viewModel.pinnedSensors) { sensor in
                            PopoverSensorCell(viewModel: viewModel, sensor: sensor)
                        }
                    }
                }
            }

            Divider()

            HStack {
                Button("대시보드 열기", systemImage: "gauge.with.dots.needle.33percent", action: openDashboard)
                    .buttonStyle(.glassProminent)
                    .tint(.indigo)
                    .controlSize(.large)
                Spacer()
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("종료", systemImage: "power")
                }
                .buttonStyle(.glassProminent)
                .tint(.red)
                .controlSize(.large)
                .keyboardShortcut("q")
            }
        }
        .padding(16)
        .frame(width: 352)
    }

    private var header: some View {
        let snapshot = viewModel.snapshot
        return HStack(spacing: 8) {
            Label {
                Text(snapshot.isLowPowerMode ? PowerSourceState.lowPowerMode.localizedTitle : snapshot.powerSource.localizedTitle)
            } icon: {
                Image(systemName: snapshot.isLowPowerMode ? "battery.25percent" : snapshot.powerSource.symbolName)
                    .foregroundStyle(snapshot.powerSource == .acPower ? Color.green : Color.yellow)
            }
            Spacer()
            Label {
                HStack(spacing: 4) {
                    Text("열 부하").foregroundStyle(.primary.opacity(0.75))
                    Text(snapshot.thermalPressure.localizedTitle)
                }
            } icon: {
                Image(systemName: snapshot.thermalPressure.symbol)
                    .foregroundStyle(snapshot.thermalPressure.tint)
            }
        }
        .font(.callout.weight(.medium))
    }

    /// 지금 설정이 팬에 그대로 적용되지 않는 이유. 색만으로 알리지 않도록 기호와 문구를 함께 쓴다.
    @ViewBuilder
    private var notices: some View {
        let snapshot = viewModel.snapshot
        if snapshot.fans.contains(where: \.isOverriddenByEmergency) {
            let safety = viewModel.configuration.safety
            let recovery = viewModel.preferences.temperatureUnit.format(
                safety.emergencyThresholdC - safety.emergencyRecoveryDeltaC)
            PopoverNotice(
                symbol: "exclamationmark.triangle.fill",
                tint: .red,
                title: "비상 냉각 중",
                isProminent: true
            ) { EmptyView() }
            // 끝나는 조건은 화면에 늘어놓지 않고 포인터를 올렸을 때만 보여 준다.
            .help("\(recovery) 아래로 내려가면 원래 설정으로 돌아갑니다.")
        }
        if !viewModel.helperStatus.isLiveCapable {
            PopoverHelperRow(viewModel: viewModel)
        } else if !snapshot.conflictingApps.isEmpty {
            PopoverNotice(
                symbol: "exclamationmark.triangle",
                tint: .orange,
                title: "\(snapshot.conflictingApps.map(\.displayName).joined(separator: ", ")) 실행 중",
                detail: "종료하면 지금 고른 설정이 적용됩니다."
            ) { EmptyView() }
        } else if let error = snapshot.lastControlError {
            PopoverNotice(
                symbol: "exclamationmark.triangle",
                tint: .red,
                title: "팬 설정이 적용되지 않았습니다",
                detail: "잠시 후 다시 시도합니다."
            ) { EmptyView() }
            .help(error)
        }
    }
}

private struct PopoverSection<Content: View, Accessory: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.headline)
                Spacer(minLength: 8)
                accessory()
            }
            content()
        }
    }
}

extension PopoverSection where Accessory == EmptyView {
    init(title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, content: content, accessory: { EmptyView() })
    }
}

/// 팝오버 상단의 안내. 제목은 상황을, 보조 문구는 결과나 해결 방법을 한 줄로 말한다.
/// 버튼은 문구 아래에 둔다. 옆에 두면 문구 폭이 좁아져 줄이 바뀐다.
private struct PopoverNotice<Accessory: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    var detail: String? = nil
    /// 비상 상황처럼 바로 눈에 띄어야 하는 안내. 제목을 키우고 바탕색을 진하게 한다.
    var isProminent = false
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(isProminent ? .title3.weight(.semibold) : .body.weight(.medium))
                if let detail {
                    Text(detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if Accessory.self != EmptyView.self {
                    accessory()
                        .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.glass)
        .padding(10)
        .background(
            tint.opacity(isProminent ? 0.2 : 0.12),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

private struct PopoverHelperRow: View {
    let viewModel: FanControlViewModel

    var body: some View {
        PopoverNotice(
            symbol: "exclamationmark.shield",
            tint: .orange,
            title: "읽기 전용 미리보기",
            detail: detail
        ) {
            switch viewModel.helperStatus {
            case .requiresApproval:
                Button("시스템 설정 열기") { viewModel.openLoginItemsSettings() }
            case .notRegistered:
                Button("권한 도우미 등록") { Task { await viewModel.registerHelper() } }
                    .disabled(viewModel.isHelperBusy)
            default:
                EmptyView()
            }
        }
    }

    private var detail: String? {
        switch viewModel.helperStatus {
        case .requiresApproval: return "허용하면 지금 고른 설정이 적용됩니다."
        case .notRegistered: return "등록하면 지금 고른 설정이 적용됩니다."
        default: return nil
        }
    }
}

private struct PopoverPresetGrid: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let viewModel: FanControlViewModel

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
                ForEach(viewModel.presets) { preset in
                    let selected = preset.id == viewModel.activePresetID
                    Button {
                        viewModel.selectPreset(preset.id)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: preset.symbolName)
                                .font(.system(size: 15))
                            Text(preset.name)
                                .lineLimit(1)
                                .minimumScaleFactor(0.9)
                        }
                        .fontWeight(selected ? .semibold : .regular)
                        .modifier(PillForeground(selected: selected))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .modifier(PresetTileSurface(selected: selected, reduceTransparency: reduceTransparency))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }
}

private struct PresetTileSurface: ViewModifier {
    let selected: Bool
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        if reduceTransparency {
            content
                .background(selected ? Color.accentColor : Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.stroke(Color.primary.opacity(selected ? 0 : 0.12), lineWidth: 1))
        } else {
            content.glassEffect(
                selected ? Glass.regular.tint(.accentColor).interactive() : Glass.regular.interactive(),
                in: shape
            )
        }
    }
}

private struct PopoverFanRow: View {
    @Environment(\.colorScheme) private var colorScheme
    let fan: FanSnapshot
    let isControlLive: Bool

    var body: some View {
        let tint: Color = fan.isOverriddenByEmergency ? .red : .accentColor
        let iconColor: Color = colorScheme == .dark ? .white : .black
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                SpinningFan(
                    rpm: fan.actualRPM, maxRPM: fan.maxRPM, size: 16,
                    tint: fan.isOverriddenByEmergency ? .red : iconColor.opacity(0.85)
                )
                Text(fan.name)
                Spacer()
                Text(fan.actualRPM > 0 ? "\(Format.rpm(fan.actualRPM)) RPM" : "정지")
                    .monospacedDigit()
                    .fontWeight(.medium)
                    .foregroundStyle(fan.actualRPM > 0 ? .primary : .secondary)
            }
            RPMRangeBar(
                actual: fan.actualRPM,
                // 읽기 전용이면 계산한 목표는 아직 보내지 않은 값이므로 팬이 실제로 향하는 값만 표시한다.
                target: isControlLive ? fan.computedTargetRPM ?? fan.targetRPM : fan.targetRPM,
                minRPM: fan.minRPM,
                maxRPM: fan.maxRPM,
                tint: tint,
                height: 6
            )
        }
    }
}

private struct PopoverSensorCell: View {
    let viewModel: FanControlViewModel
    let sensor: SensorReading

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: sensor.kind == .temperature ? ThermalLevel(celsius: sensor.value).symbol : "bolt.fill")
                .foregroundStyle(sensor.kind == .temperature ? ThermalLevel(celsius: sensor.value).color : Color.yellow)
                .frame(width: 16)
            Text(sensor.displayName)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(viewModel.formatValue(sensor))
                .monospacedDigit()
                .fontWeight(.medium)
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(sensor.kind == .temperature ? ThermalLevel(celsius: sensor.value).title : "")
    }
}

#Preview("메뉴바 팝오버") {
    FanControlMenuBarPopover(viewModel: FanControlViewModel(service: PreviewMockService()), openDashboard: {})
}

#Preview("메뉴바 라벨") {
    let viewModel = FanControlViewModel(service: PreviewMockService())
    return FanControlMenuBarLabel(viewModel: viewModel)
        .padding()
}
