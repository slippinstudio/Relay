import Foundation

enum ProjectStartupStage: String, Equatable, Sendable {
    case install
    case clean
    case start
}

enum ProjectDependencyInstallMode: Equatable, Sendable {
    case automatic
    case forceReinstall
}

private enum DependencyInstallReason: Equatable, Sendable {
    case missingArtifacts
    case fingerprintChanged
    case alwaysStrategy
    case forcedReinstall
}

enum ProjectStartupEvent: Equatable, Sendable {
    case phaseStarted(ProjectStartupStage)
    case dependenciesInstalled
    case dependencyRebuildConfirmationRequired
    case startCommandStarted(pid: Int32)
}

enum ProjectStartupPhase: Equatable, Sendable {
    case install(command: String)
    case clean(command: String)
    case start(command: String)

    var command: String {
        switch self {
        case .install(let command), .clean(let command), .start(let command):
            return command
        }
    }

    var stage: ProjectStartupStage {
        switch self {
        case .install:
            return .install
        case .clean:
            return .clean
        case .start:
            return .start
        }
    }
}

struct ProjectStartupPlan: Equatable, Sendable {
    let phases: [ProjectStartupPhase]
    let messages: [String]
    let shellScript: String
    let installDirectory: String?
    let shouldInstallDependencies: Bool
    let dependencyFingerprint: String?
}

struct ProjectStartupCoordinator {
    nonisolated static let startPhaseMessagePrefix = "[系统] 准备启动命令: "
    nonisolated static let installCompletedMessage = "[系统] 依赖安装完成"
    nonisolated static let controlSignalPrefix = "__RELAY_STARTUP_PHASE__:"
    nonisolated static let pnpmNoTTYMarker = "ERR_PNPM_ABORTED_REMOVE_MODULES_DIR_NO_TTY"

    static func startPhaseMessage(command: String) -> String {
        AppLocalized("terminal.startup.preparing_start_prefix") + command
    }

    static var localizedInstallCompletedMessage: String {
        AppLocalized("terminal.startup.dependencies_installed")
    }

    nonisolated static func requiresInteractiveDependencyRebuild(in output: String) -> Bool {
        output.contains(pnpmNoTTYMarker)
    }

    static func shouldInstallDependencies(
        for project: Project,
        fileManager: FileManager = .default
    ) -> Bool {
        let dependencyState = ProjectDependencyResolver.state(at: project.path, fileManager: fileManager)
        return installReason(for: project, dependencyState: dependencyState, mode: .automatic) != nil
    }

    private static func installReason(
        for project: Project,
        dependencyState: ProjectDependencyState,
        mode: ProjectDependencyInstallMode
    ) -> DependencyInstallReason? {
        let installCommand = project.installCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !installCommand.isEmpty else { return nil }

        if mode == .forceReinstall {
            return .forcedReinstall
        }

        switch project.installStrategy {
        case .never:
            return nil
        case .always:
            return .alwaysStrategy
        case .ifMissing:
            guard dependencyState.fingerprint != nil else { return nil }
            if !dependencyState.hasInstallArtifact {
                return .missingArtifacts
            }
            guard let preparedFingerprint = project.preparedDependencyFingerprint else { return nil }
            return dependencyState.fingerprint != preparedFingerprint ? .fingerprintChanged : nil
        }
    }

