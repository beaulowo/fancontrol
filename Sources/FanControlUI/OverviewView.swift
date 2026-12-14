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
                OverviewHeader(viewModel: viewModel)
                PinnedStrip(viewModel: viewModel)
                FanSection(viewModel: viewModel, showCurves: showCurves)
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

/// 팬 카드 묶음. 모든 팬이 같은 설정을 따르면 제어를 머리글 한 줄로 모으고, 팬마다 다르면 카드마다 둔다.
struct FanSection: View {
    let viewModel: FanControlViewModel
    let showCurves: () -> Void

    var body: some View {
        let synced = viewModel.activePreset?.syncAllFans ?? true
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Text("팬").font(.title3.weight(.semibold))
                Spacer(minLength: 12)
                if synced, let first = viewModel.fans.first {
                    AllFansControls(viewModel: viewModel, reference: first, showCurves: showCurves)
                }
            }
            .frame(minHeight: 30)

            FanGrid(viewModel: viewModel, showsControls: !synced, showCurves: showCurves)
        }
    }
}

/// 모든 팬에 함께 적용되는 제어. 고정 속도는 모든 팬이 낼 수 있는 구간 안에서만 고른다.
private struct AllFansControls: View {
    let viewModel: FanControlViewModel
    let reference: FanSnapshot
    let showCurves: () -> Void

    var body: some View {
        let fans = viewModel.fans
        let lower = fans.map(\.minRPM).max() ?? reference.minRPM
        let upper = max(lower + 1, fans.map(\.maxRPM).min() ?? reference.maxRPM)

        HStack(spacing: 12) {
            Picker("모든 팬 제어 방식", selection: Binding(
                get: { ModeKind(reference.appliedMode) },
                set: { viewModel.setMode(viewModel.mode($0, startingFrom: reference), forFan: nil) }
            )) {
                ForEach(ModeKind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            switch reference.appliedMode {
            case .constant(let rpm):
                CommittingSlider(
                    value: min(max(Double(rpm), lower), upper),
                    range: lower...upper,
                    step: 50,
                    commit: { viewModel.setMode(.constant(rpm: Int($0)), forFan: nil) },
                    labelAxis: .horizontal,
                    accessibilityTitle: "모든 팬 고정 속도"
                ) { value in
                    Text("\(Format.rpm(value)) RPM")
                        .monospacedDigit()
                        .fontWeight(.medium)
                        .frame(minWidth: 84, alignment: .trailing)
                }
                .frame(width: 300)
            case .sensorCurve:
                Button("커브 편집", systemImage: "chart.xyaxis.line", action: showCurves)
                    .buttonStyle(.glass)
            case .auto:
                EmptyView()
            }
        }
    }
}

/// 팬이 2개 이상이면 2열, 같은 줄의 카드는 높이를 맞춘다.
struct FanGrid: View {
    let viewModel: FanControlViewModel
    /// 팬마다 다르게 제어할 때만 카드 안에 제어를 둔다.
    let showsControls: Bool
    let showCurves: () -> Void

    var body: some View {
        let fans = viewModel.fans
        let columns = fans.count >= 2 ? 2 : 1
        // 한 카드라도 고정 속도면 슬라이더 줄 높이를 모든 카드에 확보해 구분선 위치를 맞춘다.
        let reservesSlider = fans.contains { if case .constant = $0.appliedMode { return true } else { return false } }
        let rows = stride(from: 0, to: fans.count, by: columns).map { Array(fans[$0..<min($0 + columns, fans.count)]) }

        Grid(horizontalSpacing: 16, verticalSpacing: 16) {
            ForEach(rows, id: \.first?.id) { row in
                GridRow {
                    ForEach(row) { fan in
                        FanCard(
                            viewModel: viewModel, fan: fan, showsControls: showsControls,
                            reservesSliderRow: reservesSlider, showCurves: showCurves)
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
    var showsControls: Bool = true
    var reservesSliderRow: Bool = false
    let showCurves: () -> Void

    var body: some View {
        let kind = ModeKind(fan.appliedMode)
        let tint: Color = fan.isOverriddenByEmergency ? .red : .accentColor
        let live = viewModel.snapshot.isControlLive
        // 읽기 전용이면 계산한 목표는 아직 팬에 보내지 않은 값이다.
        let isPreview = !live && fan.computedTargetRPM != nil

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 12) {
                    SpinningFan(rpm: fan.actualRPM, maxRPM: fan.maxRPM, size: 26, tint: tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(fan.name).font(.headline)
                        Text(modeSummary).foregroundStyle(.secondary).lineLimit(1)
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

            if showsControls {
                // 같은 줄의 다른 카드가 더 길면 남는 높이를 여기서 흡수해 아래 모드 영역을 바닥에 맞춘다.
                Spacer(minLength: 14)

                Divider()

                modeControls(kind: kind)
                    .padding(.top, 14)
            }
        }
        .card(fillsHeight: true)
        .accessibilityElement(children: .contain)
    }

    /// 모드 선택 줄. 오른쪽 끝에는 모드별 보조 동작이나 값이 오고, 고정 속도일 때만 아래에 슬라이더가 붙는다.
    @ViewBuilder
    private func modeControls(kind: ModeKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Picker("제어 방식", selection: Binding(
                    get: { kind },
                    set: { viewModel.setMode(viewModel.mode($0, startingFrom: fan), forFan: fan.id) }
                )) {
                    ForEach(ModeKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                Spacer(minLength: 0)

                if case .sensorCurve = fan.appliedMode {
                    Button("커브 편집", systemImage: "chart.xyaxis.line", action: showCurves)
                        .buttonStyle(.glass)
                }
            }
            .frame(minHeight: 30)

            if case .constant(let rpm) = fan.appliedMode {
                CommittingSlider(
                    value: Double(rpm),
                    range: fan.minRPM...max(fan.minRPM + 1, fan.maxRPM),
                    step: 50,
                    commit: { viewModel.setMode(.constant(rpm: Int($0)), forFan: fan.id) },
                    accessibilityTitle: "\(fan.name) 고정 속도"
                ) { value in
                    HStack {
                        Text("고정 속도")
                        Spacer()
                        Text("\(Format.rpm(value)) RPM").monospacedDigit().fontWeight(.medium)
                    }
                }
                .frame(height: Self.sliderRowHeight, alignment: .top)
            } else if reservesSliderRow {
                Color.clear.frame(height: Self.sliderRowHeight)
            }
        }
    }

    private static let sliderRowHeight: CGFloat = 44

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
