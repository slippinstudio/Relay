import AppKit
import Observation
import SwiftUI

extension SettingsPane: Identifiable {
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .backup: "externaldrive"
        case .logs: "doc.text"
        case .about: "info.circle"
        }
    }

    var toolbarItemIdentifier: NSToolbarItem.Identifier {
        NSToolbarItem.Identifier("relay-settings.\(rawValue)")
    }

    init?(toolbarItemIdentifier: NSToolbarItem.Identifier) {
        guard let pane = Self.allCases.first(where: {
            $0.toolbarItemIdentifier == toolbarItemIdentifier
        }) else {
            return nil
        }
        self = pane
    }
}

@MainActor
@Observable
final class SettingsWindowModel {
    var selectedPane: SettingsPane = .general
    @ObservationIgnored var onPreferredHeightChange: ((CGFloat) -> Void)?
    @ObservationIgnored var onSelectPane: ((SettingsPane) -> Void)?
}

@MainActor
final class SettingsWindowController: NSWindowController, NSToolbarDelegate {
    static let contentWidth: CGFloat = 400
    static let minimumContentHeight: CGFloat = 450
    private static let contentSize = NSSize(width: contentWidth, height: minimumContentHeight)

    private let model = SettingsWindowModel()
    private let settingsToolbar = NSToolbar(identifier: "relay-settings")
    private var resizeGeneration = 0
    private var lastFittingHeight: CGFloat = minimumContentHeight

