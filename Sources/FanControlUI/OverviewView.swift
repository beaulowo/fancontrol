import SwiftUI
import FanControlContracts

struct OverviewView: View {
    let viewModel: FanControlViewModel

    @State private var dismissedConflicts: Set<String> = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                banners
                OverviewHeader(viewModel: viewModel)
                PinnedStrip(viewModel: viewModel)
                FanSection(viewModel: viewModel)
                TimelineCard(viewModel: viewModel)
            }
            .padding(24)
            .frame(maxWidth: 1280, alignment: .leading)
            .frame(maxWidth: .infinity)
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
                message: "\(conflicts.map(\.displayName).joined(separator: ", ")) 실행 중에는 설정이 적용되지 않습니다. 그 앱을 종료하면 지금 고른 설정이 다시 적용됩니다."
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
                // 복귀하면 자동 전환도 꺼지므로, 켜져 있을 때는 이름에 그 결과를 드러낸다.
                Button(viewModel.configuration.automation.isEnabled ? "자동으로 복귀하고 자동 전환 끄기" : "자동으로 복귀") {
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
                message: "시스템 설정의 로그인 항목에서 FanControl을 허용하면 지금 고른 설정이 팬에 적용됩니다."
            ) {
                Button("상태 확인") { Task { await viewModel.refreshHelperStatus() } }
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
                message: "제어 권한 도우미를 등록하면 지금 고른 설정이 팬에 적용됩니다."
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
    /// false이면 스크롤 없이 원래 폭을 그대로 쓴다(한 줄 머리글 배치 판정용).
    var scrolls: Bool = true
    @Namespace private var glassNamespace

    static let pillHeight: CGFloat = 34

    var body: some View {
        Group {
            if scrolls {
                ScrollView(.horizontal) { pills }
                    .scrollIndicators(.never)
            } else {
                pills.fixedSize()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("프리셋")
    }

    private var pills: some View {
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

    private func pill(_ preset: FanPreset) -> some View {
        let selected = preset.id == viewModel.activePresetID
        return Button {
            withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0)) {
                viewModel.selectPreset(preset.id)
            }
        } label: {
            Label(preset.name, systemImage: preset.symbolName)
                .labelStyle(.titleAndIcon)
                .font(.body.weight(selected ? .semibold : .regular))
                .modifier(PillForeground(selected: selected))
                .lineLimit(1)
                .padding(.horizontal, 14)
                .frame(height: Self.pillHeight)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .modifier(SelectablePillSurface(selected: selected, reduceTransparency: reduceTransparency))
        .glassEffectID(preset.id, in: glassNamespace)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// 프리셋 선택과 시스템 상태를 한 줄로 묶는다. 폭이 모자라면 두 줄로 나누되 양 끝 정렬은 유지한다.
struct OverviewHeader: View {
    let viewModel: FanControlViewModel

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                PresetSwitcher(viewModel: viewModel, scrolls: false)
                Spacer(minLength: 0)
                SystemContextRow(viewModel: viewModel)
            }
            VStack(alignment: .leading, spacing: 10) {
                PresetSwitcher(viewModel: viewModel)
                SystemContextRow(viewModel: viewModel)
            }
        }
    }
}

struct SystemContextRow: View {
    let viewModel: FanControlViewModel

    var body: some View {
        let snapshot = viewModel.snapshot
        HStack(spacing: 8) {
            if let reason = snapshot.activeAutomationReason {
                StatusPill(symbol: "app.badge", title: reason, detail: "자동 전환", tint: .accentColor, height: PresetSwitcher.pillHeight)
            }
            StatusPill(
                symbol: snapshot.isLowPowerMode ? "battery.25percent" : snapshot.powerSource.symbolName,
                title: snapshot.isLowPowerMode ? PowerSourceState.lowPowerMode.localizedTitle : snapshot.powerSource.localizedTitle,
                tint: snapshot.powerSource == .acPower ? .green : .yellow,
                height: PresetSwitcher.pillHeight
            )
            StatusPill(
                symbol: snapshot.thermalPressure.symbol,
                title: snapshot.thermalPressure.localizedTitle,
                detail: "열 부하",
                tint: snapshot.thermalPressure.tint,
                height: PresetSwitcher.pillHeight
            )
        }
        .fixedSize()
        .padding(.vertical, 2)
    }
}

// MARK: - 팬

struct FanSection: View {
    let viewModel: FanControlViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("팬").font(.title3.weight(.semibold))
            FanGrid(viewModel: viewModel)
        }
    }
}

/// 팬이 2개 이상이면 2열, 같은 줄의 카드는 높이를 맞춘다.
struct FanGrid: View {
    let viewModel: FanControlViewModel

    var body: some View {
        let fans = viewModel.fans
        let columns = fans.count >= 2 ? 2 : 1
        let rows = stride(from: 0, to: fans.count, by: columns).map { Array(fans[$0..<min($0 + columns, fans.count)]) }

        Grid(horizontalSpacing: 16, verticalSpacing: 16) {
            ForEach(rows, id: \.first?.id) { row in
                GridRow {
                    ForEach(row) { fan in
                        FanCard(viewModel: viewModel, fan: fan)
                    }
                    if row.count < columns {
                        Color.clear.gridCellUnsizedAxes([.vertical])
                    }
                }
            }
        }
    }
}

