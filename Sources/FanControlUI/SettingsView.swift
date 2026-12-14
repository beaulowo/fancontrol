import SwiftUI
import FanControlContracts

struct SettingsView: View {
    let viewModel: FanControlViewModel
    @State private var isConfirmingUnregister = false

    var body: some View {
        let prefs = viewModel.preferences

        Form {
            // MARK: 제어 권한 도우미
            Section("제어 권한 도우미") {
                HelperStatusRow(status: viewModel.helperStatus)

                HStack(spacing: 8) {
                    switch viewModel.helperStatus {
                    case .notRegistered:
                        Button("등록") { Task { await viewModel.registerHelper() } }
                            .buttonStyle(.glassProminent)
                    case .enabled, .requiresApproval:
                        Button("다시 등록") { Task { await viewModel.registerHelper() } }
                        Button("해제", role: .destructive) { isConfirmingUnregister = true }
                    case .unavailable:
                        EmptyView()
                    }
                    if viewModel.isHelperBusy {
                        ProgressView().controlSize(.small)
                    }
                    Spacer()
                    Button("시스템 설정에서 로그인 항목 열기") { viewModel.openLoginItemsSettings() }
                }
                .disabled(viewModel.isHelperBusy)
            }

            // MARK: 메뉴바 및 일반
            Section("메뉴바") {
                Picker("표시 스타일", selection: prefsBinding(\.menuBarStyle)) {
                    ForEach(MenuBarDisplayStyle.allCases) { Text($0.localizedTitle).tag($0) }
                }

                Picker("표시할 센서", selection: prefsBinding(\.menuBarSensorID)) {
                    if viewModel.sensor(prefs.menuBarSensorID) == nil {
                        Text("알 수 없는 센서").tag(prefs.menuBarSensorID)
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
                .disabled(prefs.menuBarStyle == .iconOnly || prefs.menuBarStyle == .rpm)

                Picker("표시할 팬", selection: prefsBinding(\.menuBarFanIndex)) {
                    if !viewModel.fans.contains(where: { $0.id == prefs.menuBarFanIndex }) {
                        Text("팬 \(prefs.menuBarFanIndex + 1)").tag(prefs.menuBarFanIndex)
                    }
                    ForEach(viewModel.fans) { Text($0.name).tag($0.id) }
                }
                .disabled(prefs.menuBarStyle == .iconOnly || prefs.menuBarStyle == .temperature)
            }

            Section("일반") {
                Picker("온도 단위", selection: prefsBinding(\.temperatureUnit)) {
                    ForEach(TemperatureUnit.allCases) { Text($0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)

                Toggle("온도 소수점 표시", isOn: prefsBinding(\.showDecimalTemperature))
                Toggle("Dock에 아이콘 표시", isOn: prefsBinding(\.showDockIcon))
                Toggle("로그인 시 자동 실행", isOn: prefsBinding(\.launchAtLogin))
                Toggle("앱 종료 시 자동 제어로 복귀", isOn: safetyBinding(\.restoreAutoOnQuit))

                Picker("갱신 주기", selection: prefsBinding(\.pollIntervalSeconds)) {
                    Text("0.5초").tag(0.5)
                    Text("1초").tag(1.0)
                    Text("2초").tag(2.0)
                }
                .pickerStyle(.segmented)
            }
        }
        .formStyle(.grouped)
        .task { await viewModel.refreshHelperStatus() }
        .confirmationDialog("제어 권한 도우미를 해제할까요?", isPresented: $isConfirmingUnregister) {
            Button("해제", role: .destructive) { Task { await viewModel.unregisterHelper() } }
            Button("취소", role: .cancel) {}
        } message: {
            Text("해제하면 팬이 시스템 자동 제어로 돌아가고, 다시 등록할 때까지 읽기 전용으로 동작합니다.")
        }
    }

    private func prefsBinding<T>(_ keyPath: WritableKeyPath<AppPreferences, T>) -> Binding<T> {
        Binding(
            get: { viewModel.preferences[keyPath: keyPath] },
            set: { value in viewModel.updatePreferences { $0[keyPath: keyPath] = value } }
        )
    }

    private func safetyBinding<T>(_ keyPath: WritableKeyPath<SafetyConfig, T>) -> Binding<T> {
        Binding(
            get: { viewModel.configuration.safety[keyPath: keyPath] },
            set: { value in viewModel.updateSafety { $0[keyPath: keyPath] = value } }
        )
    }
}

struct HelperStatusRow: View {
    let status: HelperStatus

    var body: some View {
        let info = Self.info(status)
        HStack(spacing: 10) {
            Image(systemName: info.symbol)
                .font(.title2)
                .foregroundStyle(info.tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(info.title).font(.headline)
                Text(info.message).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .help(Self.unavailableReason(status) ?? "")
    }

    static func info(_ status: HelperStatus) -> (symbol: String, tint: Color, title: String, message: String) {
        switch status {
        case .enabled:
            return ("checkmark.shield", .green, "활성", "팬 속도를 직접 제어할 수 있습니다.")
        case .requiresApproval:
            return ("exclamationmark.shield", .orange, "승인 필요", "시스템 설정의 로그인 항목에서 허용해야 합니다.")
        case .notRegistered:
            return ("exclamationmark.shield", .secondary, "미등록", "등록하기 전까지는 읽기 전용으로 동작합니다.")
        case .unavailable:
            return ("exclamationmark.triangle", .red, "사용 불가", "이 Mac에서는 팬 직접 제어를 지원하지 않습니다.")
        }
    }

    static func unavailableReason(_ status: HelperStatus) -> String? {
        if case .unavailable(let reason) = status { return reason }
        return nil
    }
}