    init(
        launchSettings: LaunchSettings,
        mainWindowNavigation: MainWindowNavigationCoordinator,
        logService: LogService,
        projectService: ProjectService,
        commandConfigService: CommandConfigService,
        updateController: ApplicationUpdateController
    ) {
        let rootView = SettingsContentView(
            windowModel: model,
            projectService: projectService,
            commandConfigService: commandConfigService,
            updateController: updateController
        )
        .environment(launchSettings)
        .environment(mainWindowNavigation)
        .environment(logService)

        let hostingController = NSHostingController(rootView: rootView)
        hostingController.sizingOptions = []
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.contentSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.contentViewController = hostingController
        window.setContentSize(Self.contentSize)
        window.contentMinSize = Self.contentSize
        window.title = AppLocalized("Relay 设置")
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true

        super.init(window: window)
        shouldCascadeWindows = false
        model.onPreferredHeightChange = { [weak self] height in
            self?.scheduleResize(toFit: height)
        }
        model.onSelectPane = { [weak self] pane in
            self?.selectPane(pane)
        }
        configureToolbar(for: window)
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleWindowScreenChange(_:)),
            name: NSWindow.didChangeScreenNotification,
            object: window
        )
    }

    @objc private func handleWindowScreenChange(_ notification: Notification) {
        resizeWindow(toFit: lastFittingHeight)
    }

    private func scheduleResize(toFit fittingHeight: CGFloat) {
        resizeGeneration += 1
        let generation = resizeGeneration
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, generation == self.resizeGeneration else { return }
            self.resizeWindow(toFit: fittingHeight)
        }
    }

    private func resizeWindow(toFit fittingHeight: CGFloat) {
        guard let window, fittingHeight.isFinite, fittingHeight > 0 else { return }
        lastFittingHeight = fittingHeight
        let visibleFrame = window.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
        let chromeHeight = window.frameRect(
            forContentRect: NSRect(x: 0, y: 0, width: Self.contentWidth, height: 100)
        ).height - 100
        let maxAllowedContentHeight: CGFloat
        if let visibleFrame {
            maxAllowedContentHeight = max(0, min(720, visibleFrame.height - chromeHeight - 24))
        } else {
            maxAllowedContentHeight = 720
        }
        let effectiveMinHeight = min(Self.minimumContentHeight, maxAllowedContentHeight)
        let contentHeight = min(max(effectiveMinHeight, fittingHeight), maxAllowedContentHeight)
        let targetMinSize = NSSize(width: Self.contentWidth, height: effectiveMinHeight)
        if abs(window.contentMinSize.height - targetMinSize.height) > 0.5
            || abs(window.contentMinSize.width - targetMinSize.width) > 0.5 {
            window.contentMinSize = targetMinSize
        }

        let oldFrame = window.frame
        let contentRect = NSRect(x: 0, y: 0, width: Self.contentWidth, height: contentHeight)
        var newFrame = window.frameRect(forContentRect: contentRect)
        newFrame.origin.x = oldFrame.origin.x
        newFrame.origin.y = oldFrame.maxY - newFrame.height
        if let visibleFrame {
            if newFrame.minY < visibleFrame.minY {
                newFrame.origin.y = visibleFrame.minY
            }
            if newFrame.maxY > visibleFrame.maxY {
                newFrame.origin.y = visibleFrame.maxY - newFrame.height
            }
            if newFrame.maxX > visibleFrame.maxX {
                newFrame.origin.x = visibleFrame.maxX - newFrame.width
            }
            if newFrame.minX < visibleFrame.minX {
                newFrame.origin.x = visibleFrame.minX
            }
        }
        guard abs(oldFrame.height - newFrame.height) > 0.5
            || abs(oldFrame.origin.x - newFrame.origin.x) > 0.5
            || abs(oldFrame.origin.y - newFrame.origin.y) > 0.5 else { return }
        window.setFrame(newFrame, display: true, animate: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func selectPane(_ pane: SettingsPane) {
        model.selectedPane = pane
        settingsToolbar.selectedItemIdentifier = pane.toolbarItemIdentifier
    }

    func present(pane: SettingsPane? = nil) {
        guard let window else { return }
        if let pane {
            selectPane(pane)
        }
        if !window.isVisible {
            window.center()
        }
        NSApplication.shared.activate()
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
    }

    private func configureToolbar(for window: NSWindow) {
        settingsToolbar.delegate = self
        settingsToolbar.displayMode = .iconAndLabel
        settingsToolbar.allowsUserCustomization = false
        settingsToolbar.autosavesConfiguration = false
        window.toolbarStyle = .preference
        window.toolbar = settingsToolbar
        window.titlebarSeparatorStyle = .none
        settingsToolbar.selectedItemIdentifier = model.selectedPane.toolbarItemIdentifier
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        SettingsPane.allCases.map(\.toolbarItemIdentifier)
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let pane = SettingsPane(toolbarItemIdentifier: itemIdentifier) else {
            return nil
        }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = pane.title
        item.paletteLabel = pane.title
        item.toolTip = pane.title
        item.image = NSImage(
            systemSymbolName: pane.symbol,
            accessibilityDescription: pane.title
        )?.withSymbolConfiguration(.init(pointSize: 18, weight: .regular))
        item.target = self
        item.action = #selector(selectToolbarPane(_:))
        item.isBordered = false
        return item
    }

    @objc private func selectToolbarPane(_ sender: NSToolbarItem) {
        guard let pane = SettingsPane(toolbarItemIdentifier: sender.itemIdentifier) else { return }
        selectPane(pane)
    }
}

@MainActor
final class SettingsWindowManager {
    static let shared = SettingsWindowManager()

    private var windowController: SettingsWindowController?
    private var launchSettings: LaunchSettings?
    private var mainWindowNavigation: MainWindowNavigationCoordinator?
    private var logService: LogService?
    private var projectService: ProjectService?
    private var commandConfigService: CommandConfigService?
    private var updateController: ApplicationUpdateController?

    private init() {}

    func configure(
        launchSettings: LaunchSettings,
        mainWindowNavigation: MainWindowNavigationCoordinator,
        logService: LogService,
        projectService: ProjectService,
        commandConfigService: CommandConfigService,
        updateController: ApplicationUpdateController
    ) {
        self.launchSettings = launchSettings
        self.mainWindowNavigation = mainWindowNavigation
        self.logService = logService
        self.projectService = projectService
        self.commandConfigService = commandConfigService
        self.updateController = updateController
    }

    func open(pane: SettingsPane? = nil) {
        if windowController == nil {
            guard let launchSettings,
                  let mainWindowNavigation,
                  let logService,
                  let projectService,
                  let commandConfigService,
                  let updateController else {
                return
            }
            windowController = SettingsWindowController(
                launchSettings: launchSettings,
                mainWindowNavigation: mainWindowNavigation,
                logService: logService,
                projectService: projectService,
                commandConfigService: commandConfigService,
                updateController: updateController
            )
        }
        windowController?.present(pane: pane)
    }
}
