import SwiftUI
import FanControlContracts

// MARK: - 수치 형식

enum Format {
    static func rpm(_ value: Double?) -> String {
        guard let value else { return "—" }
        return Int(value.rounded()).formatted(.number.grouping(.never))
    }

    static func watts(_ value: Double?) -> String {
        guard let value else { return "—" }
        return value < 10
            ? String(format: "%.2f W", value)
            : String(format: "%.1f W", value)
    }

    static func percent(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: "%.0f%%", value)
    }
}

// MARK: - 온도 의미 체계 (색 + 기호 + 문구를 항상 함께 쓴다)

enum ThermalLevel: Sendable {
    case cool, warm, hot

    init(celsius: Double) {
        switch celsius {
        case ..<55: self = .cool
        case ..<80: self = .warm
        default: self = .hot
        }
    }

    var color: Color {
        switch self {
        case .cool: return .teal
        case .warm: return .orange
        case .hot: return .red
        }
    }

    var symbol: String {
        switch self {
        case .cool: return "thermometer.low"
        case .warm: return "thermometer.medium"
        case .hot: return "thermometer.high"
        }
    }

    var title: String {
        switch self {
        case .cool: return "적정"
        case .warm: return "따뜻함"
        case .hot: return "뜨거움"
        }
    }
}

extension ThermalPressureLevel {
    var tint: Color {
        switch self {
        case .nominal: return .teal
        case .fair: return .yellow
        case .serious: return .orange
        case .critical: return .red
        }
    }

    var symbol: String {
        switch self {
        case .nominal: return "thermometer.low"
        case .fair: return "thermometer.medium"
        case .serious, .critical: return "thermometer.high"
        }
    }
}

// MARK: - 표면

enum Metrics {
    static let cardRadius: CGFloat = 22
    static let cardPadding: CGFloat = 18
    /// 카드 안쪽 요소의 반경. 바깥 반경에서 여백을 빼 곡선이 동심으로 이어지게 한다.
    static let innerRadius: CGFloat = cardRadius - cardPadding
    static let sectionSpacing: CGFloat = 20
}

/// 콘텐츠 카드. 투명도 줄이기가 켜져 있으면 불투명한 표면으로 바꾼다.
struct CardSurface: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var padding: CGFloat = Metrics.cardPadding

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .modifier(SolidOrGlass(shape: shape, reduceTransparency: reduceTransparency))
    }
}

struct SolidOrGlass<S: InsettableShape>: ViewModifier {
    let shape: S
    let reduceTransparency: Bool
    var tint: Color? = nil
    var interactive: Bool = false

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(Color(nsColor: .controlBackgroundColor), in: shape)
                .overlay(shape.stroke(borderColor, lineWidth: tint == nil ? 1 : 1.5))
        } else {
            content.glassEffect(glass, in: shape)
        }
    }

    private var borderColor: Color {
        if let tint { return tint.opacity(0.6) }
        return Color.primary.opacity(0.12)
    }

    private var glass: Glass {
        var g = Glass.regular
        if let tint { g = g.tint(tint.opacity(0.35)) }
        return g.interactive(interactive)
    }
}

extension View {
    func card(padding: CGFloat = Metrics.cardPadding) -> some View {
        modifier(CardSurface(padding: padding))
    }
}

// MARK: - 알약

/// 선택 가능한 알약(프리셋, 필터). 선택 상태는 굵기와 색조로 함께 표시한다.
struct SelectablePillSurface: ViewModifier {
    let selected: Bool
    let reduceTransparency: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(selected ? Color.accentColor : Color(nsColor: .controlBackgroundColor), in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(selected ? 0 : 0.12), lineWidth: 1))
        } else {
            content.glassEffect(
                selected ? Glass.regular.tint(.accentColor).interactive() : Glass.regular.interactive(),
                in: Capsule()
            )
        }
    }
}

struct StatusPill: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let symbol: String
    let title: String
    var detail: String? = nil
    var tint: Color = .secondary

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .imageScale(.medium)
            if let detail {
                Text(detail).foregroundStyle(.secondary)
            }
            Text(title).fontWeight(.medium)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .modifier(SolidOrGlass(shape: Capsule(), reduceTransparency: reduceTransparency))
        .accessibilityElement(children: .combine)
    }
}

/// 온도 배지: 색만으로 구분하지 않도록 기호와 문구를 함께 쓴다.
struct ThermalBadge: View {
    let celsius: Double
    var showsTitle: Bool = true

