import SwiftUI
import FanControlContracts

struct CurveSectionView: View {
    let viewModel: FanControlViewModel
    @State private var selectedFanID: Int = 0

    var body: some View {
        let sync = viewModel.activePreset?.syncAllFans ?? true
        let fans = viewModel.fans
        let fan = fans.first { $0.id == selectedFanID } ?? fans.first

        ScrollView {
            VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
                if !viewModel.helperStatus.isLiveCapable {
                    HelperBanner(viewModel: viewModel)
                }

                HStack(alignment: .center, spacing: 16) {
                    CurvePresetMenu(viewModel: viewModel)

                    Spacer(minLength: 12)

                    if !sync, fans.count > 1 {
                        Picker("팬", selection: $selectedFanID) {
                            ForEach(fans) { Text(fanLabel($0)).tag($0.id) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }

                    Toggle("모든 팬 동기화", isOn: Binding(
                        get: { sync },
                        set: { viewModel.setSyncAllFans($0) }
                    ))
                    .toggleStyle(.switch)
                    .fixedSize()
                }
                .frame(minHeight: 34)

                if let fan {
                    let mode = viewModel.presetMode(forFan: fan.id)
                    if case .sensorCurve(let curve) = mode {
                        CurveEditor(
                            viewModel: viewModel,
                            fan: fan,
                            source: curve,
                            isBuiltInPreset: viewModel.activePreset?.isBuiltIn ?? false,
                            commit: { viewModel.setMode(.sensorCurve($0), forFan: fan.id) }
                        )
                        .id(sync ? -1 : fan.id)
                    } else {
                        NotCurveState(kind: ModeKind(mode)) {
                            viewModel.setMode(viewModel.mode(.curve, startingFrom: fan), forFan: fan.id)
                        }
                    }
                } else {
                    ContentUnavailableView("감지된 팬이 없습니다", systemImage: "fan")
                        .frame(maxWidth: .infinity, minHeight: 300)
                }
            }
            .padding(24)
            .frame(maxWidth: 1280, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .onAppear {
            if !viewModel.fans.contains(where: { $0.id == selectedFanID }), let first = viewModel.fans.first {
                selectedFanID = first.id
            }
        }
    }

    private func fanLabel(_ fan: FanSnapshot) -> String {
        fan.name.isEmpty ? "팬 \(fan.id + 1)" : fan.name
    }
}

/// 커브 화면에서 바로 프리셋을 바꿔 보며 커브를 살펴볼 수 있게 한다.
private struct CurvePresetMenu: View {
    let viewModel: FanControlViewModel

    var body: some View {
        HStack(spacing: 10) {
            Text("프리셋").foregroundStyle(.secondary)
            Picker("프리셋", selection: Binding(
                get: { viewModel.activePresetID },
                set: { viewModel.selectPreset($0) }
            )) {
                ForEach(viewModel.presets) { preset in
                    Label(preset.name, systemImage: preset.symbolName).tag(preset.id)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
    }
}

private struct NotCurveState: View {
    let kind: ModeKind
    let enable: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "chart.xyaxis.line")
                .font(.system(size: 36))
                .foregroundStyle(.secondary)
            Text(kind == .auto ? "지금은 시스템 자동 제어 중입니다" : "지금은 고정 속도로 동작 중입니다")
                .font(.title3.weight(.semibold))
            Text("온도에 따라 팬 속도를 정하려면 커브 제어로 바꾸세요.")
                .foregroundStyle(.secondary)
            Button("커브로 제어하기", systemImage: "chart.xyaxis.line", action: enable)
                .buttonStyle(.glassProminent)
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, minHeight: 320)
        .card()
    }
}

// MARK: - 편집기

private struct CurveEditor: View {
    let viewModel: FanControlViewModel
    let fan: FanSnapshot
    let source: FanCurve
    let isBuiltInPreset: Bool
    let commit: (FanCurve) -> Void

    @State private var draft: FanCurve
    @State private var selectedPointID: UUID?
    @State private var isDragging = false

    init(viewModel: FanControlViewModel, fan: FanSnapshot, source: FanCurve, isBuiltInPreset: Bool, commit: @escaping (FanCurve) -> Void) {
        self.viewModel = viewModel
        self.fan = fan
        self.source = source
        self.isBuiltInPreset = isBuiltInPreset
        self.commit = commit
        var sorted = source
        sorted.points.sort { $0.temperatureC < $1.temperatureC }
        _draft = State(initialValue: sorted)
    }

    var body: some View {
        let unit = viewModel.preferences.temperatureUnit
        let linked = viewModel.sensor(draft.sensorID)
        let live = livePoint(linkedTemp: linked?.value)

        VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("팬 커브").font(.title3.weight(.semibold))
                    Spacer()
                    if let live {
                        HStack(spacing: 6) {
                            Circle().fill(Color.accentColor).frame(width: 8, height: 8)
                            Text("현재")
                                .foregroundStyle(.secondary)
                            Text("\(viewModel.formatTemperature(live.temp))  \(Format.rpm(live.rpm)) RPM")
                                .monospacedDigit()
                                .fontWeight(.medium)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }

                CurveCanvas(
                    curve: $draft,
                    selectedID: $selectedPointID,
                    isDragging: $isDragging,
                    minRPM: fan.minRPM,
                    maxRPM: fan.maxRPM,
                    unit: unit,
                    livePoint: live,
                    onCommit: { commit(draft) }
                )
                .frame(height: 360)

                HStack(spacing: 12) {
                    if let index = selectedIndex {
                        let point = draft.points[index]
                        Text("지점 \(index + 1)").fontWeight(.medium)
                        Text("\(unit.format(point.temperatureC, decimals: true))  \(Format.rpm(Double(point.rpm))) RPM")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Button("삭제", systemImage: "trash", role: .destructive, action: deleteSelected)
                            .disabled(draft.points.count <= 2)
                            .help(draft.points.count <= 2 ? "커브에는 최소 2개의 지점이 필요합니다" : "선택한 지점 삭제")
                    } else {
                        Text("빈 곳을 두 번 클릭하면 지점이 추가되고, 선택한 지점은 Delete 키로 지울 수 있습니다.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("지점 추가", systemImage: "plus", action: addPointInWidestGap)
                }
                .font(.callout)
                .frame(minHeight: 28)
            }
            .card()

            tuning(unit: unit)
                .card()

            if isBuiltInPreset {
                Label("기본 프리셋을 고치면 사용자 설정에 저장됩니다.", systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
        }
        .onChange(of: source) { _, newValue in
            guard !isDragging else { return }
            var sorted = newValue
            sorted.points.sort { $0.temperatureC < $1.temperatureC }
            if sorted != draft { draft = sorted }
        }
    }

    // MARK: 조정

    /// 왼쪽 이름 열은 고정 폭, 오른쪽 끝에는 각 줄의 값이나 스위치가 같은 선에 놓인다.
    private func tuning(unit: TemperatureUnit) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 20) {
            GridRow(alignment: .center) {
                tuningLabel("연결 센서")
                HStack(spacing: 12) {
                    Picker("연결 센서", selection: Binding(
                        get: { draft.sensorID },
                        set: { draft.sensorID = $0; commit(draft) }
                    )) {
                        if viewModel.sensor(draft.sensorID) == nil {
                            Text("알 수 없는 센서").tag(draft.sensorID)
                        }
                        ForEach(SensorCategory.allCases) { category in
                            let items = viewModel.temperatureSensors.filter { $0.category == category }
                            if !items.isEmpty {
                                Section(category.localizedTitle) {
                                    ForEach(items) { Text($0.displayName).tag($0.id) }
                                }
                            }
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Spacer(minLength: 12)
                    Text(viewModel.formatTemperature(viewModel.sensor(draft.sensorID)?.value))
                        .monospacedDigit()
                        .fontWeight(.medium)
                        .accessibilityLabel("현재 온도")
                }
            }
            GridRow(alignment: .firstTextBaseline) {
                tuningLabel("감속 여유 온도")
                CommittingSlider(
                    value: draft.hysteresisC,
                    range: 0.5...10.0,
                    step: 0.5,
                    commit: { draft.hysteresisC = $0; commit(draft) },
                    accessibilityTitle: "감속 여유 온도"
                ) { value in
                    sliderHeader(hint: "온도가 이만큼 내려가야 속도를 낮춥니다", value: deltaString(value, unit: unit))
                }
            }
            GridRow(alignment: .firstTextBaseline) {
                tuningLabel("속도 변화 한도")
                CommittingSlider(
                    value: Double(draft.maxRampRPMPerSecond),
                    range: 100...3000,
                    step: 50,
                    commit: { draft.maxRampRPMPerSecond = Int($0); commit(draft) },
                    accessibilityTitle: "속도 변화 한도"
                ) { value in
                    sliderHeader(hint: "값이 낮을수록 속도가 부드럽게 바뀝니다", value: "\(Format.rpm(value)) RPM/초")
                }
            }
            GridRow(alignment: .center) {
                tuningLabel("저온 정지")
                HStack(spacing: 12) {
                    Text("첫 지점 미만에서 0 RPM 정지 허용")
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 12)
                    Toggle("저온 정지", isOn: Binding(
                        get: { draft.allowZeroRPMBelowFirstPoint },
                        set: { draft.allowZeroRPMBelowFirstPoint = $0; commit(draft) }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .accessibilityHint("첫 지점 미만에서 0 RPM 정지 허용")
                }
            }
        }
    }

    private func tuningLabel(_ title: String) -> some View {
        Text(title)
            .fontWeight(.medium)
            .frame(width: 112, alignment: .leading)
    }

    private func sliderHeader(hint: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(hint)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 12)
            Text(value).monospacedDigit().fontWeight(.medium)
        }
    }

    private func deltaString(_ celsiusDelta: Double, unit: TemperatureUnit) -> String {
        switch unit {
        case .celsius: return String(format: "%.1f°C", celsiusDelta)
        case .fahrenheit: return String(format: "%.1f°F", celsiusDelta * 9 / 5)
        }
    }

    // MARK: 지점

    private var selectedIndex: Int? {
        guard let selectedPointID else { return nil }
        return draft.points.firstIndex { $0.id == selectedPointID }
    }

    private func deleteSelected() {
        guard let index = selectedIndex, draft.points.count > 2 else { return }
        draft.points.remove(at: index)
        selectedPointID = nil
        commit(draft)
    }

    private func addPointInWidestGap() {
        let pts = draft.points
        var bestGap = 0.0
        var insertAt = pts.count
        var temp = 70.0
        var rpm = Int((fan.minRPM + fan.maxRPM) / 2)
        for i in 0..<max(0, pts.count - 1) {
            let gap = pts[i + 1].temperatureC - pts[i].temperatureC
            if gap > bestGap {
                bestGap = gap
                insertAt = i + 1
                temp = (pts[i].temperatureC + pts[i + 1].temperatureC) / 2
                rpm = (pts[i].rpm + pts[i + 1].rpm) / 2
            }
        }
        guard bestGap >= 2 else { return }
        let point = CurvePoint(temperatureC: (temp * 2).rounded() / 2, rpm: rpm)
        draft.points.insert(point, at: insertAt)
        selectedPointID = point.id
        commit(draft)
    }

    /// 현재 동작점. 커브가 실제로 적용 중이면 서비스가 계산한 목표값을, 아니면 커브를 보간한 값을 쓴다.
    private func livePoint(linkedTemp: Double?) -> (temp: Double, rpm: Double)? {
        guard let linkedTemp else { return nil }
        if case .sensorCurve = fan.appliedMode, let computed = fan.computedTargetRPM {
            return (linkedTemp, computed)
        }
        return (linkedTemp, CurveMath.interpolate(draft, at: linkedTemp))
    }
}

enum CurveMath {
    static func interpolate(_ curve: FanCurve, at temp: Double) -> Double {
        let pts = curve.points.sorted { $0.temperatureC < $1.temperatureC }
        guard let first = pts.first, let last = pts.last else { return 0 }
        if temp < first.temperatureC { return curve.allowZeroRPMBelowFirstPoint ? 0 : Double(first.rpm) }
        if temp >= last.temperatureC { return Double(last.rpm) }
        for i in 0..<(pts.count - 1) where temp <= pts[i + 1].temperatureC {
            let a = pts[i], b = pts[i + 1]
            let t = (temp - a.temperatureC) / max(0.01, b.temperatureC - a.temperatureC)
            return Double(a.rpm) + t * Double(b.rpm - a.rpm)
        }
        return Double(last.rpm)
    }
}

// MARK: - 캔버스

private struct CurveCanvas: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var curve: FanCurve
    @Binding var selectedID: UUID?
    @Binding var isDragging: Bool
    let minRPM: Double
    let maxRPM: Double
    let unit: TemperatureUnit
    let livePoint: (temp: Double, rpm: Double)?
    let onCommit: () -> Void

    @FocusState private var focused: Bool
    @State private var handleDrag: HandleDrag?
    /// 시스템이 끌기를 취소하면 onEnded가 오지 않는다. 이 값이 풀리는 것으로 끝을 확실히 감지한다.
    @GestureState private var isPressingHandle = false

    /// 지점을 잡은 순간의 상태. 잡은 위치와 지점 중심의 차이를 유지하고, 실제로 바뀌었을 때만 저장한다.
    private struct HandleDrag {
        let pointID: UUID
        let center: CGPoint
        let original: CurvePoint
        var isMoving = false
    }

    /// 클릭만으로 지점이 움직이지 않도록 이만큼 끌어야 이동을 시작한다.
    private static let dragThreshold: CGFloat = 3

    static let tempRange: ClosedRange<Double> = 30...100
    static let minGapC: Double = 1.0
    private let inset = EdgeInsets(top: 12, leading: 56, bottom: 30, trailing: 12)

    private var rpmFloor: Double { curve.allowZeroRPMBelowFirstPoint ? 0 : minRPM }
    private var rpmCeiling: Double { max(maxRPM, rpmFloor + 100) }

    var body: some View {
        GeometryReader { geo in
            let plot = CGRect(
                x: inset.leading,
                y: inset.top,
                width: max(10, geo.size.width - inset.leading - inset.trailing),
                height: max(10, geo.size.height - inset.top - inset.bottom)
            )
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    drawGrid(in: &context, plot: plot)
                    drawCurve(in: &context, plot: plot)
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { location in
                    insertPoint(at: location, plot: plot)
                }
                .onTapGesture { selectedID = nil }

                if let livePoint {
                    let live = position(temp: livePoint.temp, rpm: livePoint.rpm, plot: plot)
                    // 값이 바뀔 때만 미끄러지게 한다. 창 크기나 축 범위가 바뀌면 격자와 함께 즉시 옮겨 간다.
                    let reading = [livePoint.temp, livePoint.rpm]
                    LiveGuides(point: live, plot: plot)
                        .stroke(Color.accentColor.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .allowsHitTesting(false)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: reading)
                    LiveDot()
                        .position(live)
                        .allowsHitTesting(false)
                        .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: reading)
                }

                ForEach(Array(curve.points.enumerated()), id: \.element.id) { index, point in
                    handle(index: index, point: point, plot: plot)
                }
            }
        }
        .onChange(of: isPressingHandle) { _, pressing in
            if !pressing { finishHandleDrag() }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(keys: [.delete, .deleteForward]) { _ in
            guard selectedID != nil, curve.points.count > 2 else { return .ignored }
            curve.points.removeAll { $0.id == selectedID }
            selectedID = nil
            onCommit()
            return .handled
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("팬 커브 편집기")
    }

    // MARK: 좌표 변환

    private func position(temp: Double, rpm: Double, plot: CGRect) -> CGPoint {
        let tx = (min(max(temp, Self.tempRange.lowerBound), Self.tempRange.upperBound) - Self.tempRange.lowerBound)
            / (Self.tempRange.upperBound - Self.tempRange.lowerBound)
        let ry = (min(max(rpm, rpmFloor), rpmCeiling) - rpmFloor) / (rpmCeiling - rpmFloor)
        return CGPoint(x: plot.minX + tx * plot.width, y: plot.maxY - ry * plot.height)
    }

    private func value(at location: CGPoint, plot: CGRect) -> (temp: Double, rpm: Double) {
        let tx = Double((location.x - plot.minX) / plot.width)
        let ry = Double((plot.maxY - location.y) / plot.height)
        let temp = Self.tempRange.lowerBound + tx * (Self.tempRange.upperBound - Self.tempRange.lowerBound)
        let rpm = rpmFloor + ry * (rpmCeiling - rpmFloor)
        return (temp, rpm)
    }

    /// 하한, 1000 단위 눈금, 상한. 경계와 너무 가까운 눈금은 라벨이 겹치므로 뺀다.
    private var rpmTicks: [Double] {
        let minSpacing = (rpmCeiling - rpmFloor) * 0.08
        var ticks = [rpmFloor]
        var t = (rpmFloor / 1000).rounded(.up) * 1000
        while t < rpmCeiling {
            if t - rpmFloor >= minSpacing, rpmCeiling - t >= minSpacing { ticks.append(t) }
            t += 1000
        }
        ticks.append(rpmCeiling)
        return ticks
    }

    // MARK: 그리기

    private func drawGrid(in context: inout GraphicsContext, plot: CGRect) {
        let gridColor = Color.primary.opacity(0.08)
        let labelStyle = Color.secondary

        let lo = Self.tempRange.lowerBound, hi = Self.tempRange.upperBound
        for t in stride(from: lo, through: hi, by: 10.0) {
            let x = position(temp: t, rpm: rpmFloor, plot: plot).x
            var p = Path()
            p.move(to: CGPoint(x: x, y: plot.minY))
            p.addLine(to: CGPoint(x: x, y: plot.maxY))
            context.stroke(p, with: .color(gridColor), lineWidth: 1)
            let label = String(format: "%.0f°", unit.convert(t))
            // 양 끝 라벨은 플롯 안쪽으로 붙여 Y축 라벨과 겹치거나 오른쪽 밖으로 넘치지 않게 한다.
            let anchor: UnitPoint = t == lo ? .topLeading : (t == hi ? .topTrailing : .top)
            context.draw(
                Text(label).font(.callout).monospacedDigit().foregroundStyle(labelStyle),
                at: CGPoint(x: x, y: plot.maxY + 8),
                anchor: anchor
            )
        }

        for rpm in rpmTicks {
            let y = position(temp: lo, rpm: rpm, plot: plot).y
            var p = Path()
            p.move(to: CGPoint(x: plot.minX, y: y))
            p.addLine(to: CGPoint(x: plot.maxX, y: y))
            context.stroke(p, with: .color(gridColor), lineWidth: 1)
            // 하한 라벨은 선 위쪽에 올려 아래 온도 라벨과 떨어뜨린다.
            let anchor: UnitPoint = rpm == rpmFloor ? .bottomTrailing : .trailing
            context.draw(
                Text(Format.rpm(rpm)).font(.callout).monospacedDigit().foregroundStyle(labelStyle),
                at: CGPoint(x: plot.minX - 10, y: rpm == rpmFloor ? y + 2 : y),
                anchor: anchor
            )
        }

        context.stroke(Path(plot), with: .color(Color.primary.opacity(0.12)), lineWidth: 1)
    }

    private func curvePath(plot: CGRect) -> Path {
        let pts = curve.points
        var path = Path()
        guard let first = pts.first, let last = pts.last else { return path }
        let firstPos = position(temp: first.temperatureC, rpm: Double(first.rpm), plot: plot)
        if curve.allowZeroRPMBelowFirstPoint {
            let zeroY = position(temp: Self.tempRange.lowerBound, rpm: 0, plot: plot).y
            path.move(to: CGPoint(x: plot.minX, y: zeroY))
            path.addLine(to: CGPoint(x: firstPos.x, y: zeroY))
        } else {
            path.move(to: CGPoint(x: plot.minX, y: firstPos.y))
        }
        for point in pts {
            path.addLine(to: position(temp: point.temperatureC, rpm: Double(point.rpm), plot: plot))
        }
        let lastPos = position(temp: last.temperatureC, rpm: Double(last.rpm), plot: plot)
        path.addLine(to: CGPoint(x: plot.maxX, y: lastPos.y))
        return path
    }

    private func drawCurve(in context: inout GraphicsContext, plot: CGRect) {
        let line = curvePath(plot: plot)
        guard !line.isEmpty else { return }
        var fill = line
        fill.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        fill.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
        fill.closeSubpath()
        context.fill(
            fill,
            with: .linearGradient(
                Gradient(colors: [Color.accentColor.opacity(0.28), Color.accentColor.opacity(0.02)]),
                startPoint: CGPoint(x: plot.midX, y: plot.minY),
                endPoint: CGPoint(x: plot.midX, y: plot.maxY)
            )
        )
        context.stroke(line, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }

    // MARK: 지점 핸들

    private func handle(index: Int, point: CurvePoint, plot: CGRect) -> some View {
        let selected = point.id == selectedID
        let size: CGFloat = selected ? 18 : 13
        return Circle()
            .fill(selected ? Color.accentColor : Color(nsColor: .windowBackgroundColor))
            .overlay(Circle().strokeBorder(selected ? Color.white : Color.accentColor, lineWidth: selected ? 3 : 2.5))
            .shadow(color: .black.opacity(selected ? 0.25 : 0.12), radius: selected ? 4 : 2, y: 1)
            .frame(width: size, height: size)
            .frame(width: 30, height: 30)
            .contentShape(Circle())
            .position(position(temp: point.temperatureC, rpm: Double(point.rpm), plot: plot))
            .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0), value: selected)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($isPressingHandle) { _, pressing, _ in pressing = true }
                    .onChanged { drag in
                        if handleDrag?.pointID != point.id {
                            // 누르는 순간 선택하고, 지점 중심을 기억해 잡은 위치 그대로 따라오게 한다.
                            handleDrag = HandleDrag(
                                pointID: point.id,
                                center: position(temp: point.temperatureC, rpm: Double(point.rpm), plot: plot),
                                original: point)
                            selectedID = point.id
                            focused = true
                        }
                        guard var current = handleDrag else { return }
                        if !current.isMoving {
                            guard hypot(drag.translation.width, drag.translation.height) >= Self.dragThreshold
                            else { return }
                            current.isMoving = true
                            handleDrag = current
                            isDragging = true
                        }
                        let target = CGPoint(
                            x: current.center.x + drag.translation.width,
                            y: current.center.y + drag.translation.height)
                        move(pointAt: index, to: target, plot: plot)
                    }
                    .onEnded { _ in finishHandleDrag() }
            )
            .accessibilityElement()
            .accessibilityLabel("지점 \(index + 1)")
            .accessibilityValue("\(unit.format(point.temperatureC)), \(point.rpm) RPM")
            .accessibilityAdjustableAction { direction in
                let delta = direction == .increment ? 100 : -100
                curve.points[index].rpm = Int(min(max(Double(point.rpm + delta), minRPM), maxRPM))
                onCommit()
            }
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// 끝났든 취소됐든 한 번만 정리한다. 지점이 실제로 바뀌었을 때만 저장한다.
    private func finishHandleDrag() {
        guard let start = handleDrag else { return }
        let changed = curve.points.first { $0.id == start.pointID } != start.original
        handleDrag = nil
        isDragging = false
        if changed { onCommit() }
    }

    private func move(pointAt index: Int, to location: CGPoint, plot: CGRect) {
        guard curve.points.indices.contains(index) else { return }
        let v = value(at: location, plot: plot)
        // 이웃 지점을 넘지 않게 온도를 제한해 X축 단조성을 유지한다.
        let lower = index > 0 ? curve.points[index - 1].temperatureC + Self.minGapC : Self.tempRange.lowerBound
        let upper = index < curve.points.count - 1 ? curve.points[index + 1].temperatureC - Self.minGapC : Self.tempRange.upperBound
        let temp = (min(max(v.temp, lower), upper) * 2).rounded() / 2
        let rpm = (min(max(v.rpm, minRPM), maxRPM) / 10).rounded() * 10
        curve.points[index].temperatureC = min(max(temp, lower), upper)
        curve.points[index].rpm = Int(rpm)
    }

    private func insertPoint(at location: CGPoint, plot: CGRect) {
        guard plot.contains(location) else { return }
        let v = value(at: location, plot: plot)
        let temp = (min(max(v.temp, Self.tempRange.lowerBound), Self.tempRange.upperBound) * 2).rounded() / 2
        guard !curve.points.contains(where: { abs($0.temperatureC - temp) < Self.minGapC }) else { return }
        let rpm = Int((min(max(v.rpm, minRPM), maxRPM) / 10).rounded() * 10)
        let point = CurvePoint(temperatureC: temp, rpm: rpm)
        let insertAt = curve.points.firstIndex { $0.temperatureC > temp } ?? curve.points.count
        curve.points.insert(point, at: insertAt)
        selectedID = point.id
        focused = true
        onCommit()
    }
}

/// 현재 동작점. 선택한 지점(흰 테두리)과 헷갈리지 않도록 테두리 없이 채운 점과 옅은 후광만 쓴다.
private struct LiveDot: View {
    var body: some View {
        ZStack {
            Circle().fill(Color.accentColor.opacity(0.22)).frame(width: 24, height: 24)
            Circle().fill(Color.accentColor).frame(width: 10, height: 10)
        }
        .accessibilityHidden(true)
    }
}

/// 현재 동작점에서 두 축까지 잇는 점선. 점과 같은 애니메이션으로 함께 움직인다.
private struct LiveGuides: Shape {
    var point: CGPoint
    let plot: CGRect

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(point.x, point.y) }
        set { point = CGPoint(x: newValue.first, y: newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: point.x, y: plot.maxY))
        path.addLine(to: point)
        path.addLine(to: CGPoint(x: plot.minX, y: point.y))
        return path
    }
}
