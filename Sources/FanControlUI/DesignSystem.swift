import AppKit
import FanControlContracts
import QuartzCore
import SwiftUI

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
    /// 같은 줄의 카드끼리 높이를 맞출 때 세로로도 늘린다.
    var fillsHeight: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
        content
            .padding(padding)
            .frame(
                maxWidth: .infinity,
                maxHeight: fillsHeight ? .infinity : nil,
                alignment: .topLeading
            )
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
    func card(padding: CGFloat = Metrics.cardPadding, fillsHeight: Bool = false) -> some View {
        modifier(CardSurface(padding: padding, fillsHeight: fillsHeight))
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

/// 선택된 알약의 글자색. 창이 비활성이면 유리 색조가 회색으로 바래므로 흰 글자 대신 기본 글자색으로 대비를 지킨다.
struct PillForeground: ViewModifier {
    @Environment(\.controlActiveState) private var activeState
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let selected: Bool

    func body(content: Content) -> some View {
        let onTint = selected && (reduceTransparency || activeState != .inactive)
        content.foregroundStyle(onTint ? Color.white : Color.primary)
    }
}

struct StatusPill: View {
    static let detailColor = Color.primary.opacity(0.75)

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let symbol: String
    let title: String
    var detail: String? = nil
    var tint: Color = .secondary
    /// 프리셋 알약과 한 줄에 놓일 때 높이를 맞추기 위한 값.
    var height: CGFloat? = nil

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .foregroundStyle(tint)
                .imageScale(.medium)
            if let detail {
                Text(detail).foregroundStyle(Self.detailColor)
            }
            Text(title).fontWeight(.medium)
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, height == nil ? 7 : 0)
        .frame(height: height)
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
/// CoreAnimation 레이어로 회전해 60Hz SwiftUI 뷰 그래프 재평가를 일으키지 않는다.
struct SpinningFan: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    let fan: FanSnapshot
    let size: CGFloat

    var body: some View {
        let rpm = fan.actualRPM
        let iconColor: Color = colorScheme == .dark ? .white : .black
        let tint: Color = fan.isOverriddenByEmergency ? .red : iconColor.opacity(0.85)
        let paused = reduceMotion || rpm <= 0
        let speedRevPerSec: Float = paused ? 0 : Float(degreesPerSecond / 360.0)
        SpinningFanRepresentable(
            size: size,
            tint: NSColor(rpm > 0 ? tint : .secondary),
            isActiveTint: rpm > 0,
            revolutionsPerSecond: speedRevPerSec
        )
        .frame(width: size * 1.3, height: size * 1.3)
        .accessibilityHidden(true)
    }

    private var degreesPerSecond: Double {
        // 최대 RPM에서 초당 약 2바퀴. 실제 회전 속도를 흉내 내지 않고 상대 속도만 전달한다.
        let ratio = max(0, min(1.2, fan.actualRPM / max(fan.maxRPM, 1)))
        return 120 + ratio * 600
    }
}

private struct SpinningFanRepresentable: NSViewRepresentable {
    let size: CGFloat
    let tint: NSColor
    let isActiveTint: Bool
    let revolutionsPerSecond: Float

    func makeNSView(context: Context) -> SpinningFanHostView {
        SpinningFanHostView(
            size: size,
            tint: tint,
            isActiveTint: isActiveTint,
            revolutionsPerSecond: revolutionsPerSecond
        )
    }

    func updateNSView(_ nsView: SpinningFanHostView, context: Context) {
        nsView.configure(
            size: size,
            tint: tint,
            isActiveTint: isActiveTint,
            revolutionsPerSecond: revolutionsPerSecond
        )
    }
}

@MainActor
private final class SpinningFanHostView: NSView {
    private let imageLayer = CALayer()
    private var currentSize: CGFloat
    private var currentTint: NSColor
    private var isActiveTint: Bool
    private var animationInstalled = false

    init(size: CGFloat, tint: NSColor, isActiveTint: Bool, revolutionsPerSecond: Float) {
        self.currentSize = size
        self.currentTint = tint
        self.isActiveTint = isActiveTint
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        imageLayer.contentsGravity = .center
        imageLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        layer?.addSublayer(imageLayer)
        renderSymbol()
        updateSpeed(revolutionsPerSecond)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        imageLayer.bounds = bounds
        imageLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        imageLayer.contentsScale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        renderSymbol()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil {
            renderSymbol()
        }
    }

    func configure(size: CGFloat, tint: NSColor, isActiveTint: Bool, revolutionsPerSecond: Float) {
        let needsImageUpdate = abs(currentSize - size) > 0.1
            || self.isActiveTint != isActiveTint
            || currentTint != tint
        currentSize = size
        currentTint = tint
        self.isActiveTint = isActiveTint
        if needsImageUpdate {
            renderSymbol()
        }
        updateSpeed(revolutionsPerSecond)
    }

