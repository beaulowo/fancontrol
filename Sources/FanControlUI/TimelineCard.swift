import SwiftUI
import Charts
import FanControlContracts

private enum TimeWindow: Int, CaseIterable, Identifiable {
    case five = 5, fifteen = 15
    var id: Int { rawValue }
    var title: String { "\(rawValue)분" }
    var seconds: TimeInterval { TimeInterval(rawValue * 60) }
}

private struct ChartPoint: Identifiable {
    let id: String
    let date: Date
    let value: Double
    let series: String
}

struct TimelineCard: View {
    let viewModel: FanControlViewModel

    @State private var window: TimeWindow = .five
    @State private var selectedDate: Date?

    private static let cpuSeries = "CPU 최대"
    private static let gpuSeries = "GPU 최대"

    var body: some View {
        let domain = xDomain
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        let samples = windowedSamples(domain: domain)
        let unit = viewModel.preferences.temperatureUnit
        let tempPoints = temperaturePoints(samples, unit: unit)
        let rpmPoints = rpmPoints(samples)
        let fanNames = viewModel.fans.map(\.name)
        let readout = selectedSample(in: samples) ?? viewModel.history.last
        let isFilling = span < window.seconds - 1

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 12) {
                Text("실시간 추이").font(.title3.weight(.semibold))
                Spacer()
                if isFilling {
                    // 실행 직후에는 쌓인 기록만큼만 보여 준다.
                    Text("최근 \(Self.durationText(domain.upperBound.timeIntervalSince(domain.lowerBound))) 기록")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Picker("기간", selection: $window) {
                    ForEach(TimeWindow.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }

            ReadoutRow(viewModel: viewModel, sample: readout, isScrubbing: selectedDate != nil)

            VStack(spacing: 6) {
                Chart {
                    ForEach(tempPoints) { p in
                        LineMark(
                            x: .value("시간", p.date),
                            y: .value("온도", p.value),
                            series: .value("계열", p.series)
                        )
                        .foregroundStyle(by: .value("계열", p.series))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    if let selectedDate {
                        RuleMark(x: .value("선택", selectedDate))
                            .foregroundStyle(Color.primary.opacity(0.35))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                    }
                }
                .chartForegroundStyleScale(
                    domain: [Self.cpuSeries, Self.gpuSeries],
                    range: [Color.orange, Color.purple]
                )
                .chartYScale(domain: tempYDomain(points: tempPoints, unit: unit))
                .chartYAxisLabel(unit.symbol)
                .chartYAxis { alignedYAxis }
                .chartXScale(domain: domain)
                .chartXAxis {
                    // 아래 RPM 차트와 같은 시각에 세로 격자를 그려 두 차트의 시간축을 맞춘다.
                    AxisMarks(values: xTicks) { AxisGridLine() }
                }
                .chartLegend(.hidden)
                .frame(height: 150)
                .chartOverlay { proxy in scrubOverlay(proxy) }

                Chart {
                    ForEach(rpmPoints) { p in
                        AreaMark(
                            x: .value("시간", p.date),
                            yStart: .value("RPM", 0),
                            yEnd: .value("RPM", p.value),
                            series: .value("팬", p.series)
                        )
                        .foregroundStyle(by: .value("팬", p.series))
                        .opacity(0.12)
                        .interpolationMethod(.monotone)
                        LineMark(
                            x: .value("시간", p.date),
                            y: .value("RPM", p.value),
                            series: .value("팬", p.series)
                        )
                        .foregroundStyle(by: .value("팬", p.series))
                        .interpolationMethod(.monotone)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    if let selectedDate {
                        RuleMark(x: .value("선택", selectedDate))
                            .foregroundStyle(Color.primary.opacity(0.35))
                            .lineStyle(StrokeStyle(lineWidth: 1))
                    }
                }
                .chartForegroundStyleScale(
                    domain: fanNames,
                    range: Array([Color.blue, Color.teal, Color.indigo, Color.cyan].prefix(max(fanNames.count, 1)))
                )
                .chartYScale(domain: rpmYDomain(points: rpmPoints))
                .chartYAxisLabel("RPM")
                .chartYAxis { alignedYAxis }
                .chartXScale(domain: domain)
                .chartXAxis {
                    AxisMarks(preset: .aligned, values: xTicks) {
                        AxisGridLine()
                        AxisValueLabel(format: tickFormat)
                    }
                }
                .chartLegend(.hidden)
                .frame(height: 130)
                .chartOverlay { proxy in scrubOverlay(proxy) }
            }
            .font(.callout)
        }
        .card()
    }

    /// 두 차트의 플롯 폭을 맞춰 시간축이 정확히 겹치도록 축 라벨 폭을 고정하고, 숫자는 오른쪽 끝을 맞춘다.
    private var alignedYAxis: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine()
            AxisValueLabel(anchor: .leading) {
                if let v = value.as(Double.self) {
                    Text(String(format: "%.0f", v))
                        .monospacedDigit()
                        .frame(width: Self.yAxisLabelWidth, alignment: .trailing)
                }
            }
        }
    }

    private static let yAxisLabelWidth: CGFloat = 40

    // MARK: 데이터

    /// 기록이 기간보다 짧으면 쌓인 만큼만 보여 준다. 빈 5분 축의 오른쪽 끝에 선이 몰리지 않게 하기 위함.
    private var xDomain: ClosedRange<Date> {
        let end = viewModel.history.last?.timestamp ?? Date()
        let first = viewModel.history.first?.timestamp ?? end
        let span = min(window.seconds, max(5, end.timeIntervalSince(first)))
        return end.addingTimeInterval(-span)...end
    }

    /// 기간 길이에 맞춘 눈금 간격. 같은 분 라벨이 반복되지 않도록 1분 미만 간격은 초까지 표시한다.
    private var tickStep: (component: Calendar.Component, count: Int) {
        let span = xDomain.upperBound.timeIntervalSince(xDomain.lowerBound)
        switch span {
        case ..<20: return (.second, 5)
        case ..<45: return (.second, 10)
        case ..<150: return (.second, 30)
        case ..<420: return (.minute, 1)
        default: return (.minute, 3)
        }
    }

    private var xTicks: AxisMarkValues {
        let step = tickStep
        return .stride(by: step.component, count: step.count)
    }

    private var tickFormat: Date.FormatStyle {
        tickStep.component == .second ? .dateTime.hour().minute().second() : .dateTime.hour().minute()
    }

    private static func durationText(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        return s < 60 ? "\(s)초" : "\(s / 60)분 \(s % 60)초"
    }

    private func windowedSamples(domain: ClosedRange<Date>) -> [TelemetrySample] {
        let start = domain.lowerBound
        let span = domain.upperBound.timeIntervalSince(start)
        let inWindow = viewModel.history.filter { $0.timestamp >= start }
        let bucketSeconds: Double = span < 60 ? 1.0 : (window == .five ? 3.0 : 6.0)
        guard bucketSeconds > 1.0, !inWindow.isEmpty else { return inWindow }

        var buckets = [Int: [TelemetrySample]]()
        for sample in inWindow {
            let key = Int(floor(sample.timestamp.timeIntervalSinceReferenceDate / bucketSeconds))
            buckets[key, default: []].append(sample)
        }

        return buckets.keys.sorted().compactMap { key in
            guard let group = buckets[key], let last = group.last else { return nil }
            let cpuValues = group.compactMap(\.cpuMaxTempC)
            let gpuValues = group.compactMap(\.gpuMaxTempC)
            var fanTotals = [Int: (sum: Double, count: Int)]()
            for sample in group {
                for (fanID, rpm) in sample.fanRPMs {
                    let prev = fanTotals[fanID] ?? (0, 0)
                    fanTotals[fanID] = (prev.sum + rpm, prev.count + 1)
                }
            }
            let avgRPMs = fanTotals.mapValues { $0.sum / Double($0.count) }
            return TelemetrySample(
                id: last.id,
                timestamp: last.timestamp,
                fanRPMs: avgRPMs,
                cpuMaxTempC: cpuValues.isEmpty ? nil : cpuValues.reduce(0, +) / Double(cpuValues.count),
                gpuMaxTempC: gpuValues.isEmpty ? nil : gpuValues.reduce(0, +) / Double(gpuValues.count)
            )
        }
    }

    private func temperaturePoints(_ samples: [TelemetrySample], unit: TemperatureUnit) -> [ChartPoint] {
        var cpuRaw: [(id: String, date: Date, value: Double)] = []
        var gpuRaw: [(id: String, date: Date, value: Double)] = []
        cpuRaw.reserveCapacity(samples.count)
        gpuRaw.reserveCapacity(samples.count)
        for s in samples {
            if let v = s.cpuMaxTempC {
                cpuRaw.append((id: "c\(s.id)", date: s.timestamp, value: unit.convert(v)))
            }
            if let v = s.gpuMaxTempC {
                gpuRaw.append((id: "g\(s.id)", date: s.timestamp, value: unit.convert(v)))
            }
        }
        return smoothSeries(cpuRaw, series: Self.cpuSeries) + smoothSeries(gpuRaw, series: Self.gpuSeries)
    }

    private func smoothSeries(
        _ raw: [(id: String, date: Date, value: Double)],
        series: String
    ) -> [ChartPoint] {
        guard raw.count >= 3 else {
            return raw.map { ChartPoint(id: $0.id, date: $0.date, value: $0.value, series: series) }
        }
        return raw.indices.map { i in
            let smoothed: Double
            if i == 0 {
                smoothed = 0.75 * raw[0].value + 0.25 * raw[1].value
            } else if i == raw.count - 1 {
                smoothed = 0.25 * raw[raw.count - 2].value + 0.75 * raw[raw.count - 1].value
            } else {
                smoothed = 0.25 * raw[i - 1].value + 0.50 * raw[i].value + 0.25 * raw[i + 1].value
            }
            return ChartPoint(id: raw[i].id, date: raw[i].date, value: smoothed, series: series)
        }
    }

    private func tempYDomain(points: [ChartPoint], unit: TemperatureUnit) -> ClosedRange<Double> {
        let minSpan: Double = unit == .celsius ? 25.0 : 45.0
        let margin: Double = unit == .celsius ? 3.0 : 5.0
        guard let lo = points.map(\.value).min(), let hi = points.map(\.value).max() else {
            return unit == .celsius ? 30.0...65.0 : 86.0...149.0
        }
        var low = floor((lo - margin) / 5.0) * 5.0
        var high = ceil((hi + margin) / 5.0) * 5.0
        if high - low < minSpan {
            let center = (lo + hi) / 2.0
            low = floor((center - minSpan / 2.0) / 5.0) * 5.0
            high = low + minSpan
        }
        if low < 0 {
            low = 0
            high = max(high, minSpan)
        }
        return low...high
    }

    private func rpmYDomain(points: [ChartPoint]) -> ClosedRange<Double> {
        let peak = points.map(\.value).max() ?? 0
        let ceiling = max(3000.0, ceil((peak + 400.0) / 1000.0) * 1000.0)
        return 0.0...ceiling
    }

    private func rpmPoints(_ samples: [TelemetrySample]) -> [ChartPoint] {
        let fans = viewModel.fans
        var points: [ChartPoint] = []
        points.reserveCapacity(samples.count * fans.count)
        for s in samples {
            for fan in fans {
                if let v = s.fanRPMs[fan.id] {
                    points.append(ChartPoint(id: "f\(fan.id)\(s.id)", date: s.timestamp, value: v, series: fan.name))
                }
            }
        }
        return points
    }

    private func selectedSample(in samples: [TelemetrySample]) -> TelemetrySample? {
        guard let selectedDate else { return nil }
        return samples.min { abs($0.timestamp.timeIntervalSince(selectedDate)) < abs($1.timestamp.timeIntervalSince(selectedDate)) }
    }

    // MARK: 스크럽

    private func scrubOverlay(_ proxy: ChartProxy) -> some View {
        GeometryReader { geo in
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location): select(at: location, proxy: proxy, geo: geo)
                    case .ended: selectedDate = nil
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { select(at: $0.location, proxy: proxy, geo: geo) }
                        .onEnded { _ in selectedDate = nil }
                )
        }
    }

    private func select(at location: CGPoint, proxy: ChartProxy, geo: GeometryProxy) {
        guard let anchor = proxy.plotFrame else { return }
        let frame = geo[anchor]
        let x = location.x - frame.origin.x
        guard x >= 0, x <= frame.width, let date: Date = proxy.value(atX: x) else {
            selectedDate = nil
            return
        }
        selectedDate = date
    }
}

