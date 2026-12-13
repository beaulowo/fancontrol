import SwiftUI
import UniformTypeIdentifiers
import FanControlContracts

struct PresetsView: View {
    let viewModel: FanControlViewModel

    @State private var exportDocument: JSONConfigDocument?
    @State private var isExporting = false
    @State private var isConfirmingImport = false
    @State private var isImporting = false
    @State private var pendingDelete: FanPreset?
    @State private var isAddingManualRule = false

    var body: some View {
        let automation = viewModel.configuration.automation

        Form {
            Section("프리셋") {
                ForEach(viewModel.presets) { preset in
                    PresetRow(
                        viewModel: viewModel,
                        preset: preset,
                        requestDelete: { pendingDelete = preset }
                    )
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
                Button("새 프리셋", systemImage: "plus") {
                    viewModel.createPreset()
                }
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
            "‘\(pendingDelete?.name ?? "")’ 프리셋을 삭제할까요?",
            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { preset in
            Button("삭제", role: .destructive) { viewModel.deletePreset(preset.id) }
            Button("취소", role: .cancel) {}
        } message: { _ in
            Text("이 프리셋을 쓰던 자동 전환 규칙은 더 이상 적용되지 않습니다.")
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
    let requestDelete: () -> Void

    @State private var name: String = ""
    @FocusState private var nameFocused: Bool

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
                Text(preset.name)
                Text("기본")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
            } else {
                // Form 안에서 제목 열이 따로 생기지 않도록 라벨을 숨긴다.
                TextField("프리셋 이름", text: $name, prompt: Text("프리셋 이름"))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .focused($nameFocused)
                    .onSubmit(commitName)
                    .onChange(of: nameFocused) { _, focused in if !focused { commitName() } }
                    .frame(maxWidth: 240, alignment: .leading)
            }

            Spacer(minLength: 12)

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

            Menu {
                Button("복제", systemImage: "doc.on.doc") { viewModel.duplicatePreset(preset.id) }
                if !preset.isBuiltIn {
                    Divider()
                    Button("삭제…", systemImage: "trash", role: .destructive, action: requestDelete)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 28)
            .accessibilityLabel("\(preset.name) 추가 동작")
        }
        .onAppear { name = preset.name }
        .onChange(of: preset.name) { _, newValue in if !nameFocused { name = newValue } }
    }

    private func commitName() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            name = preset.name
            return
        }
        guard trimmed != preset.name else { return }
        var p = preset
        p.name = trimmed
        viewModel.savePreset(p)
    }
}

/// 확인된 SF Symbol만 제공한다.
private struct SymbolPicker: View {
    let selection: String
    let onSelect: (String) -> Void

    static let symbols = [
        "fan", "fan.fill", "slider.horizontal.3", "thermometer.low", "thermometer.medium", "thermometer.high",
        "bolt.fill", "leaf", "moon", "snowflake", "flame", "wind", "hare", "tortoise",
        "gamecontroller", "film", "hammer", "sparkles", "cpu", "memorychip",
    ]

    var body: some View {
        Menu {
            ForEach(Self.symbols, id: \.self) { symbol in
                Button {
                    onSelect(symbol)
                } label: {
                    Label(symbol == selection ? "현재 아이콘" : "아이콘", systemImage: symbol)
                }
            }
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

private struct AppRuleRow: View {
    let viewModel: FanControlViewModel
    let rule: AppPresetRule

    var body: some View {
        HStack(spacing: 12) {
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

private struct AddAppRuleMenu: View {
    let viewModel: FanControlViewModel
    let manualEntry: () -> Void

    var body: some View {
        Menu {
            let existing = Set(viewModel.configuration.automation.appRules.map(\.bundleIdentifier))
            let apps = viewModel.runningUserApplications().filter { !existing.contains($0.bundleIdentifier) }
            if apps.isEmpty {
                Text("추가할 수 있는 실행 중인 앱이 없습니다")
            } else {
                Section("실행 중인 앱") {
                    ForEach(apps) { app in
                        Button(app.name) {
                            AppRuleFactory.add(viewModel, bundleID: app.bundleIdentifier, name: app.name)
                        }
                    }
                }
            }
            Divider()
            Button("직접 입력…", action: manualEntry)
        } label: {
            Label("앱 추가", systemImage: "plus")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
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
