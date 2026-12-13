import SwiftUI
import FanControlContracts

struct OverviewView: View {
    let viewModel: FanControlViewModel
    let showCurves: () -> Void

    @State private var dismissedConflicts: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                banners
                PresetSwitcher(viewModel: viewModel)
                SystemContextRow(viewModel: viewModel)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 330), spacing: 16)], spacing: 16) {
                    ForEach(viewModel.fans) { fan in
                        FanCard(viewModel: viewModel, fan: fan, showCurves: showCurves)
                    }
                }

                TimelineCard(viewModel: viewModel)
                PinnedStrip(viewModel: viewModel)
            }
            .padding(24)
            .frame(maxWidth: 1280, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await viewModel.restoreAllFansToAuto() }
                } label: {
                    Label("모든 팬 자동으로", systemImage: "arrow.counterclockwise")
                }
                .help("모든 팬을 시스템 자동 제어로 되돌립니다")
            }
        }
    }

    @ViewBuilder
    private var banners: some View {
        let conflicts = viewModel.snapshot.conflictingApps.filter { !dismissedConflicts.contains($0.id) }
        if !conflicts.isEmpty {
            Banner(
                symbol: "exclamationmark.triangle",
                tint: .orange,
                title: "다른 팬 제어 앱이 실행 중입니다",
                message: "\(conflicts.map(\.displayName).joined(separator: ", "))이(가) 함께 팬을 제어하면 설정이 서로 덮어써질 수 있습니다. 한쪽만 사용하는 것이 안전합니다."
            ) {
                Button("닫기") {
                    withAnimation { dismissedConflicts.formUnion(conflicts.map(\.id)) }
                }
            }
        }

        if !viewModel.helperStatus.isLiveCapable {
            HelperBanner(viewModel: viewModel)
        } else if viewModel.snapshot.lastControlError != nil {
            Banner(
                symbol: "exclamationmark.triangle",
                tint: .red,
                title: "마지막 팬 설정이 적용되지 않았습니다",
                message: "잠시 후 다시 시도하거나 모든 팬을 자동으로 되돌리세요."
            ) {
                Button("자동으로 복귀") {
                    Task { await viewModel.restoreAllFansToAuto() }
                }
            }
            .help(viewModel.snapshot.lastControlError ?? "")
        }
    }
}

// MARK: - 배너

struct Banner<Actions: View>: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let symbol: String
    let tint: Color
    let title: String
    var message: String? = nil
    @ViewBuilder var actions: () -> Actions

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2)
                .foregroundStyle(tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                if let message {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            HStack(spacing: 8) { actions() }
                .controlSize(.large)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 18)
        .modifier(SolidOrGlass(
            shape: RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous),
            reduceTransparency: reduceTransparency,
            tint: tint
        ))
        .accessibilityElement(children: .contain)
    }
}

struct HelperBanner: View {
    let viewModel: FanControlViewModel

    var body: some View {
        switch viewModel.helperStatus {
        case .requiresApproval:
            Banner(
                symbol: "exclamationmark.shield",
                tint: .orange,
                title: "읽기 전용 미리보기 모드",
                message: "시스템 설정의 로그인 항목에서 FanControl을 허용하면 팬을 직접 제어할 수 있습니다."
            ) {
                Button("시스템 설정 열기") { viewModel.openLoginItemsSettings() }
                    .buttonStyle(.glassProminent)
            }
        case .unavailable(let reason):
            Banner(
                symbol: "exclamationmark.triangle",
                tint: .secondary,
                title: "읽기 전용 미리보기 모드",
                message: "이 Mac에서는 팬 직접 제어를 사용할 수 없습니다. 온도와 팬 속도는 계속 확인할 수 있습니다."
            ) { EmptyView() }
            .help(reason)
        default:
            Banner(
                symbol: "exclamationmark.shield",
                tint: .orange,
                title: "읽기 전용 미리보기 모드",
                message: "팬 속도를 바꾸려면 제어 권한 도우미를 한 번 등록해야 합니다."
            ) {
                Button {
                    Task { await viewModel.registerHelper() }
                } label: {
                    if viewModel.isHelperBusy {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("권한 도우미 등록")
                    }
                }
                .buttonStyle(.glassProminent)
                .disabled(viewModel.isHelperBusy)
            }
        }
    }
}

// MARK: - 프리셋 스위처

