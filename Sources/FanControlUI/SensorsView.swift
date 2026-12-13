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
            FilterPills(selection: $filter)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)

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
                .width(min: 180, ideal: 240)

                TableColumn("현재") { sensor in
                    HStack(spacing: 8) {
                        Text(viewModel.formatValue(sensor))
                            .monospacedDigit()
                            .fontWeight(.semibold)
                        if sensor.kind == .temperature {
                            ThermalBadge(celsius: sensor.value)
                                .fixedSize()
                        }
                    }
                }
                .width(min: 180, ideal: 200)

                TableColumn("최소") { sensor in
                    Text(viewModel.formatValue(sensor, sensor.minSessionValue))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 80)

                TableColumn("최대") { sensor in
                    Text(viewModel.formatValue(sensor, sensor.maxSessionValue))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 80)

                TableColumn("추이") { sensor in
                    Sparkline(
                        values: viewModel.series(for: sensor.id),
                        tint: sensor.kind == .power ? .yellow : ThermalLevel(celsius: sensor.value).color
                    )
                    .frame(height: 26)
                }
                .width(min: 110, ideal: 160)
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
                                .foregroundStyle(selected ? Color.white : Color.primary)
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