private struct ReadoutRow: View {
    let viewModel: FanControlViewModel
    let sample: TelemetrySample?
    let isScrubbing: Bool

    var body: some View {
        // 한 줄에 다 들어가지 않으면 온도와 팬 속도를 두 줄로 나눈다. 시각 표시는 항상 첫 줄 오른쪽 끝.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 18) {
                temperatures
                fans
                Spacer(minLength: 12)
                timeLabel
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 18) {
                    temperatures
                    Spacer(minLength: 12)
                    timeLabel
                }
                HStack(spacing: 18) { fans }
            }
        }
        .font(.callout)
    }

    @ViewBuilder
    private var temperatures: some View {
        LegendValue(color: .orange, title: "CPU 최대", value: viewModel.formatTemperature(sample?.cpuMaxTempC))
        LegendValue(color: .purple, title: "GPU 최대", value: viewModel.formatTemperature(sample?.gpuMaxTempC))
    }

    private var fans: some View {
        ForEach(Array(viewModel.fans.enumerated()), id: \.element.id) { index, fan in
            LegendValue(
                color: [Color.blue, .teal, .indigo, .cyan][index % 4],
                title: fan.name,
                value: "\(Format.rpm(sample?.fanRPMs[fan.id])) RPM"
            )
        }
    }

    private var timeLabel: some View {
        Text(isScrubbing ? (sample?.timestamp.formatted(date: .omitted, time: .standard) ?? "") : "현재")
            .foregroundStyle(.secondary)
            .monospacedDigit()
    }
}

private struct LegendValue: View {
    let color: Color
    let title: String
    let value: String

    var body: some View {
        HStack(spacing: 6) {
            Capsule().fill(color).frame(width: 12, height: 4)
            Text(title).foregroundStyle(.secondary)
            Text(value).monospacedDigit().fontWeight(.medium)
        }
        .lineLimit(1)
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}