    static func makePlan(
        for project: Project,
        fallbackCleanCommand: String,
        includesClean: Bool = false,
        dependencyInstallMode: ProjectDependencyInstallMode = .automatic,
        fileManager: FileManager = .default
    ) -> ProjectStartupPlan {
        let installCommand = project.installCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanCommand = project.cleanCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        let startCommand = project.startCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallbackCleanCommand = fallbackCleanCommand.trimmingCharacters(in: .whitespacesAndNewlines)

        let dependencyState = ProjectDependencyResolver.state(at: project.path, fileManager: fileManager)
        let reason = installReason(for: project, dependencyState: dependencyState, mode: dependencyInstallMode)
        let shouldInstall = reason != nil
        var phases: [ProjectStartupPhase] = []

        if let reason {
            let workspaceRootPath = dependencyState.workspaceRootPath
            // Wrap in a subshell with export so chained install commands inherit the variable
            // without leaking it into later clean/start phases.
            let effectiveInstallCommand = reason == .forcedReinstall
                ? "(export npm_config_confirm_modules_purge=false; \(installCommand)\n)"
                : installCommand
            let command: String
            if ProjectPath.canonical(workspaceRootPath) == ProjectPath.canonical(project.path) {
                command = effectiveInstallCommand
            } else {
                command = "(cd \(ShellEscape.escape(workspaceRootPath)) && \(effectiveInstallCommand))"
            }
            phases.append(.install(command: command))
        }

        if includesClean {
            let resolvedCleanCommand = cleanCommand.isEmpty ? fallbackCleanCommand : cleanCommand
            if !resolvedCleanCommand.isEmpty {
                phases.append(.clean(command: resolvedCleanCommand))
            }
        }

        phases.append(.start(command: startCommand))

        let messages = installMessages(
            for: reason,
            installCommand: installCommand
        )

        return ProjectStartupPlan(
            phases: phases,
            messages: messages,
            shellScript: buildShellScript(for: project.path, phases: phases, messages: messages),
            installDirectory: shouldInstall ? dependencyState.workspaceRootPath : nil,
            shouldInstallDependencies: shouldInstall,
            dependencyFingerprint: dependencyState.fingerprint
        )
    }

    nonisolated static let startPhaseMessagePrefixes = [startPhaseMessagePrefix, AppLocalized("terminal.startup.preparing_start_prefix")]

    nonisolated static func containsStartPhaseMessage(_ output: String) -> Bool {
        startPhaseMessagePrefixes.contains(where: output.contains)
    }

    nonisolated static func event(forControlLine line: String) -> ProjectStartupEvent? {
        guard let markerRange = line.range(of: controlSignalPrefix) else { return nil }
        let suffix = line[markerRange.upperBound...]
        let rawStage = suffix.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        if rawStage == "install-completed" {
            return .dependenciesInstalled
        }
        guard let stage = ProjectStartupStage(rawValue: rawStage) else { return nil }
        return .phaseStarted(stage)
    }

    private static func installMessages(
        for reason: DependencyInstallReason?,
        installCommand: String
    ) -> [String] {
        guard let reason else { return [] }

        switch reason {
        case .forcedReinstall:
            return [AppLocalizedFormat("terminal.startup.reinstalling_dependencies", installCommand)]
        case .missingArtifacts:
            return [
                AppLocalized("terminal.startup.checking_dependencies"),
                AppLocalizedFormat("terminal.startup.missing_dependencies", installCommand)
            ]
        case .fingerprintChanged:
            return [
                AppLocalized("terminal.startup.checking_dependencies"),
                AppLocalizedFormat("terminal.startup.dependencies_changed", installCommand)
            ]
        case .alwaysStrategy:
            return [
                AppLocalized("terminal.startup.checking_dependencies"),
                AppLocalizedFormat("terminal.startup.install_required", installCommand)
            ]
        }
    }

    private static func buildShellScript(
        for path: String,
        phases: [ProjectStartupPhase],
        messages: [String]
    ) -> String {
        var lines = [
            "set -e",
            "cd \(ShellEscape.escape(path))"
        ]

        lines.append(contentsOf: messages.map(shellPrintLine))

        for phase in phases {
            lines.append(controlSignalLine(for: phase.stage))

            switch phase {
            case .install(let command):
                lines.append(command)
                lines.append(shellPrintLine("\(controlSignalPrefix)install-completed"))
                lines.append(shellPrintLine(localizedInstallCompletedMessage))
            case .clean(let command):
                lines.append(command)
            case .start(let command):
                lines.append(shellPrintLine(startPhaseMessage(command: command)))
                lines.append(command)
            }
        }

        return lines.joined(separator: "\n")
    }

    private static func shellPrintLine(_ message: String) -> String {
        "printf '%s\\n' \(ShellEscape.escape(message))"
    }

    private static func controlSignalLine(for stage: ProjectStartupStage) -> String {
        shellPrintLine("\(controlSignalPrefix)\(stage.rawValue)")
    }
}
