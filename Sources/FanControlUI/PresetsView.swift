import SwiftUI
import UniformTypeIdentifiers
import FanControlContracts

struct PresetsView: View {
    let viewModel: FanControlViewModel

    @State private var exportDocument: JSONConfigDocument?
    @State private var isExporting = false
    @State private var isConfirmingImport = false
    @State private var isImporting = false
    @State private var pendingReset: FanPreset?
    @State private var isAddingManualRule = false

    var body: some View {
        let automation = viewModel.configuration.automation

        Form {
            Section("기본 프리셋") {
                ForEach(viewModel.presets.filter(\.isBuiltIn)) { preset in
                    PresetRow(viewModel: viewModel, preset: preset, requestReset: {})
                }
            }

            Section(BuiltInPresets.customName) {
                if let custom = viewModel.customPreset {
                    PresetRow(viewModel: viewModel, preset: custom, requestReset: { pendingReset = custom })
                } else {
                    Text("사이드바의 ‘사용자 설정’에서 커브를 만들거나 기본 프리셋을 복사하세요.")
                        .foregroundStyle(.secondary)
                }
            }

            Section("자동 전환") {
                Toggle("자동 전환 사용", isOn: automationBinding(\.isEnabled))
                Group {
                    PresetPicker(title: "전원 어댑터 연결 시", presets: viewModel.presets, selection: automationBinding(\.acPowerPresetID))
                    PresetPicker(title: "배터리 사용 시", presets: viewModel.presets, selection: automationBinding(\.batteryPresetID))
                    PresetPicker(title: "저전력 모드 시", presets: viewModel.presets, selection: automationBinding(\.lowPowerModePresetID))
                }
                .disabled(!automation.isEnabled)
            }

            Section {
                if automation.appRules.isEmpty {
                    Text("등록된 앱이 없습니다")
                        .foregroundStyle(.secondary)
                }
                ForEach(automation.appRules) { rule in
                    AppRuleRow(viewModel: viewModel, rule: rule)
                }
            } header: {
                HStack {
                    Text("앱 실행 기반 자동 전환")
                    Spacer()
                    AddAppRuleMenu(viewModel: viewModel, manualEntry: { isAddingManualRule = true })
                }
            }
            .disabled(!automation.isEnabled)
        }
        .formStyle(.grouped)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("가져오기", systemImage: "square.and.arrow.down") {
                    isConfirmingImport = true
                }
                Button("내보내기", systemImage: "square.and.arrow.up") {
                    if let data = viewModel.exportConfigurationJSON() {
                        exportDocument = JSONConfigDocument(data: data)
                        isExporting = true
                    }
                }
            }
        }
        .fileExporter(
            isPresented: $isExporting,
            document: exportDocument,
            contentType: .json,
            defaultFilename: "FanControl 설정"
        ) { result in
            if case .failure(let error) = result {
                viewModel.alertMessage = "파일을 저장하지 못했습니다. \(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                do {
                    viewModel.importConfigurationJSON(try Data(contentsOf: url))
                } catch {
                    viewModel.alertMessage = "파일을 열지 못했습니다. \(error.localizedDescription)"
                }
            case .failure(let error):
                viewModel.alertMessage = "파일을 열지 못했습니다. \(error.localizedDescription)"
            }
        }
        .confirmationDialog(
            "설정을 가져올까요?",
            isPresented: $isConfirmingImport
        ) {
            Button("파일 선택…") { isImporting = true }
            Button("취소", role: .cancel) {}
        } message: {
            Text("현재 프리셋, 자동 전환, 안전 설정이 가져온 파일의 내용으로 바뀝니다.")
        }
        .confirmationDialog(
            "‘\(pendingReset?.name ?? "")’ 프리셋을 초기화할까요?",
            isPresented: Binding(get: { pendingReset != nil }, set: { if !$0 { pendingReset = nil } }),
            presenting: pendingReset
        ) { preset in
            Button("초기화", role: .destructive) { viewModel.deletePreset(preset.id) }
            Button("취소", role: .cancel) {}
        } message: { _ in
            Text("사용자 설정과 연결된 자동 전환 규칙이 삭제됩니다. 사용자 설정을 선택한 경우 자동으로 돌아갑니다.")
        }
        .sheet(isPresented: $isAddingManualRule) {
            ManualRuleSheet(viewModel: viewModel)
        }
    }

    private func automationBinding<T>(_ keyPath: WritableKeyPath<AutomationConfig, T>) -> Binding<T> {
        Binding(
            get: { viewModel.configuration.automation[keyPath: keyPath] },
            set: { value in viewModel.updateAutomation { $0[keyPath: keyPath] = value } }
        )
    }
}

// MARK: - 프리셋 행

private struct PresetRow: View {
    let viewModel: FanControlViewModel
    let preset: FanPreset
    let requestReset: () -> Void

    @FocusState private var editingName: Bool
    @State private var draftName = ""
    @State private var isEditing = false

    private var title: String { preset.isBuiltIn ? preset.name : (preset.customDetail ?? summary) }

