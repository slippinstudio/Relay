import SwiftUI
import UniformTypeIdentifiers

enum SettingsPane: String, CaseIterable {
    case general
    case backup
    case logs
    case about

    var title: String {
        switch self {
        case .general: AppLocalized("通用")
        case .backup: AppLocalized("数据与备份")
        case .logs: AppLocalized("日志")
        case .about: AppLocalized("关于")
        }
    }
}

struct SettingsContentView: View {
    @Environment(LaunchSettings.self) private var launchSettings
    @Environment(MainWindowNavigationCoordinator.self) private var mainWindowNavigation
    var windowModel: SettingsWindowModel
    let projectService: ProjectService
    let commandConfigService: CommandConfigService
    let updateController: ApplicationUpdateController

    @State private var exportingBackup = false
    @State private var importingBackup = false
    @State private var backupDocument = BackupService.makeDocument(projects: [], commandConfigs: [])
    @State private var backupAlert: BackupAlertContext?
    @State private var selectedApplicationLanguage = ApplicationLanguage.selected()
    @State private var showingLanguageRelaunchConfirmation = false

    var body: some View {
        VStack(spacing: 0) {
            Divider()

            Group {
                switch windowModel.selectedPane {
                case .general:
                    generalSettingsPane
                case .backup:
                    backupSettingsPane
                case .logs:
                    LoggingSettingsSection(onContentHeightChange: windowModel.onPreferredHeightChange)
                case .about:
                    AboutView(updateController: updateController)
                        .onAppear {
                            windowModel.onPreferredHeightChange?(SettingsWindowController.minimumContentHeight)
                        }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .buttonBorderShape(.roundedRectangle)
        .contentShape(Rectangle())
        .frame(width: SettingsWindowController.contentWidth)
        .fileExporter(
            isPresented: $exportingBackup,
            document: backupDocument,
            contentType: .json,
            defaultFilename: BackupService.defaultFilename
        ) { result in
            if case .failure(let error) = result {
                backupAlert = .init(title: AppLocalized("备份导出失败"), message: error.localizedDescription)
            }
        }
        .fileImporter(
            isPresented: $importingBackup,
            allowedContentTypes: RelayBackupDocument.readableContentTypes,
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                guard let url = urls.first else { return }

                do {
                    try BackupService.mergeImport(
                        from: url,
                        projectService: projectService
                    )
                } catch {
                    backupAlert = .init(title: AppLocalized("备份导入失败"), message: error.localizedDescription)
                }
            case .failure(let error):
                backupAlert = .init(title: AppLocalized("备份导入失败"), message: error.localizedDescription)
            }
        }
        .alert(item: $backupAlert) { context in
            Alert(
                title: Text(context.title),
                message: Text(context.message),
                dismissButton: .default(Text("知道了"))
            )
        }
        .alert("语言更改将在重新启动后生效", isPresented: $showingLanguageRelaunchConfirmation) {
            Button("稍后", role: .cancel) {}
            Button("重新启动") {
                Task { await ApplicationRelaunchController.shared.requestRelaunch() }
            }
        } message: {
            Text("Relay 将在重新启动后使用所选语言。")
        }
        .onAppear {
            applyPendingSettingsPane()
        }
        .onChange(of: mainWindowNavigation.selectionRevision) { _, _ in
            applyPendingSettingsPane()
        }
        .onChange(of: selectedApplicationLanguage) { _, language in
            showingLanguageRelaunchConfirmation = ApplicationLanguage.select(language)
        }
    }

    private var generalSettingsPane: some View {
        @Bindable var settings = launchSettings

        return SettingsPageContainer(onContentHeightChange: windowModel.onPreferredHeightChange) {
            SettingsSectionCard("通用") {
                HStack(spacing: 12) {
                    Text("开机自动启动")
                        .font(.body)
                    Spacer()
                    Toggle("开机自动启动", isOn: $settings.isLaunchAtLoginEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                }
                .padding(.vertical, 8)

                Divider()

                HStack(spacing: 12) {
                    Text("应用语言")
                        .font(.body)
                    Spacer()
                    SettingsDropdownPicker("应用语言", selection: $selectedApplicationLanguage) {
                        ForEach(ApplicationLanguage.allCases, id: \.self) { language in
                            Text(language.displayName).tag(language)
                        }
                    }
                }
                .padding(.vertical, 8)
            }

            SettingsSectionCard("更新") {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("检查更新")
                            .font(.body)
                        Text("设置自动检查 Relay 新版本的频率")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    SettingsDropdownPicker(
                        "检查更新",
                        selection: Binding(
                            get: { updateController.updateCheckSchedule },
                            set: { updateController.setUpdateCheckSchedule($0) }
                        )
                    ) {
                        Text(UpdateCheckSchedule.onLaunch.title).tag(UpdateCheckSchedule.onLaunch)
                        Divider()
                        Text(UpdateCheckSchedule.daily.title).tag(UpdateCheckSchedule.daily)
                        Text(UpdateCheckSchedule.weekly.title).tag(UpdateCheckSchedule.weekly)
                        Text(UpdateCheckSchedule.monthly.title).tag(UpdateCheckSchedule.monthly)
                        Divider()
                        Text(UpdateCheckSchedule.never.title).tag(UpdateCheckSchedule.never)
                    }
                }
                .padding(.vertical, 8)

                Divider()

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("自动安装更新")
                            .font(.body)
                        Text("下载完成后在后台自动静默安装更新")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("自动安装更新", isOn: Binding(
                        get: {
                            updateController.updateCheckSchedule != .never
                                && updateController.automaticallyInstallsUpdates
                        },
                        set: { updateController.setAutomaticallyInstallsUpdates($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }
                .padding(.vertical, 8)
                .disabled(updateController.updateCheckSchedule == .never)
            }
        }
    }

    private var backupSettingsPane: some View {
        SettingsPageContainer(onContentHeightChange: windowModel.onPreferredHeightChange) {
            SettingsSectionCard(
                "数据与备份",
                footer: "应用状态数据存放在 ~/Library/Application Support/studio.slippindylan.Relay/ 目录下。"
            ) {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("导出备份")
                            .font(.body)
                        Text("将项目与命令配置导出为备份文件")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("导出备份") {
                        backupDocument = BackupService.makeDocument(
                            projects: projectService.projects,
                            commandConfigs: commandConfigService.configs
                        )
                        exportingBackup = true
                    }
                    .buttonStyle(.borderedProminent)
                    .fixedSize()
                }
                .padding(.vertical, 8)

                Divider()

                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("导入备份")
                            .font(.body)
                        Text("从备份文件合并导入项目与命令配置")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("导入备份") {
                        importingBackup = true
                    }
                    .fixedSize()
                }
                .padding(.vertical, 8)

                Divider()

                HStack(alignment: .center, spacing: 12) {
                    Text("数据目录")
                        .font(.body)
                    Spacer()
                    Button("打开数据目录") {
                        BackupService.revealAppSupportDirectory()
                    }
                    .fixedSize()
                }
                .padding(.vertical, 8)
            }
        }
    }

    private func applyPendingSettingsPane() {
        guard let pane = mainWindowNavigation.consumePendingSettingsPane() else {
            return
        }
        if let onSelectPane = windowModel.onSelectPane {
            onSelectPane(pane)
        } else {
            windowModel.selectedPane = pane
        }
    }
}

private struct BackupAlertContext: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}
