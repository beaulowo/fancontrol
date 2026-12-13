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
        let samples = windowedSamples
        let unit = viewModel.preferences.temperatureUnit
        let tempPoints = temperaturePoints(samples, unit: unit)
        let rpmPoints = rpmPoints(samples)
        let fanNames = viewModel.fans.map(\.name)
        let readout = selectedSample(in: samples) ?? samples.last

        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                Text("실시간 추이").font(.title3.weight(.semibold))
                Spacer()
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
                .chartYScale(domain: .automatic(includesZero: false))
                .chartYAxisLabel(unit.symbol)
                .chartYAxis { alignedYAxis }
                .chartXScale(domain: xDomain)
                .chartXAxis(.hidden)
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
                .chartYAxisLabel("RPM")
                .chartYAxis { alignedYAxis }
                .chartXScale(domain: xDomain)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 6)) {
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.hour().minute())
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

    /// 두 차트의 플롯 폭을 맞춰 시간축이 정확히 겹치도록 축 라벨 폭을 고정한다.
    private var alignedYAxis: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine()
            AxisValueLabel {
                if let v = value.as(Double.self) {
                    Text(String(format: "%.0f", v))
                        .monospacedDigit()
                        .frame(width: 40, alignment: .leading)
                }
            }
        }
    }

    // MARK: 데이터

    private var xDomain: ClosedRange<Date> {
        let end = viewModel.history.last?.timestamp ?? Date()
        return end.addingTimeInterval(-window.seconds)...end
    }

    private var windowedSamples: [TelemetrySample] {
        let start = xDomain.lowerBound
        let inWindow = viewModel.history.filter { $0.timestamp >= start }
        // 15분 창에서도 렌더링 비용을 일정하게 유지하도록 약 300개로 솎아낸다.
        let stride = max(1, inWindow.count / 300)
        guard stride > 1 else { return inWindow }
        var result = Swift.stride(from: 0, to: inWindow.count, by: stride).map { inWindow[$0] }
        if let last = inWindow.last, result.last?.id != last.id { result.append(last) }
        return result
    }

    private func temperaturePoints(_ samples: [TelemetrySample], unit: TemperatureUnit) -> [ChartPoint] {
        var points: [ChartPoint] = []
        points.reserveCapacity(samples.count * 2)
        for s in samples {
            if let v = s.cpuMaxTempC {
                points.append(ChartPoint(id: "c\(s.id)", date: s.timestamp, value: unit.convert(v), series: Self.cpuSeries))
            }
            if let v = s.gpuMaxTempC {
                points.append(ChartPoint(id: "g\(s.id)", date: s.timestamp, value: unit.convert(v), series: Self.gpuSeries))
            }
        }
        return points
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
        HStack(spacing: 18) {
            LegendValue(color: .orange, title: "CPU 최대", value: viewModel.formatTemperature(sample?.cpuMaxTempC))
            LegendValue(color: .purple, title: "GPU 최대", value: viewModel.formatTemperature(sample?.gpuMaxTempC))
            ForEach(Array(viewModel.fans.enumerated()), id: \.element.id) { index, fan in
                LegendValue(
                    color: [Color.blue, .teal, .indigo, .cyan][index % 4],
                    title: fan.name,
                    value: "\(Format.rpm(sample?.fanRPMs[fan.id])) RPM"
                )
            }
            Spacer(minLength: 0)
            Text(isScrubbing ? (sample?.timestamp.formatted(date: .omitted, time: .standard) ?? "") : "현재")
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .font(.callout)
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
        .accessibilityElement(children: .combine)
    }
}