    var body: some View {
        let active = preset.id == viewModel.activePresetID

        HStack(spacing: 12) {
            Group {
                if preset.isBuiltIn {
                    Image(systemName: preset.symbolName)
                        .foregroundStyle(.secondary)
                } else {
                    SymbolPicker(selection: preset.symbolName) { symbol in
                        var p = preset
                        p.symbolName = symbol
                        viewModel.savePreset(p)
                    }
                }
            }
            .frame(width: 28, height: 28)

            if preset.isBuiltIn {
                Text(title).lineLimit(1)
                Spacer(minLength: 12)
            } else if isEditing {
                TextField("사용자 설정 이름", text: $draftName)
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .focused($editingName)
                    .onAppear { editingName = true }
                    .onSubmit { saveName() }
                    .onExitCommand { isEditing = false }
                    .onChange(of: editingName) { _, focused in
                        if !focused { saveName() }
                    }
            } else {
                Button {
                    draftName = title
                    isEditing = true
                } label: {
                    Text(title).lineLimit(1)
                }
                .buttonStyle(.plain)
                .help("이름 편집")
                Spacer(minLength: 12)
            }

            Group {
                if active {
                    Label("사용 중", systemImage: "checkmark")
                        .foregroundStyle(Color.accentColor)
                        .fontWeight(.medium)
                } else {
                    Button("적용") { viewModel.selectPreset(preset.id) }
                }
            }
            .frame(minWidth: 72, alignment: .trailing)

            Group {
                if !preset.isBuiltIn {
                    Button("사용자 설정 초기화", systemImage: "arrow.counterclockwise") {
                        editingName = false
                        requestReset()
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("사용자 설정 초기화")
                } else if !preset.isAutoOnly {
                    Menu {
                        Button("사용자 설정으로 복사", systemImage: "document.on.document") {
                            viewModel.copyIntoCustomPreset(preset.id)
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("\(title) 추가 동작")
                } else {
                    // 자동은 복사할 내용이 없다. 다른 줄과 오른쪽 끝을 맞추기 위해 자리만 둔다.
                    Color.clear.accessibilityHidden(true)
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 28)
        }
    }

    private func saveName() {
        guard isEditing else { return }
        isEditing = false
        let name = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name != title else { return }
        var updated = preset
        updated.customDetail = name.isEmpty ? nil : name
        viewModel.savePreset(updated)
    }

    private var summary: String {
        guard preset.syncAllFans else { return "팬마다 따로 설정" }
        switch preset.defaultMode {
        case .auto: return "시스템 자동 제어"
        case .adaptive(let profile): return "\(profile.title) 적응형 제어"
        case .constant(let rpm): return "고정 속도 \(Format.rpm(Double(rpm))) RPM"
        case .sensorCurve(let curve):
            return "\(viewModel.sensor(curve.sensorID)?.displayName ?? "센서") 기준 커브"
        }
    }
}

/// 확인된 SF Symbol만 제공한다. 메뉴에는 그림이 나타내는 대상을 이름으로 붙인다.
private struct SymbolPicker: View {
    let selection: String
    let onSelect: @MainActor (String) -> Void

    static let symbols: [(symbol: String, title: String)] = [
        ("slider.horizontal.3", "슬라이더"), ("fan", "팬"), ("fan.fill", "채운 팬"),
        ("thermometer.low", "낮은 온도"), ("thermometer.medium", "중간 온도"), ("thermometer.high", "높은 온도"),
        ("bolt.fill", "번개"), ("leaf", "나뭇잎"), ("moon", "달"), ("snowflake", "눈송이"), ("flame", "불꽃"),
        ("wind", "바람"), ("hare", "토끼"), ("tortoise", "거북이"), ("gamecontroller", "게임 컨트롤러"),
        ("film", "필름"), ("hammer", "망치"), ("sparkles", "반짝임"), ("cpu", "CPU"), ("memorychip", "메모리 칩"),
    ]

    var body: some View {
        Menu {
            // 인라인 선택기는 현재 아이콘 옆에 체크 표시를 붙인다.
            Picker("아이콘", selection: Binding(get: { selection }, set: onSelect)) {
                ForEach(Self.symbols, id: \.symbol) { item in
                    Label(item.title, systemImage: item.symbol).tag(item.symbol)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Image(systemName: selection)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("아이콘 변경")
        .accessibilityLabel("아이콘 변경")
    }
}

private struct PresetPicker: View {
    let title: String
    let presets: [FanPreset]
    @Binding var selection: UUID?

    var body: some View {
        Picker(title, selection: $selection) {
            Text("바꾸지 않음").tag(UUID?.none)
            Divider()
            ForEach(presets) { preset in
                Label(preset.name, systemImage: preset.symbolName).tag(UUID?.some(preset.id))
            }
        }
    }
}

// MARK: - 앱 규칙

@MainActor
private func appIcon(for bundleID: String) -> NSImage? {
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    let icon = running.first(where: { $0.activationPolicy == .regular })?.icon
        ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map {
            NSWorkspace.shared.icon(forFile: $0.path)
        }
    guard let image = icon?.copy() as? NSImage else { return nil }
    image.size = NSSize(width: 16, height: 16)
    return image
}

private struct AppRuleRow: View {
    let viewModel: FanControlViewModel
    let rule: AppPresetRule

    var body: some View {
        HStack(spacing: 12) {
            if let icon = appIcon(for: rule.bundleIdentifier) {
                Image(nsImage: icon).accessibilityHidden(true)
            }
            Text(rule.appName)
                .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                .help(rule.bundleIdentifier)

            Spacer(minLength: 12)

            Picker("프리셋", selection: Binding(
                get: { rule.presetID },
                set: { value in update { $0.presetID = value } }
            )) {
                if viewModel.preset(rule.presetID) == nil {
                    Text("삭제된 프리셋").tag(rule.presetID)
                }
                ForEach(viewModel.presets) { preset in
                    Label(preset.name, systemImage: preset.symbolName).tag(preset.id)
                }
            }
            .labelsHidden()
            .fixedSize()
            .disabled(!rule.isEnabled)

            Toggle("\(rule.appName) 규칙 사용", isOn: Binding(
                get: { rule.isEnabled },
                set: { value in update { $0.isEnabled = value } }
            ))
            .toggleStyle(.switch)
            .labelsHidden()

            Button {
                viewModel.updateAutomation { $0.appRules.removeAll { $0.id == rule.id } }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .frame(width: 28)
            .help("규칙 삭제")
            .accessibilityLabel("\(rule.appName) 규칙 삭제")
        }
    }

    private func update(_ change: (inout AppPresetRule) -> Void) {
        viewModel.updateAutomation { automation in
            guard let i = automation.appRules.firstIndex(where: { $0.id == rule.id }) else { return }
            change(&automation.appRules[i])
        }
    }
}

private struct AddAppRuleMenu: NSViewRepresentable {
    let viewModel: FanControlViewModel
    let manualEntry: () -> Void

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: true)
        button.isBordered = false
        button.addItem(withTitle: "앱 추가")
        button.item(at: 0)?.image = NSImage(systemSymbolName: "plus", accessibilityDescription: nil)
        button.menu?.delegate = context.coordinator
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        button.isEnabled = context.environment.isEnabled
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    @MainActor
    final class Coordinator: NSObject, NSMenuDelegate {
        var parent: AddAppRuleMenu

        init(_ parent: AddAppRuleMenu) { self.parent = parent }

        func menuNeedsUpdate(_ menu: NSMenu) {
            // 펼침 버튼의 첫 항목은 닫힌 상태에서 보이는 제목이다.
            while menu.items.count > 1 { menu.removeItem(at: 1) }
            let model = parent.viewModel
            let existing = Set(model.configuration.automation.appRules.map(\.bundleIdentifier))
            let apps = model.runningUserApplications().filter { !existing.contains($0.bundleIdentifier) }
            if apps.isEmpty {
                menu.addItem(withTitle: "추가할 수 있는 실행 중인 앱이 없습니다", action: nil, keyEquivalent: "")
            } else {
                menu.addItem(.sectionHeader(title: "실행 중인 앱"))
                for app in apps {
                    let item = menu.addItem(withTitle: app.name, action: #selector(addApp), keyEquivalent: "")
                    item.target = self
                    item.representedObject = app
                    item.image = appIcon(for: app.bundleIdentifier)
                    if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
                }
            }
            menu.addItem(.separator())
            menu.addItem(withTitle: "직접 입력…", action: #selector(addManually), keyEquivalent: "").target = self
        }

        @objc private func addApp(_ sender: NSMenuItem) {
            guard let app = sender.representedObject as? RunningAppSummary else { return }
            AppRuleFactory.add(parent.viewModel, bundleID: app.bundleIdentifier, name: app.name)
        }

        @objc private func addManually() { parent.manualEntry() }
    }
}

enum AppRuleFactory {
    @MainActor
    static func add(_ viewModel: FanControlViewModel, bundleID: String, name: String) {
        let presetID = viewModel.preset(BuiltInPresets.performanceID)?.id ?? viewModel.activePresetID
        viewModel.updateAutomation {
            $0.appRules.append(AppPresetRule(bundleIdentifier: bundleID, appName: name, presetID: presetID))
        }
    }
}

private struct ManualRuleSheet: View {
    let viewModel: FanControlViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var bundleID = ""
    @State private var name = ""

    private var trimmedID: String { bundleID.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isValid: Bool {
        trimmedID.contains(".") && !trimmedID.contains(" ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("앱 직접 추가").font(.title3.weight(.semibold))
            Form {
                TextField("번들 ID", text: $bundleID, prompt: Text("com.example.app"))
                TextField("표시 이름", text: $name, prompt: Text("선택 사항"))
            }
            .formStyle(.columns)
            if !trimmedID.isEmpty && !isValid {
                Label("번들 ID는 com.example.app 형식이어야 합니다.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            HStack {
                Spacer()
                Button("취소", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("추가") {
                    let display = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    AppRuleFactory.add(viewModel, bundleID: trimmedID, name: display.isEmpty ? trimmedID : display)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}

// MARK: - JSON 문서

struct JSONConfigDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