    private func renderSymbol() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2.0
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let config = NSImage.SymbolConfiguration(pointSize: currentSize, weight: .regular)
                .applying(NSImage.SymbolConfiguration(hierarchicalColor: currentTint))
            guard let symbol = NSImage(systemSymbolName: "fan.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(config)
            else { return }
            let contents = symbol.layerContents(forContentsScale: scale)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            imageLayer.contentsScale = scale
            imageLayer.contents = contents
            CATransaction.commit()
        }
    }

    private func updateSpeed(_ targetSpeed: Float) {
        if !animationInstalled {
            let anim = CABasicAnimation(keyPath: "transform.rotation.z")
            anim.fromValue = 0.0
            anim.toValue = -Double.pi * 2.0
            anim.duration = 1.0
            anim.repeatCount = .infinity
            anim.isRemovedOnCompletion = false
            imageLayer.timeOffset = 0
            imageLayer.beginTime = CACurrentMediaTime()
            imageLayer.speed = targetSpeed
            imageLayer.add(anim, forKey: "fanSpin")
            animationInstalled = true
            return
        }
        guard abs(imageLayer.speed - targetSpeed) > 0.005 else { return }
        let mediaTime = CACurrentMediaTime()
        let currentLocalTime = (mediaTime - imageLayer.beginTime) * Double(imageLayer.speed) + imageLayer.timeOffset
        imageLayer.timeOffset = currentLocalTime
        imageLayer.beginTime = mediaTime
        imageLayer.speed = targetSpeed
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
    /// 최소 RPM 위치에 눈금을 그린다. 아래에 `RPMScaleLabels`를 둘 때 켠다.
    var showsMinimum: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 이 차이 이하면 목표에 도달한 것으로 보고 목표 표시를 숨긴다.
    private static let settleThreshold: Double = 120

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let span = max(maxRPM, 1)
            let ratio = { (rpm: Double) in max(0, min(1, rpm / span)) }
            // 채움이 캡슐 지름보다 짧으면 모양이 깨지므로 최소 폭을 높이로 둔다.
            let fillWidth = actual > 0 ? max(height, ratio(actual) * w) : 0
            let ramp = rampTarget
            let rampsUp = ramp.map { $0 > actual } ?? false

            ZStack(alignment: .leading) {
                RPMTrack(reduceTransparency: reduceTransparency)

                if showsMinimum {
                    // 채움에 가려져도 위아래로 나온 부분이 보이도록 막대보다 길게 그린다.
                    // 배치 크기는 막대 높이로 묶어, 튀어나온 부분이 막대 두께를 늘리지 않게 한다.
                    Capsule()
                        .fill(Color.primary.opacity(0.4))
                        .frame(width: 1.5, height: height + 6)
                        .frame(width: 1.5, height: height)
                        .offset(x: min(max(ratio(minRPM) * w, 1), w - 1) - 0.75)
                }

                if let ramp, rampsUp {
                    Capsule()
                        .fill(tint.opacity(reduceTransparency ? 0.4 : 0.28))
                        .frame(width: max(height, ratio(ramp) * w))
                        .transition(.opacity)
                }

                RPMFill(tint: tint, height: height, reduceTransparency: reduceTransparency)
                    .frame(width: fillWidth)
                    .opacity(fillWidth > 0 ? 1 : 0)

                if let ramp {
                    let x = min(max(ratio(ramp) * w, 1), w - 1)
                    RPMTargetMark(height: height)
                        .offset(x: x - RPMTargetMark.width / 2)
                        .transition(.opacity)
                }
            }
            .frame(height: height)
            .frame(maxHeight: .infinity)
            .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: actual)
            .animation(reduceMotion ? nil : .smooth(duration: 0.6), value: target)
            .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: ramp == nil)
        }
        .frame(height: height + 6)
        .accessibilityElement()
        .accessibilityLabel("팬 속도")
        .accessibilityValue(
            "\(Format.rpm(actual)) RPM, 최소 \(Format.rpm(minRPM)), 최대 \(Format.rpm(maxRPM)) RPM")
    }

    /// 가속·감속 중일 때만 목표 RPM을 돌려준다. 정상 상태면 nil.
    private var rampTarget: Double? {
        guard let target, target > 0, abs(target - actual) > Self.settleThreshold else { return nil }
        return target
    }
}