// MARK: - 팬 카드

struct FanCard: View {
    let viewModel: FanControlViewModel
    let fan: FanSnapshot

    var body: some View {
        let tint: Color = fan.isOverriddenByEmergency ? .red : .accentColor
        let live = viewModel.snapshot.isControlLive
        // 읽기 전용이면 계산한 목표는 아직 팬에 보내지 않은 값이다.
        let isPreview = !live && fan.computedTargetRPM != nil

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                SpinningFan(fan: fan, size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(fan.name).font(.headline)
                    Text(modeSummary).foregroundStyle(.primary.opacity(0.75)).lineLimit(1)
                }
                Spacer(minLength: 8)
                if fan.isOverriddenByEmergency {
                    StatusPill(symbol: "exclamationmark.triangle", title: "비상 냉각", tint: .red)
                }
            }

            HStack(alignment: .lastTextBaseline) {
                HStack(alignment: .lastTextBaseline, spacing: 5) {
                    Text(Format.rpm(fan.actualRPM))
                        .font(.system(size: 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText(value: fan.actualRPM))
                    Text("RPM").foregroundStyle(.secondary)
                    if fan.actualRPM <= 0 {
                        Text("정지")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(isPreview ? "적용 예정" : "목표").foregroundStyle(.secondary)
                    Text("\(Format.rpm(fan.computedTargetRPM ?? fan.targetRPM)) RPM")
                        .monospacedDigit()
                        .fontWeight(.medium)
                }
                .accessibilityElement(children: .combine)
            }

            VStack(spacing: 5) {
                RPMRangeBar(
                    actual: fan.actualRPM,
                    // 막대의 목표 표식은 팬이 실제로 향하는 값만 가리킨다.
                    target: live ? fan.computedTargetRPM ?? fan.targetRPM : fan.targetRPM,
                    minRPM: fan.minRPM,
                    maxRPM: fan.maxRPM,
                    tint: tint,
                    showsMinimum: true
                )
                RPMScaleLabels(minRPM: fan.minRPM, maxRPM: fan.maxRPM)
            }

            HStack(spacing: 24) {
                Metric(title: "듀티", value: Format.percent(fan.dutyCyclePercent))
                Metric(title: "전력", value: Format.watts(fan.powerWatts))
                Spacer(minLength: 0)
            }
        }
        .card(fillsHeight: true)
        .accessibilityElement(children: .contain)
    }

    private var modeSummary: String {
        switch fan.appliedMode {
        case .auto: return "시스템 자동 제어"
        case .adaptive(let profile): return "\(profile.title) 적응형 제어"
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
        HStack(spacing: 6) {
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
                let columns = Self.columnCount(for: pinned.count)
                let rows = stride(from: 0, to: pinned.count, by: columns).map {
                    Array(pinned[$0..<min($0 + columns, pinned.count)])
                }
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    ForEach(rows, id: \.first?.id) { row in
                        GridRow {
                            ForEach(row) { sensor in
                                SensorTile(viewModel: viewModel, sensor: sensor)
                            }
                            ForEach(row.count..<columns, id: \.self) { _ in
                                Color.clear.gridCellUnsizedAxes([.vertical])
                            }
                        }
                    }
                }
            }
        }
    }

    /// 한 줄 최대 5칸. 5개를 넘으면 줄마다 개수가 고르게 나뉘도록 열 수를 정한다(6 → 3+3, 7 → 4+3).
    static func columnCount(for count: Int) -> Int {
        let maxColumns = 5
        guard count > maxColumns else { return max(count, 1) }
        let rowCount = (count + maxColumns - 1) / maxColumns
        return (count + rowCount - 1) / rowCount
    }
}

struct SensorTile: View {
    let viewModel: FanControlViewModel
    let sensor: SensorReading

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: sensor.kind == .power ? "bolt.fill" : sensor.category.symbolName)
                    .foregroundStyle(.secondary)
                    .frame(width: 16)
                // 좁은 칸에서는 어절 단위로 두 줄까지 쓴다.
                Text(sensor.displayName)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 같은 줄의 다른 칸 제목이 두 줄이면 남는 높이를 여기서 흡수해 값과 보조 줄을 바닥에 맞춘다.
            Spacer(minLength: 8)

            HStack(alignment: .center, spacing: 6) {
                Text(viewModel.formatValue(sensor))
                    .font(.system(size: 24, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .contentTransition(.numericText(value: sensor.value))
                Spacer(minLength: 0)
                if sensor.kind == .temperature {
                    ThermalBadge(celsius: sensor.value, showsTitle: false)
                }
            }
            .padding(.bottom, 6)

            Text(detail)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .card(padding: 14, fillsHeight: true)
        .accessibilityElement(children: .combine)
    }

    /// 모든 칸에 같은 높이의 보조 줄을 둔다. CPU 최대는 평균을, 나머지는 이번 세션의 최고값을 보여준다.
    private var detail: String {
        if sensor.id == "virtual:cpu_max", let avg = viewModel.sensor("virtual:cpu_avg") {
            return "평균 \(viewModel.formatTemperature(avg.value))"
        }
        return "최고 \(viewModel.formatValue(sensor, sensor.maxSessionValue))"
    }
}
