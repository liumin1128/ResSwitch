import AppKit
import Foundation

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let session = DisplaySession(controller: .shared, defaults: .standard)
    private var controller: VirtualDisplayController { session.controller }
    private let launchAtLogin = LaunchAtLogin()
    private var restoreError: String?
    private var statusItem: NSStatusItem!
    private var statusMenuItem: NSMenuItem!
    private var presetItems: [String: NSMenuItem] = [:]
    private var physicalMenuItem: NSMenuItem!
    private var restoreShortcut: DisplayRestoreShortcut?
    private var keepAlert: NSAlert?
    private var rebuildMenuItem: NSMenuItem!
    private var closeMenuItem: NSMenuItem!
    private var loginMenuItem: NSMenuItem!
    private var quitItem: NSMenuItem!
    private var customResolutionsItem: NSMenuItem!
    private var customResolutionsMenu: NSMenu!
    private var isShowingCustomResolution = false

    private enum TerminationPhase {
        case idle
        case preparing
        case replied
    }

    private var terminationPhase: TerminationPhase = .idle
    private var soleDisplayWarningConfirmed = false
    private var isShowingSoleDisplayWarning = false
    private var systemIsPoweringOff = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        DisplayIdentity.pruneObsoleteSlots(in: .standard)
        controller.stateDidChange = { [weak self] in
            self?.refreshMenu()
        }
        // Logout/shutdown must not be blocked by the sole-display warning.
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(systemWillPowerOff(_:)),
            name: NSWorkspace.willPowerOffNotification,
            object: nil
        )
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(screensWillSleep), name: name, object: nil
            )
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(screensDidWake), name: name, object: nil
            )
        }
        setupStatusItem()
        refreshMenu()
        // Recovery must finish before creating another virtual display, even
        // when there is no saved preset to reopen.
        controller.restorePhysicalDisplays { [weak self] result in
            guard let self, !self.controller.isTerminating else { return }
            if case .success = result, let preset = self.session.lastPreset {
                self.applyPreset(preset, restoring: true)
            }
        }
    }

    deinit {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    @objc private func screensWillSleep(_ notification: Notification) {
        controller.screensWillSleep()
    }

    @objc private func screensDidWake(_ notification: Notification) {
        controller.screensDidWake()
    }

    @objc private func systemWillPowerOff(_ notification: Notification) {
        systemIsPoweringOff = true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        switch terminationPhase {
        case .replied:
            return .terminateNow

        case .preparing:
            // The first request is still waiting for displays to settle. Keep
            // deferring instead of returning .terminateNow, which would release
            // a display younger than the minimum lifetime.
            return .terminateLater

        case .idle:
            if !systemIsPoweringOff,
               !soleDisplayWarningConfirmed,
               !controller.needsPhysicalRestore,
               controller.isSoleOnlineDisplay,
               controller.hasOnlineDisplay {
                guard confirmSoleDisplayTermination() else {
                    return .terminateCancel
                }
                soleDisplayWarningConfirmed = true
            }

            terminationPhase = .preparing
            // Logout/shutdown should not wait as long as an explicit quit.
            let timeout: TimeInterval = systemIsPoweringOff ? 3.0 : 8.0
            let cancel: (Error) -> Void = { [weak self] error in
                guard let self else { return }
                self.terminationPhase = .idle
                self.soleDisplayWarningConfirmed = false
                sender.reply(toApplicationShouldTerminate: false)
                self.present(error: error)
            }
            controller.prepareForTermination(
                timeout: timeout, onRestoreFailure: systemIsPoweringOff ? nil : cancel
            ) { [weak self] in
                self?.finishQuit(sender)
            }
            return .terminateLater
        }
    }

    private func finishQuit(_ sender: NSApplication) {
        terminationPhase = .replied
        restoreShortcut = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        DispatchQueue.main.async { sender.reply(toApplicationShouldTerminate: true) }
    }

    // MARK: - Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(
                systemSymbolName: "display",
                accessibilityDescription: "ResSwitch"
            )
            if let image {
                image.isTemplate = true
                button.image = image
                button.imagePosition = .imageOnly
            } else {
                button.title = "R"
            }
        }

        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self

        statusMenuItem = infoItem("No virtual display")
        menu.addItem(statusMenuItem)
        menu.addItem(.separator())

        for preset in Preset.all {
            let item = NSMenuItem(
                title: preset.menuTitle,
                action: #selector(selectPreset(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = preset.id
            menu.addItem(item)
            presetItems[preset.id] = item
        }

        customResolutionsItem = NSMenuItem(
            title: "Custom Resolutions",
            action: nil,
            keyEquivalent: ""
        )
        customResolutionsMenu = NSMenu()
        customResolutionsItem.submenu = customResolutionsMenu
        customResolutionsItem.toolTip =
            "Saved client sizes; click one to apply, or create a new named resolution"
        menu.addItem(customResolutionsItem)

        menu.addItem(.separator())

        physicalMenuItem = NSMenuItem(
            title: "Virtual Display Only…",
            action: #selector(togglePhysicalDisplays),
            keyEquivalent: ""
        )
        physicalMenuItem.target = self
        physicalMenuItem.keyEquivalentModifierMask = [.control, .option, .command]
        menu.addItem(physicalMenuItem)

        rebuildMenuItem = NSMenuItem(
            title: "Rebuild Virtual Display…",
            action: #selector(rebuildVirtualDisplay),
            keyEquivalent: ""
        )
        rebuildMenuItem.target = self
        rebuildMenuItem.toolTip = "For black borders, reconnect the remote session first. Rebuilding can interrupt audio."
        menu.addItem(rebuildMenuItem)

        closeMenuItem = NSMenuItem(
            title: "Close Virtual Display",
            action: #selector(closeVirtualDisplay),
            keyEquivalent: ""
        )
        closeMenuItem.target = self
        closeMenuItem.toolTip = "Close the display and leave it off the next time ResSwitch starts."
        menu.addItem(closeMenuItem)

        menu.addItem(.separator())

        loginMenuItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        loginMenuItem.target = self
        launchAtLogin.refresh(loginMenuItem)
        menu.addItem(loginMenuItem)

        quitItem = NSMenuItem(
            title: "Quit ResSwitch",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        quitItem.toolTip = "Quit and remember the last working preset for the next launch."
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func infoItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    func menuWillOpen(_ menu: NSMenu) {
        launchAtLogin.refresh(loginMenuItem)
        controller.refreshState()
        refreshMenu()
    }

    private func refreshMenu() {
        guard statusItem != nil,
              quitItem != nil,
              customResolutionsItem != nil else { return }

        if controller.physicalState == .normal { restoreShortcut = nil }
        if let keepAlert, NSApp.modalWindow === keepAlert.window,
           controller.physicalState != .virtualOnly || controller.isTerminating {
            NSApp.abortModal()
        }
        let locked = controller.isBusy || controller.isTerminating || keepAlert != nil
        setInfo(
            statusMenuItem,
            restoreError ?? controller.statusTitle,
            font: .systemFont(ofSize: 12, weight: .semibold),
            color: .labelColor
        )

        for preset in Preset.all {
            guard let item = presetItems[preset.id] else { continue }
            item.state = controller.verifiedPreset == preset ? .on : .off
            let description = preset.usesHiDPI
                ? "HiDPI: looks like \(preset.logicalWidth)×\(preset.logicalHeight), \(preset.pixelLabel) framebuffer"
                : "1× point-perfect: \(preset.pixelLabel)"
            item.toolTip = description
            item.isEnabled = !locked
        }

        refreshCustomResolutionsMenu(locked: locked)

        let restoring = controller.needsPhysicalRestore
        physicalMenuItem.title = restoring ? "Restore Physical Displays" : "Virtual Display Only…"
        physicalMenuItem.keyEquivalent = restoreShortcut?.key ?? ""
        let blocker = controller.physicalDisplayBlocker
        physicalMenuItem.isEnabled = !locked && (restoring || blocker == nil)
        physicalMenuItem.toolTip = restoring
            ? "Turn the physical displays back on without closing the virtual display."
            : blocker?.errorDescription ?? "Turn off built-in and external displays for this session."
        rebuildMenuItem.isEnabled = !locked && controller.activePreset != nil
        closeMenuItem.isEnabled = !locked && controller.canClose

        if let button = statusItem.button {
            button.appearsDisabled = locked
        }
    }

    /// Rebuilds the Custom Resolutions submenu from persisted definitions.
    /// Saved rows apply on click; Edit and Remove live in their own submenus so
    /// the fast path stays a single click.
    private func refreshCustomResolutionsMenu(locked: Bool) {
        let definitions = CustomResolutionStore.load()
        customResolutionsMenu.removeAllItems()

        for definition in definitions {
            let item = NSMenuItem(
                title: definition.menuTitle,
                action: #selector(applySavedCustomResolution(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = definition.id
            item.isEnabled = !locked
            if let selected = controller.verifiedPreset, selected == Preset.custom(definition: definition) {
                item.state = .on
                item.toolTip = "Select again to check the resolution on this display."
            }
            customResolutionsMenu.addItem(item)
        }

        if !definitions.isEmpty {
            customResolutionsMenu.addItem(.separator())
        }

        let newItem = NSMenuItem(
            title: "New Custom Resolution…",
            action: #selector(showNewCustomResolution),
            keyEquivalent: ""
        )
        newItem.target = self
        newItem.isEnabled = !locked
        customResolutionsMenu.addItem(newItem)

        guard !definitions.isEmpty else {
            customResolutionsItem.isEnabled = !locked
            return
        }

        customResolutionsMenu.addItem(.separator())

        let editItem = NSMenuItem(
            title: "Edit Custom Resolution",
            action: nil,
            keyEquivalent: ""
        )
        editItem.submenu = customResolutionsManagementMenu(
            definitions: definitions,
            action: #selector(editSavedCustomResolution(_:)),
            locked: locked
        )
        editItem.isEnabled = !locked
        customResolutionsMenu.addItem(editItem)

        let removeItem = NSMenuItem(
            title: "Remove Custom Resolution",
            action: nil,
            keyEquivalent: ""
        )
        removeItem.submenu = customResolutionsManagementMenu(
            definitions: definitions,
            action: #selector(removeSavedCustomResolution(_:)),
            locked: locked
        )
        removeItem.isEnabled = !locked
        customResolutionsMenu.addItem(removeItem)

        customResolutionsItem.isEnabled = !locked
    }

    private func customResolutionsManagementMenu(
        definitions: [CustomResolutionDefinition],
        action: Selector,
        locked: Bool
    ) -> NSMenu {
        let menu = NSMenu()
        for definition in definitions {
            let item = NSMenuItem(
                title: definition.menuTitle,
                action: action,
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = definition.id
            item.isEnabled = !locked
            menu.addItem(item)
        }
        return menu
    }

    private func setInfo(
        _ item: NSMenuItem,
        _ title: String,
        font: NSFont,
        color: NSColor
    ) {
        item.title = title
        item.attributedTitle = NSAttributedString(
            string: title,
            attributes: [
                .font: font,
                .foregroundColor: color
            ]
        )
    }

    // MARK: - Actions

    @objc private func togglePhysicalDisplays() {
        if controller.needsPhysicalRestore { return restoreDisplays() }
        guard controller.physicalDisplayBlocker == nil else { return }
        let shortcut = DisplayRestoreShortcut { [weak self] in self?.restoreDisplays() }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Turn off all physical displays?"
        let recovery = shortcut.map { "Press \($0.label) to restore the displays at any time." }
            ?? "The restore shortcut is unavailable. Use Restore Physical Displays in the menu."
        alert.informativeText = "Make sure you can see the ResSwitch display remotely. " +
            "Confirm there within 15 seconds or your screens will turn back on.\n\n" + recovery
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Turn Off Displays")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn, controller.physicalDisplayBlocker == nil else { return }
        restoreShortcut = shortcut
        controller.useVirtualDisplayOnly { [weak self] result in
            guard let self, !self.controller.isTerminating else { return }
            switch result {
            case .success:
                // Start the modal loop outside the main dispatch queue so
                // hotkeys and reconfiguration callbacks can keep running.
                RunLoop.main.perform { [weak self] in self?.confirmVirtualOnly(recovery) }
            case .failure(let error):
                self.present(error: error)
            }
        }
    }

    private func confirmVirtualOnly(_ recovery: String) {
        guard controller.physicalState == .virtualOnly, !controller.isTerminating else { return }
        guard let id = controller.displayID, let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }) else { return restoreDisplays() }
        let alert = NSAlert()
        alert.messageText = "Keep physical displays off?"
        alert.informativeText = recovery
        alert.addButton(withTitle: "Restore Displays")
        alert.addButton(withTitle: "Keep Off")
        keepAlert = alert
        refreshMenu()
        // Another virtual display (for example UU's own screen) may be main.
        RunLoop.main.perform(inModes: [.modalPanel]) {
            let frame = screen.visibleFrame
            let size = alert.window.frame.size
            alert.window.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2))
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 15
        let countdown = Timer(timeInterval: 0.25, repeats: true) { _ in
            guard NSApp.modalWindow === alert.window else { return }
            let seconds = Int(ceil(deadline - ProcessInfo.processInfo.systemUptime))
            if seconds <= 0 {
                NSApp.abortModal()
            } else {
                alert.messageText = "Restoring displays in \(seconds) s"
            }
        }
        RunLoop.main.add(countdown, forMode: .modalPanel)
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        countdown.invalidate()
        keepAlert = nil
        refreshMenu()
        if response != .alertSecondButtonReturn, controller.physicalState == .virtualOnly {
            restoreDisplays()
        }
    }

    private func restoreDisplays() {
        guard controller.needsPhysicalRestore, !controller.isTerminating else { return }
        controller.restorePhysicalDisplays { [weak self] result in
            if case .failure(let error) = result { self?.present(error: error) }
        }
    }

    @objc private func toggleLaunchAtLogin() {
        defer { launchAtLogin.refresh(loginMenuItem) }
        do {
            try launchAtLogin.toggle()
        } catch {
            present(error: error)
        }
    }

    @objc private func selectPreset(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let preset = Preset.preset(id: id) else {
            return
        }

        applyPreset(preset)
    }

    @objc private func rebuildVirtualDisplay() {
        guard let preset = controller.activePreset else { return }
        confirmRebuild(preset)
    }

    private func confirmRebuild(_ preset: Preset, after error: Error? = nil) {
        guard !controller.isTerminating, !controller.isBusy else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = error?.localizedDescription ?? "Rebuild the virtual display?"
        let tip = error == nil
            ? "If the video has black borders, try reconnecting UU Remote with this display active first.\n\n"
            : ""
        alert.informativeText = tip + "Replacing the display at \(preset.pixelLabel) may interrupt remote video and audio. " +
            "You may need to reconnect UU Remote to restore sound."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Rebuild Display")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        applyPreset(preset, rebuild: true)
    }

    private func applyPreset(_ preset: Preset, restoring: Bool = false, rebuild: Bool = false) {
        restoreError = nil
        session.apply(preset, rebuild: rebuild) { [weak self] result in
            guard let self, case .failure(let error) = result, !self.controller.isTerminating else { return }
            if restoring {
                // Avoid a modal alert or stealing focus during login.
                NSLog("ResSwitch: could not restore \(preset.pixelLabel): \(error.localizedDescription)")
                if self.controller.activePreset == nil {
                    self.restoreError = "Couldn’t restore \(preset.pixelLabel) · Select a preset to retry"
                    self.refreshMenu()
                }
            } else if (error as? VirtualDisplayError) == .switchReverted ||
                        (error as? VirtualDisplayError) == .modeUnavailable {
                self.confirmRebuild(preset, after: error)
            } else {
                self.present(error: error)
            }
        }
    }

    // MARK: - Custom resolutions

    @objc private func showNewCustomResolution() {
        showCustomResolutionDialog(editing: nil)
    }

    @objc private func editSavedCustomResolution(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let definition = CustomResolutionStore.definition(id: id) else {
            return
        }
        showCustomResolutionDialog(editing: definition)
    }

    @objc private func applySavedCustomResolution(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let definition = CustomResolutionStore.definition(id: id) else {
            return
        }
        applyCustomResolution(definition)
    }

    @objc private func removeSavedCustomResolution(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let definition = CustomResolutionStore.definition(id: id) else {
            return
        }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Remove “\(definition.name)”?"
        alert.informativeText =
            "This preset won’t be restored on launch. The current virtual display, if any, stays open."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Remove")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertSecondButtonReturn else { return }

        session.removeCustomResolution(id: id)
        refreshMenu()
    }

    private func showCustomResolutionDialog(editing definition: CustomResolutionDefinition?) {
        guard !isShowingCustomResolution,
              !controller.isBusy,
              !controller.isTerminating else {
            return
        }

        isShowingCustomResolution = true
        defer { isShowingCustomResolution = false }

        let dialog: CustomResolutionWindowController
        if let definition {
            dialog = CustomResolutionWindowController(editing: definition)
        } else {
            let initial = initialCustomSize()
            dialog = CustomResolutionWindowController(
                mode: .create,
                initialName: suggestedCustomName(),
                initialWidth: initial.width,
                initialHeight: initial.height
            )
        }

        guard let result = dialog.run() else { return }

        if definition == nil {
            CustomResolutionStore.add(result)
        } else {
            CustomResolutionStore.update(result)
        }
        applyCustomResolution(result)
    }

    /// Applies a saved custom resolution using the HiDPI preference stored in
    /// the definition. There is no global Scale switch any more.
    private func applyCustomResolution(_ definition: CustomResolutionDefinition) {
        guard let preset = Preset.custom(definition: definition) else {
            NSLog(
                "ResSwitch: refusing invalid custom resolution " +
                "\(definition.name) \(definition.width)×\(definition.height) " +
                "hiDPI=\(definition.hiDPI)"
            )
            return
        }

        UserDefaults.standard.set(definition.width, forKey: "customWidth")
        UserDefaults.standard.set(definition.height, forKey: "customHeight")

        applyPreset(preset)
    }

    /// Suggests a non-conflicting default name for the create dialog. The field
    /// is selected on open, so the user can type over it immediately.
    private func suggestedCustomName() -> String {
        let base = "Custom"
        var candidate = base
        var index = 2
        while CustomResolutionStore.nameExists(candidate) {
            candidate = "\(base) \(index)"
            index += 1
        }
        return candidate
    }

    /// Last used custom size, or the active preset's pixel size when no custom
    /// size has been entered yet. Sizes are stored as client pixels; a 2×
    /// display's logical size is derived from them.
    private func initialCustomSize() -> (width: Int, height: Int) {
        let defaults = UserDefaults.standard
        if let width = defaults.object(forKey: "customWidth") as? Int,
           let height = defaults.object(forKey: "customHeight") as? Int,
           CustomResolution.isValid(width: width, height: height, hiDPI: false) {
            return (width, height)
        }
        if let active = controller.activePreset {
            return (active.width, active.height)
        }
        return (2560, 1440)
    }

    @objc private func closeVirtualDisplay() {
        requestClose(allowingSoleDisplay: false)
    }

    private func requestClose(allowingSoleDisplay: Bool) {
        if !allowingSoleDisplay, !controller.needsPhysicalRestore,
           controller.isSoleOnlineDisplay, controller.hasOnlineDisplay {
            guard confirmSoleDisplay(action: "Close Anyway") else { return }
            requestClose(allowingSoleDisplay: true)
            return
        }

        session.close(allowingSoleDisplay: allowingSoleDisplay) { [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result {
                if let vdError = error as? VirtualDisplayError {
                    switch vdError {
                    case .lastDisplay:
                        // State changed between the check and the call; ask
                        // again instead of silently closing the last screen.
                        self.requestClose(allowingSoleDisplay: false)
                    case .busy, .terminating:
                        break
                    default:
                        self.present(error: error)
                    }
                } else {
                    self.present(error: error)
                }
            }
        }
    }

    private func confirmSoleDisplayTermination() -> Bool {
        if isShowingSoleDisplayWarning { return false }
        isShowingSoleDisplayWarning = true
        defer { isShowingSoleDisplayWarning = false }
        return confirmSoleDisplay(action: "Quit Anyway")
    }

    private func confirmSoleDisplay(action: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "This is the only display"
        alert.informativeText = "This Mac will have no screen, and you may not be able to restore it remotely."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: action)
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertSecondButtonReturn
    }

    @objc private func quit() {
        // An explicit Quit (menu or Cmd+Q) is not a system logout. Clear a
        // stale power-off flag so the sole-display warning still appears if a
        // previous logout was cancelled.
        systemIsPoweringOff = false
        NSApp.terminate(nil)
    }

    private func present(error: Error) {
        guard !controller.isTerminating else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = error.localizedDescription

        let suggestion = (error as? LocalizedError)?.recoverySuggestion
        alert.informativeText = suggestion ?? "Try again."

        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