    var body: some View {
        let level = ThermalLevel(celsius: celsius)
        HStack(spacing: 4) {
            Image(systemName: level.symbol)
            if showsTitle { Text(level.title) }
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(level.color)
        .padding(.horizontal, showsTitle ? 8 : 5)
        .padding(.vertical, 3)
        .background(level.color.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("온도 상태 \(level.title)")
    }
}

// MARK: - 회전하는 팬

/// 실제 RPM에 비례해 회전한다. 0 RPM이거나 동작 줄이기가 켜져 있으면 멈춘다.
/// 속도가 바뀌어도 각도가 튀지 않도록 경과 시간을 적분한다.
struct SpinningFan: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let rpm: Double
    var maxRPM: Double = 7800
    var size: CGFloat = 28
    var tint: Color = .accentColor

    @State private var spin = SpinState()

    var body: some View {
        let paused = reduceMotion || rpm <= 0
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: paused)) { context in
            Image(systemName: "fan.fill")
                .font(.system(size: size, weight: .regular))
                .foregroundStyle(rpm > 0 ? tint : Color.secondary)
                .rotationEffect(.degrees(paused ? spin.angle : spin.advance(to: context.date, degreesPerSecond: degreesPerSecond)))
        }
        .frame(width: size * 1.3, height: size * 1.3)
        .accessibilityHidden(true)
    }

    private var degreesPerSecond: Double {
        // 최대 RPM에서 초당 약 2바퀴. 실제 회전 속도를 흉내 내지 않고 상대 속도만 전달한다.
        let ratio = max(0, min(1.2, rpm / max(maxRPM, 1)))
        return 120 + ratio * 600
    }
}

@MainActor
final class SpinState {
    var angle: Double = 0
    private var last: Date?

    func advance(to date: Date, degreesPerSecond: Double) -> Double {
        if let last {
            let dt = min(0.1, max(0, date.timeIntervalSince(last)))
            angle = (angle + dt * degreesPerSecond).truncatingRemainder(dividingBy: 360)
        }
        last = date
        return angle
    }
}

// MARK: - 최소~최대 RPM 막대

struct RPMRangeBar: View {
    let actual: Double
    let target: Double?
    let minRPM: Double
    let maxRPM: Double
    var tint: Color = .accentColor
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let span = max(maxRPM, 1)
            let fill = max(0, min(1, actual / span))
            let minX = max(0, min(1, minRPM / span)) * w
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(tint.gradient)
                    .frame(width: actual > 0 ? max(height, fill * w) : 0)
                // 최소 RPM 눈금
                Rectangle()
                    .fill(Color.primary.opacity(0.35))
                    .frame(width: 1.5, height: height + 4)
                    .offset(x: minX)
                if let target, target > 0 {
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.75), lineWidth: 2)
                        .background(Circle().fill(Color(nsColor: .windowBackgroundColor)))
                        .frame(width: height + 4, height: height + 4)
                        .offset(x: max(0, min(1, target / span)) * w - (height + 4) / 2)
                }
            }
            .frame(height: height)
            .frame(maxHeight: .infinity)
        }
        .frame(height: height + 6)
        .accessibilityElement()
        .accessibilityLabel("팬 속도")
        .accessibilityValue("\(Format.rpm(actual)) RPM, 최대 \(Format.rpm(maxRPM)) RPM")
    }
}

// MARK: - 놓을 때만 반영하는 슬라이더

/// 드래그 중에는 로컬 값만 바꾸고, 손을 뗄 때 한 번 반영한다.
/// 서비스가 매 틱 설정을 저장하거나 팬 명령을 보내지 않게 하기 위함.
struct CommittingSlider<Label: View>: View {
    let value: Double
    let range: ClosedRange<Double>
    var step: Double = 1
    let commit: (Double) -> Void
    @ViewBuilder var label: (Double) -> Label

    @State private var draft: Double?

    var body: some View {
        let current = draft ?? value
        VStack(alignment: .leading, spacing: 6) {
            label(current)
            Slider(
                value: Binding(get: { draft ?? value }, set: { draft = $0 }),
                in: range,
                step: step
            ) { editing in
                if !editing, let d = draft {
                    commit(d)
                    draft = nil
                }
            }
            .labelsHidden()
        }
    }
}

// MARK: - 센서 기록

extension FanControlViewModel {
    /// 센서 하나의 최근 기록 (스파크라인용).
    func series(for sensorID: String, limit: Int = 120) -> [Double] {
        history.suffix(limit).compactMap { $0.sensorValues[sensorID] }
    }
}

struct Sparkline: View {
    let values: [Double]
    var tint: Color = .accentColor

    var body: some View {
        GeometryReader { geo in
            if values.count > 1, let lo = values.min(), let hi = values.max() {
                let span = max(hi - lo, 0.5)
                let step = geo.size.width / CGFloat(values.count - 1)
                let points = values.enumerated().map { i, v in
                    CGPoint(x: CGFloat(i) * step, y: geo.size.height * (1 - CGFloat((v - lo) / span)))
                }
                ZStack {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: geo.size.height))
                        points.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [tint.opacity(0.25), tint.opacity(0)], startPoint: .top, endPoint: .bottom))
                    Path { p in
                        p.addLines(points)
                    }
                    .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                }
            } else {
                Text("—").foregroundStyle(.tertiary).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .accessibilityHidden(true)
    }
}
