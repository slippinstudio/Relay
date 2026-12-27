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
    func defaultsToWeeklyAndAutoInstallOff() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let controller = ApplicationUpdateController(
            updaterEnabled: false,
            userDefaults: defaults
        )

        #expect(controller.updateCheckSchedule == .weekly)
        #expect(controller.automaticallyInstallsUpdates == false)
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
    func migratesLegacySilentScheduleIdempotently() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("silent", forKey: ApplicationUpdateController.scheduleDefaultsKey)

        let controller = ApplicationUpdateController(
            updaterEnabled: false,
            userDefaults: defaults
        )
        #expect(controller.updateCheckSchedule == .weekly)
        #expect(controller.automaticallyInstallsUpdates == true)
        #expect(defaults.string(forKey: ApplicationUpdateController.scheduleDefaultsKey) == "weekly")
        #expect(defaults.bool(forKey: ApplicationUpdateController.autoInstallDefaultsKey) == true)

        controller.setAutomaticallyInstallsUpdates(false)

        let reloaded = ApplicationUpdateController(
            updaterEnabled: false,
            userDefaults: defaults
        )
        #expect(reloaded.updateCheckSchedule == .weekly)
        #expect(reloaded.automaticallyInstallsUpdates == false)

        // Explicit false must win even if legacy "silent" is present.
        defaults.set("silent", forKey: ApplicationUpdateController.scheduleDefaultsKey)
        defaults.set(false, forKey: ApplicationUpdateController.autoInstallDefaultsKey)
        let explicitOptOut = ApplicationUpdateController.loadInitialPreferences(from: defaults)
        #expect(explicitOptOut.schedule == .weekly)
        #expect(explicitOptOut.autoInstall == false)

        // Legacy SUAutomaticallyUpdate = true is intentionally not migrated (opt-in default false).
        defaults.removeObject(forKey: ApplicationUpdateController.scheduleDefaultsKey)
        defaults.removeObject(forKey: ApplicationUpdateController.autoInstallDefaultsKey)
        defaults.set(true, forKey: "SUAutomaticallyUpdate")
        let legacyAutoUpdate = ApplicationUpdateController.loadInitialPreferences(from: defaults)
        #expect(legacyAutoUpdate.schedule == .weekly)
        #expect(legacyAutoUpdate.autoInstall == false)

        // Invalid raw schedule falls back to weekly.
        defaults.set("unknown", forKey: ApplicationUpdateController.scheduleDefaultsKey)
        let fallback = ApplicationUpdateController.loadInitialPreferences(from: defaults)
        #expect(fallback.schedule == .weekly)
        #expect(fallback.autoInstall == false)
    }

    @MainActor
    @Test
    func persistsPreferencesAcrossInstances() {
        let (defaults, suiteName) = makeDefaults()
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let first = ApplicationUpdateController(
            updaterEnabled: false,
            userDefaults: defaults
        )
        first.setUpdateCheckSchedule(.monthly)
        first.setAutomaticallyInstallsUpdates(true)

        let second = ApplicationUpdateController(
            updaterEnabled: false,
            userDefaults: defaults
        )
        #expect(second.updateCheckSchedule == .monthly)
        #expect(second.automaticallyInstallsUpdates == true)
    }

    @Test
    func configurationTiesAutomaticDownloadToAutomaticInstall() {
        #expect(
            ApplicationUpdateController.configuration(for: .onLaunch, automaticallyInstallsUpdates: false)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: false,
                    automaticallyDownloadsUpdates: false,
                    automaticallyInstallsUpdates: false,
                    updateCheckInterval: nil,
                    checksInBackgroundOnLaunch: true
                )
        )
        #expect(
            ApplicationUpdateController.configuration(for: .onLaunch, automaticallyInstallsUpdates: true)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: false,
                    automaticallyDownloadsUpdates: true,
                    automaticallyInstallsUpdates: true,
                    updateCheckInterval: nil,
                    checksInBackgroundOnLaunch: true
                )
        )
        #expect(
            ApplicationUpdateController.configuration(for: .daily, automaticallyInstallsUpdates: false)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: true,
                    automaticallyDownloadsUpdates: false,
                    automaticallyInstallsUpdates: false,
                    updateCheckInterval: 86_400,
                    checksInBackgroundOnLaunch: false
                )
        )
        #expect(
            ApplicationUpdateController.configuration(for: .weekly, automaticallyInstallsUpdates: true)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: true,
                    automaticallyDownloadsUpdates: true,
                    automaticallyInstallsUpdates: true,
                    updateCheckInterval: 604_800,
                    checksInBackgroundOnLaunch: false
                )
        )
        #expect(
            ApplicationUpdateController.configuration(for: .monthly, automaticallyInstallsUpdates: false)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: true,
                    automaticallyDownloadsUpdates: false,
                    automaticallyInstallsUpdates: false,
                    updateCheckInterval: 2_592_000,
                    checksInBackgroundOnLaunch: false
                )
        )
        #expect(
            ApplicationUpdateController.configuration(for: .never, automaticallyInstallsUpdates: true)
                == UpdateCheckConfiguration(
                    automaticallyChecksForUpdates: false,
                    automaticallyDownloadsUpdates: false,
                    automaticallyInstallsUpdates: false,
                    updateCheckInterval: nil,
                    checksInBackgroundOnLaunch: false
                )
        )
    }
}