struct PresetSwitcher: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let viewModel: FanControlViewModel
    var compact: Bool = false
    @Namespace private var glassNamespace

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(viewModel.presets) { preset in
                        pill(preset)
                    }
                }
                .padding(.vertical, 2)
                .padding(.horizontal, 1)
            }
        }
        .scrollIndicators(.never)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("프리셋")
    }

    private func pill(_ preset: FanPreset) -> some View {
        let selected = preset.id == viewModel.activePresetID
        return Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.2)) {
                viewModel.selectPreset(preset.id)
            }
        } label: {
            Label(preset.name, systemImage: preset.symbolName)
                .labelStyle(.titleAndIcon)
                .font(.body.weight(selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(SelectablePillSurface(selected: selected, reduceTransparency: reduceTransparency))
        .glassEffectID(preset.id, in: glassNamespace)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct SystemContextRow: View {
    let viewModel: FanControlViewModel

    var body: some View {
        let snapshot = viewModel.snapshot
        HStack(spacing: 8) {
            if let reason = snapshot.activeAutomationReason {
                StatusPill(symbol: "app.badge", title: reason, detail: "자동 전환", tint: .accentColor)
            }
            StatusPill(
                symbol: snapshot.isLowPowerMode ? "battery.25percent" : snapshot.powerSource.symbolName,
                title: snapshot.isLowPowerMode ? PowerSourceState.lowPowerMode.localizedTitle : snapshot.powerSource.localizedTitle,
                tint: snapshot.powerSource == .acPower ? .green : .yellow
            )
            StatusPill(
                symbol: snapshot.thermalPressure.symbol,
                title: snapshot.thermalPressure.localizedTitle,
                detail: "열 부하",
                tint: snapshot.thermalPressure.tint
            )
            Spacer(minLength: 0)
        }
    }
}

// MARK: - 팬 카드

struct FanCard: View {
    let viewModel: FanControlViewModel
    let fan: FanSnapshot
    let showCurves: () -> Void

    var body: some View {
        let kind = ModeKind(fan.appliedMode)
        let tint: Color = fan.isOverriddenByEmergency ? .red : .accentColor

        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                SpinningFan(rpm: fan.actualRPM, maxRPM: fan.maxRPM, size: 26, tint: tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fan.name).font(.headline)
                    Text(modeSummary).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if fan.isOverriddenByEmergency {
                    StatusPill(symbol: "exclamationmark.triangle", title: "비상 냉각", tint: .red)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Format.rpm(fan.actualRPM))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: fan.actualRPM))
                    Text("RPM").foregroundStyle(.secondary)
                }
                if fan.actualRPM <= 0 {
                    Text("정지")
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(.quaternary, in: Capsule())
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("목표").foregroundStyle(.secondary)
                    Text("\(Format.rpm(fan.computedTargetRPM ?? fan.targetRPM)) RPM")
                        .monospacedDigit()
                        .fontWeight(.medium)
                }
            }

            VStack(spacing: 5) {
                RPMRangeBar(
                    actual: fan.actualRPM,
                    target: fan.computedTargetRPM ?? fan.targetRPM,
                    minRPM: fan.minRPM,
                    maxRPM: fan.maxRPM,
                    tint: tint
                )
                HStack {
                    Text("최소 \(Format.rpm(fan.minRPM))")
                    Spacer()
                    Text("최대 \(Format.rpm(fan.maxRPM))")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }

            HStack(spacing: 20) {
                Metric(title: "듀티", value: Format.percent(fan.dutyCyclePercent))
                Metric(title: "전력", value: Format.watts(fan.powerWatts))
                Spacer()
            }

            Divider()

            Picker("제어 방식", selection: Binding(
                get: { kind },
                set: { viewModel.setMode(viewModel.mode($0, startingFrom: fan), forFan: fan.id) }
            )) {
                ForEach(ModeKind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            switch fan.appliedMode {
            case .constant(let rpm):
                CommittingSlider(
                    value: Double(rpm),
                    range: fan.minRPM...max(fan.minRPM + 1, fan.maxRPM),
                    step: 50,
                    commit: { viewModel.setMode(.constant(rpm: Int($0)), forFan: fan.id) }
                ) { value in
                    HStack {
                        Text("고정 속도")
                        Spacer()
                        Text("\(Format.rpm(value)) RPM").monospacedDigit().fontWeight(.medium)
                    }
                }
            case .sensorCurve:
                Button("커브 편집", systemImage: "chart.xyaxis.line", action: showCurves)
                    .buttonStyle(.glass)
            case .auto:
                EmptyView()
            }
        }
        .card()
        .accessibilityElement(children: .contain)
    }

    private var modeSummary: String {
        switch fan.appliedMode {
        case .auto: return "시스템 자동 제어"
        case .constant: return "고정 속도"
        case .sensorCurve(let curve):
            let name = viewModel.sensor(curve.sensorID)?.displayName ?? "센서"
            let temp = viewModel.sensor(curve.sensorID).map { viewModel.formatTemperature($0.value) } ?? ""
            return "\(name) \(temp) 기준 커브"
        }
    }
}

struct Metric: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).foregroundStyle(.secondary)
            Text(value).monospacedDigit().fontWeight(.medium)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 고정 센서

struct PinnedStrip: View {
    let viewModel: FanControlViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("고정한 센서").font(.title3.weight(.semibold))
            let pinned = viewModel.pinnedSensors
            if pinned.isEmpty {
                Text("센서 화면에서 핀을 눌러 여기에 추가할 수 있습니다.")
                    .foregroundStyle(.secondary)
                    .card()
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                    ForEach(pinned) { sensor in
                        SensorTile(viewModel: viewModel, sensor: sensor)
                    }
                }
            }
        }
    }
}

struct SensorTile: View {
    let viewModel: FanControlViewModel
    let sensor: SensorReading

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: sensor.kind == .power ? "bolt.fill" : sensor.category.symbolName)
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                Text(sensor.displayName).lineLimit(1)
                Spacer(minLength: 0)
                if sensor.kind == .temperature {
                    ThermalBadge(celsius: sensor.value, showsTitle: false)
                }
            }
            Text(viewModel.formatValue(sensor))
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText(value: sensor.value))
            if sensor.id == "virtual:cpu_max", let avg = viewModel.sensor("virtual:cpu_avg") {
                Text("평균 \(viewModel.formatTemperature(avg.value))")
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}