/// 막대 아래의 최소·최대 RPM. 막대가 0부터 시작하므로 '최소'는 왼쪽 끝이 아니라 최소 눈금 아래에 둔다.
struct RPMScaleLabels: View {
    let minRPM: Double
    let maxRPM: Double

    var body: some View {
        Text("최대 \(Format.rpm(maxRPM))")
            .frame(maxWidth: .infinity, alignment: .trailing)
            .overlay {
                GeometryReader { geo in
                    let x = geo.size.width * CGFloat(max(0, min(1, minRPM / max(maxRPM, 1))))
                    ZStack(alignment: .leading) {
                        Color.clear
                        Text("최소 \(Format.rpm(minRPM))")
                            .fixedSize()
                            // 눈금 가운데 아래에 두되 왼쪽 끝 밖으로 나가지 않게 한다.
                            .alignmentGuide(.leading) { d in -max(0, x - d.width / 2) }
                    }
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .accessibilityElement(children: .combine)
    }
}

/// 살짝 들어간 유리 홈. 위쪽 안쪽 그림자로 깊이를 주고 가는 테두리로 윤곽을 잡는다.
private struct RPMTrack: View {
    let reduceTransparency: Bool

    var body: some View {
        if reduceTransparency {
            Capsule()
                .fill(Color(nsColor: .unemphasizedSelectedContentBackgroundColor))
                .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
        } else {
            Capsule()
                .fill(
                    Color.primary.opacity(0.09)
                        .shadow(.inner(color: .black.opacity(0.22), radius: 1.2, y: 0.8))
                )
                .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))
        }
    }
}

/// 실제 회전 속도 채움. 위쪽 절반에 부드러운 흰 광택을 얹는다.
private struct RPMFill: View {
    let tint: Color
    let height: CGFloat
    let reduceTransparency: Bool

    var body: some View {
        Capsule()
            .fill(tint.gradient)
            .overlay {
                if !reduceTransparency {
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.42), location: 0),
                            .init(color: .white.opacity(0.08), location: 0.5),
                            .init(color: .clear, location: 0.55),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .padding(.horizontal, height * 0.18)
                    .padding(.top, 0.5)
                }
            }
            .clipShape(Capsule())
    }
}

/// 목표 RPM 위치를 가리키는 가는 세로 표식. 채움 위와 빈 홈 위 모두에서 보이도록
/// 반대색 테두리를 두른다.
/// `.primary`는 Liquid Glass 위에서 vibrancy로 흐려지므로 명시적인 흑백을 쓴다.
private struct RPMTargetMark: View {
    static let width: CGFloat = 2
    let height: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = colorScheme == .dark
        let ink = dark ? Color(white: 0.97) : Color(white: 0.12)
        let halo = dark ? Color.black.opacity(0.55) : Color.white.opacity(0.9)
        Capsule()
            .fill(ink)
            .frame(width: Self.width, height: height + 2)
            .shadow(color: halo, radius: 0, x: 0.75)
            .shadow(color: halo, radius: 0, x: -0.75)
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
    /// 라벨을 슬라이더 위(.vertical) 또는 오른쪽(.horizontal)에 둔다.
    var labelAxis: Axis = .vertical
    /// 보이는 라벨이 값뿐일 때 VoiceOver가 읽을 이름.
    var accessibilityTitle: String? = nil
    @ViewBuilder var label: (Double) -> Label

    @State private var draft: Double?

    var body: some View {
        let current = draft ?? value
        switch labelAxis {
        case .vertical:
            VStack(alignment: .leading, spacing: 6) {
                label(current)
                slider
            }
        case .horizontal:
            HStack(spacing: 10) {
                slider
                label(current)
            }
        }
    }

    private var slider: some View {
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
        .modifier(OptionalAccessibilityLabel(title: accessibilityTitle))
    }
}

private struct OptionalAccessibilityLabel: ViewModifier {
    let title: String?

    func body(content: Content) -> some View {
        if let title {
            content.accessibilityLabel(title)
        } else {
            content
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
    /// 세로 폭의 최솟값. 거의 변하지 않는 값의 작은 떨림이 큰 파도처럼 보이지 않게 한다.
    var minimumSpan: Double = 0.5

    var body: some View {
        GeometryReader { geo in
            if values.count > 1, let lo = values.min(), let hi = values.max() {
                let span = max(hi - lo, minimumSpan)
                // 폭을 넓힐 때는 가운데를 기준으로 넓혀 선이 위나 아래로 붙지 않게 한다.
                let base = (lo + hi) / 2 - span / 2
                let step = geo.size.width / CGFloat(values.count - 1)
                let points = values.enumerated().map { i, v in
                    CGPoint(x: CGFloat(i) * step, y: geo.size.height * (1 - CGFloat((v - base) / span)))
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
