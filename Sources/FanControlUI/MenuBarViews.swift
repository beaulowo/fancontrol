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

            if !viewModel.helperStatus.isLiveCapable {
                PopoverHelperRow(viewModel: viewModel)
            }

            PopoverSection(title: "프리셋") {
                PopoverPresetGrid(viewModel: viewModel)
            }

            if !viewModel.fans.isEmpty {
                PopoverSection(title: "팬") {
                    VStack(spacing: 12) {
                        ForEach(viewModel.fans) { fan in
                            PopoverFanRow(viewModel: viewModel, fan: fan)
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
                    .controlSize(.large)
                Spacer()
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("종료", systemImage: "power")
                }
                .buttonStyle(.glass)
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
                    Text("열 부하").foregroundStyle(.secondary)
                    Text(snapshot.thermalPressure.localizedTitle)
                }
            } icon: {
                Image(systemName: snapshot.thermalPressure.symbol)
                    .foregroundStyle(snapshot.thermalPressure.tint)
            }
        }
        .font(.callout.weight(.medium))
    }
}

private struct PopoverSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            content()
        }
    }
}

private struct PopoverHelperRow: View {
    let viewModel: FanControlViewModel

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.shield")
                .font(.title3)
                .foregroundStyle(.orange)
            Text("읽기 전용 미리보기")
                .fontWeight(.medium)
            Spacer()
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
        .buttonStyle(.glass)
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                        .foregroundStyle(selected ? Color.white : Color.primary)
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
    let viewModel: FanControlViewModel
    let fan: FanSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                SpinningFan(rpm: fan.actualRPM, maxRPM: fan.maxRPM, size: 16)
                VStack(alignment: .leading, spacing: 0) {
                    Text(fan.name)
                    Text(fan.actualRPM > 0 ? "\(Format.rpm(fan.actualRPM)) RPM" : "정지")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Picker("제어 방식", selection: Binding(
                    get: { ModeKind(fan.appliedMode) },
                    set: { viewModel.setMode(viewModel.mode($0, startingFrom: fan), forFan: fan.id) }
                )) {
                    ForEach(ModeKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            RPMRangeBar(
                actual: fan.actualRPM,
                target: fan.computedTargetRPM ?? fan.targetRPM,
                minRPM: fan.minRPM,
                maxRPM: fan.maxRPM,
                tint: fan.isOverriddenByEmergency ? .red : .accentColor,
                height: 6
            )
            if case .constant(let rpm) = fan.appliedMode {
                CommittingSlider(
                    value: Double(rpm),
                    range: fan.minRPM...max(fan.minRPM + 1, fan.maxRPM),
                    step: 50,
                    commit: { viewModel.setMode(.constant(rpm: Int($0)), forFan: fan.id) }
                ) { value in
                    HStack {
                        Text("고정 속도").foregroundStyle(.secondary)
                        Spacer()
                        Text("\(Format.rpm(value)) RPM").monospacedDigit()
                    }
                }
            }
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
