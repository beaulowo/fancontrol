import SwiftUI
import FanControlContracts

private enum SensorFilter: Hashable, Identifiable {
    case all
    case category(SensorCategory)

    var id: String {
        switch self {
        case .all: return "all"
        case .category(let c): return c.rawValue
        }
    }

    var title: String {
        switch self {
        case .all: return "전체"
        case .category(let c): return c.localizedTitle
        }
    }

    static var allFilters: [SensorFilter] {
        [.all] + SensorCategory.allCases.map { .category($0) }
    }
}

struct SensorsView: View {
    let viewModel: FanControlViewModel

    @State private var filter: SensorFilter = .all
    @State private var query = ""

    var body: some View {
        let rows = filteredSensors
        let showRaw = viewModel.preferences.showRawSensorKeys

        VStack(alignment: .leading, spacing: 0) {
            // 표의 inset 스타일 바깥 여백과 같은 값으로 맞춰 첫 알약과 표의 왼쪽 끝을 일치시킨다.
            FilterPills(selection: $filter)
                .padding(.horizontal, Self.tableInset)
                .padding(.top, 12)
                .padding(.bottom, 8)

            Table(rows) {
                TableColumn("") { sensor in
                    let pinned = viewModel.isPinned(sensor.id)
                    Button {
                        viewModel.togglePinnedSensor(sensor.id)
                    } label: {
                        Image(systemName: pinned ? "pin.fill" : "pin")
                            .foregroundStyle(pinned ? Color.accentColor : Color.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help(pinned ? "개요와 메뉴바에서 고정 해제" : "개요와 메뉴바에 고정")
                    .accessibilityLabel(pinned ? "\(sensor.displayName) 고정 해제" : "\(sensor.displayName) 고정")
                }
                .width(32)

                TableColumn("센서") { sensor in
                    HStack(spacing: 8) {
                        Image(systemName: sensor.kind == .power ? "bolt.fill" : sensor.category.symbolName)
                            .foregroundStyle(.secondary)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(sensor.displayName)
                            if showRaw, let raw = sensor.rawKey {
                                Text(raw)
                                    .font(.callout.monospaced())
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                .width(min: 160, ideal: 220)

                TableColumn("상태") { sensor in
                    if sensor.kind == .temperature {
                        ThermalBadge(celsius: sensor.value)
                            .fixedSize()
                    }
                }
                .width(76)

                // 숫자 열은 오른쪽 끝을 맞춰 자릿수가 세로로 줄지어 보이게 한다.
                TableColumn("현재") { sensor in
                    numeric(viewModel.formatValue(sensor), emphasized: true)
                }
                .width(min: 64, ideal: 76)
                .alignment(.trailing)

                TableColumn("최소") { sensor in
                    numeric(viewModel.formatValue(sensor, sensor.minSessionValue))
                }
                .width(min: 64, ideal: 76)
                .alignment(.trailing)

                TableColumn("최대") { sensor in
                    numeric(viewModel.formatValue(sensor, sensor.maxSessionValue))
                }
                .width(min: 64, ideal: 76)
                .alignment(.trailing)

                TableColumn("추이") { sensor in
                    Sparkline(
                        values: viewModel.series(for: sensor.id),
                        tint: sensor.kind == .power ? .yellow : ThermalLevel(celsius: sensor.value).color,
                        // 온도는 10°C, 전력은 5 W보다 좁게 확대하지 않는다.
                        minimumSpan: sensor.kind == .power ? 5 : 10
                    )
                    .frame(height: 26)
                    .padding(.leading, 12)
                }
                .width(min: 100, ideal: 150)
            }
            .tableStyle(.inset)
            .alternatingRowBackgrounds(.disabled)
            .overlay {
                if rows.isEmpty {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "센서 검색")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Toggle(isOn: Binding(
                    get: { viewModel.preferences.showRawSensorKeys },
                    set: { value in viewModel.updatePreferences { $0.showRawSensorKeys = value } }
                )) {
                    Text("원시 키 표시")
                }
                .toggleStyle(.button)
            }
        }
    }

    private static let tableInset: CGFloat = 16

    private func numeric(_ text: String, emphasized: Bool = false) -> some View {
        Text(text)
            .monospacedDigit()
            .fontWeight(emphasized ? .semibold : .regular)
            .foregroundStyle(emphasized ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private var filteredSensors: [SensorReading] {
        let showRaw = viewModel.preferences.showRawSensorKeys
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        return viewModel.sensors.filter { sensor in
            if case .category(let c) = filter, sensor.category != c { return false }
            guard !trimmed.isEmpty else { return true }
            if sensor.displayName.localizedCaseInsensitiveContains(trimmed) { return true }
            if showRaw, let raw = sensor.rawKey, raw.localizedCaseInsensitiveContains(trimmed) { return true }
            return false
        }
    }
}

private struct FilterPills: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Binding var selection: SensorFilter

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(SensorFilter.allFilters) { item in
                        let selected = item == selection
                        Button {
                            selection = item
                        } label: {
                            Text(item.title)
                                .fontWeight(selected ? .semibold : .regular)
                                .modifier(PillForeground(selected: selected))
                                .padding(.horizontal, 14)
                                .padding(.vertical, 6)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .modifier(SelectablePillSurface(selected: selected, reduceTransparency: reduceTransparency))
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(1)
            }
        }
        .scrollIndicators(.never)
    }
}
