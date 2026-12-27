import Foundation
import Observation
import Sparkle

enum UpdateCheckSchedule: String, CaseIterable, Identifiable, Sendable {
    case silent
    case onLaunch
    case daily
    case weekly
    case monthly
    case never

    var id: String { rawValue }

    var title: String {
        switch self {
        case .silent: AppLocalized("运行时静默")
        case .onLaunch: AppLocalized("启动时")
        case .daily: AppLocalized("每日一次")
        case .weekly: AppLocalized("每周一次")
        case .monthly: AppLocalized("每月一次")
        case .never: AppLocalized("从不")
        }
    }
}

struct UpdateCheckConfiguration: Equatable, Sendable {
    let automaticallyChecksForUpdates: Bool
    let automaticallyDownloadsUpdates: Bool
    let updateCheckInterval: TimeInterval?
    let checksInBackgroundOnLaunch: Bool
}

@Observable
@MainActor
final class ApplicationUpdateController: NSObject, SPUUpdaterDelegate {
    static let scheduleDefaultsKey = "RelayUpdateCheckSchedule"
    private static let dailyInterval: TimeInterval = 86_400
    private static let weeklyInterval: TimeInterval = 604_800
    private static let monthlyInterval: TimeInterval = 2_592_000

    private(set) var canCheckForUpdates = false
    private(set) var updateCheckSchedule: UpdateCheckSchedule

    @ObservationIgnored private let allowedUpdateChannels: Set<String>
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private let onUpdaterWillRelaunch: @MainActor () -> Void
    @ObservationIgnored private let onUpdaterDidAbortOrFinishCycle: @MainActor () -> Void
    @ObservationIgnored private var updaterController: SPUStandardUpdaterController?
    @ObservationIgnored private var canCheckForUpdatesObservation: NSKeyValueObservation?

    init(
        updaterEnabled: Bool = (Bundle.main.object(
            forInfoDictionaryKey: "RelayUpdaterEnabled"
        ) as? String)?.localizedCaseInsensitiveCompare("YES") == .orderedSame,
        updateChannel: String = Bundle.main.object(
            forInfoDictionaryKey: "RelayUpdateChannel"
        ) as? String ?? "stable",
        userDefaults: UserDefaults = .standard,
        onUpdaterWillRelaunch: @escaping @MainActor () -> Void = {
            ApplicationQuitCoordinator.shared.markExternalRelaunchPending()
        },
        onUpdaterDidAbortOrFinishCycle: @escaping @MainActor () -> Void = {
            ApplicationQuitCoordinator.shared.clearExternalRelaunchPending()
        }
    ) {
        allowedUpdateChannels = Self.allowedChannels(for: updateChannel)
        self.userDefaults = userDefaults
        updateCheckSchedule = Self.loadInitialSchedule(from: userDefaults)
        self.onUpdaterWillRelaunch = onUpdaterWillRelaunch
        self.onUpdaterDidAbortOrFinishCycle = onUpdaterDidAbortOrFinishCycle
        super.init()

        if updaterEnabled {
            let controller = SPUStandardUpdaterController(
                startingUpdater: true,
                updaterDelegate: self,
                userDriverDelegate: nil
            )
            updaterController = controller
            applySchedule(updateCheckSchedule, to: controller.updater)
            if Self.configuration(for: updateCheckSchedule).checksInBackgroundOnLaunch {
                controller.updater.checkForUpdatesInBackground()
            }
            canCheckForUpdates = controller.updater.canCheckForUpdates
            canCheckForUpdatesObservation = controller.updater.observe(
                \.canCheckForUpdates,
                options: [.initial, .new]
            ) { [weak self] updater, _ in
                let isReady = updater.canCheckForUpdates
                Task { @MainActor [weak self] in
                    self?.canCheckForUpdates = isReady
                }
            }
        }
    }

    func checkForUpdates() {
        updaterController?.checkForUpdates(nil)
    }

    func setUpdateCheckSchedule(_ schedule: UpdateCheckSchedule) {
        updateCheckSchedule = schedule
        userDefaults.set(schedule.rawValue, forKey: Self.scheduleDefaultsKey)
        if let updater = updaterController?.updater {
            applySchedule(schedule, to: updater)
        }
    }

    func allowedChannels(for updater: SPUUpdater) -> Set<String> {
        allowedUpdateChannels
    }

    func updaterWillRelaunchApplication(_ updater: SPUUpdater) {
        onUpdaterWillRelaunch()
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: any Error) {
        onUpdaterDidAbortOrFinishCycle()
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        onUpdaterDidAbortOrFinishCycle()
    }

    static func configuration(for schedule: UpdateCheckSchedule) -> UpdateCheckConfiguration {
        switch schedule {
        case .silent:
            UpdateCheckConfiguration(
                automaticallyChecksForUpdates: true,
                automaticallyDownloadsUpdates: true,
                updateCheckInterval: dailyInterval,
                checksInBackgroundOnLaunch: false
            )
        case .onLaunch:
            UpdateCheckConfiguration(
                automaticallyChecksForUpdates: false,
                automaticallyDownloadsUpdates: false,
                updateCheckInterval: nil,
                checksInBackgroundOnLaunch: true
            )
        case .daily:
            UpdateCheckConfiguration(
                automaticallyChecksForUpdates: true,
                automaticallyDownloadsUpdates: false,
                updateCheckInterval: dailyInterval,
                checksInBackgroundOnLaunch: false
            )
        case .weekly:
            UpdateCheckConfiguration(
                automaticallyChecksForUpdates: true,
                automaticallyDownloadsUpdates: false,
                updateCheckInterval: weeklyInterval,
                checksInBackgroundOnLaunch: false
            )
        case .monthly:
            UpdateCheckConfiguration(
                automaticallyChecksForUpdates: true,
                automaticallyDownloadsUpdates: false,
                updateCheckInterval: monthlyInterval,
                checksInBackgroundOnLaunch: false
            )
        case .never:
            UpdateCheckConfiguration(
                automaticallyChecksForUpdates: false,
                automaticallyDownloadsUpdates: false,
                updateCheckInterval: nil,
                checksInBackgroundOnLaunch: false
            )
        }
    }

    private func applySchedule(_ schedule: UpdateCheckSchedule, to updater: SPUUpdater) {
        let config = Self.configuration(for: schedule)
        updater.automaticallyChecksForUpdates = config.automaticallyChecksForUpdates
        updater.automaticallyDownloadsUpdates = config.automaticallyDownloadsUpdates
        if let interval = config.updateCheckInterval {
            updater.updateCheckInterval = interval
        }
    }

    private static func loadInitialSchedule(from defaults: UserDefaults) -> UpdateCheckSchedule {
        if let rawValue = defaults.string(forKey: scheduleDefaultsKey),
           let schedule = UpdateCheckSchedule(rawValue: rawValue) {
            return schedule
        }
        if let automaticChecks = defaults.object(forKey: "SUEnableAutomaticChecks") as? Bool,
           !automaticChecks {
            return .never
        }
        return .daily
    }

    static func allowedChannels(for updateChannel: String) -> Set<String> {
        switch updateChannel {
        case "stable": []
        case "beta": ["beta"]
        case "alpha": ["alpha", "beta"]
        default: preconditionFailure("Unsupported Relay update channel: \(updateChannel)")
        }
    }
}
