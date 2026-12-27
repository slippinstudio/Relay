import Foundation
import Testing
@testable import Relay

struct ApplicationUpdateControllerTests {
    private func makeDefaults() -> (UserDefaults, String) {
        let suiteName = "ApplicationUpdateControllerTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        return (defaults, suiteName)
    }

    @MainActor
    @Test
    func defaultsToDailyScheduleOnCleanUserDefaults() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let controller = ApplicationUpdateController(
            updaterEnabled: false,
            userDefaults: defaults
        )

        #expect(controller.updateCheckSchedule == .daily)
    }

    @MainActor
    @Test
    func mapsLegacyDisabledAutomaticChecksToNever() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set(false, forKey: "SUEnableAutomaticChecks")

        let controller = ApplicationUpdateController(
            updaterEnabled: false,
            userDefaults: defaults
        )

        #expect(controller.updateCheckSchedule == .never)
    }

    @MainActor
    @Test
    func persistsSelectedScheduleAcrossInstances() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = ApplicationUpdateController(
            updaterEnabled: false,
            userDefaults: defaults
        )
        first.setUpdateCheckSchedule(.weekly)

        #expect(first.updateCheckSchedule == .weekly)
        #expect(defaults.string(forKey: ApplicationUpdateController.scheduleDefaultsKey) == "weekly")

        let second = ApplicationUpdateController(
            updaterEnabled: false,
            userDefaults: defaults
        )
        #expect(second.updateCheckSchedule == .weekly)
    }

    @Test
    func configurationMatchesExpectedSparkleFlagsForAllSchedules() {
        #expect(
            ApplicationUpdateController.configuration(for: .silent)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: true,
                    automaticallyDownloadsUpdates: true,
                    updateCheckInterval: 86_400,
                    checksInBackgroundOnLaunch: false
                )
        )
        #expect(
            ApplicationUpdateController.configuration(for: .onLaunch)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: false,
                    automaticallyDownloadsUpdates: false,
                    updateCheckInterval: nil,
                    checksInBackgroundOnLaunch: true
                )
        )
        #expect(
            ApplicationUpdateController.configuration(for: .daily)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: true,
                    automaticallyDownloadsUpdates: false,
                    updateCheckInterval: 86_400,
                    checksInBackgroundOnLaunch: false
                )
        )
        #expect(
            ApplicationUpdateController.configuration(for: .weekly)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: true,
                    automaticallyDownloadsUpdates: false,
                    updateCheckInterval: 604_800,
                    checksInBackgroundOnLaunch: false
                )
        )
        #expect(
            ApplicationUpdateController.configuration(for: .monthly)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: true,
                    automaticallyDownloadsUpdates: false,
                    updateCheckInterval: 2_592_000,
                    checksInBackgroundOnLaunch: false
                )
        )
        #expect(
            ApplicationUpdateController.configuration(for: .never)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: false,
                    automaticallyDownloadsUpdates: false,
                    updateCheckInterval: nil,
                    checksInBackgroundOnLaunch: false
                )
        )
    }
}
