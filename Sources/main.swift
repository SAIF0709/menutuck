// MenuTuck — an original, minimal menu-bar icon hider for macOS.
// macOS 26 and earlier: an expandable separator NSStatusItem pushes icons
// to its left off the visible menu bar.
// macOS 27+: that trick is a no-op, so MenuTuck asks macOS itself to hide
// the apps left of the separator via the private MenuBarClientCore
// assessment-mode allow-list (see MenuBarShim). No network, no telemetry.

import AppKit
import ApplicationServices
import CryptoKit
import Carbon
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    private let defaults = UserDefaults.standard
    private var toggleItem: NSStatusItem!
    private var separatorItem: NSStatusItem!
    private var alwaysHiddenItem: NSStatusItem?
    private var collapsed = false
    private var cachedSeparatorX: CGFloat?
    private var cachedAlwaysHiddenX: CGFloat?
    private var collapseTimer: Timer?
    private var hotKeyRef: EventHotKeyRef?
    private var prefsWindow: NSWindow?
    private var restrictionToken: Any?
    private var cachedAlwaysHidden: Set<String> = []
    private var cachedHidden: Set<String> = []
    private var presentationMode = false
    private var userInteracted = false
    private var hoverMonitor: Any?
    private var keyRecorderMonitor: Any?
    private var guideWindow: NSWindow?
    private var shortcutLabel: NSTextField?
    private var repoField: NSTextField?

    /// macOS 27 rebuilt the menu bar; hiding there needs the native engine.
    private var useNativeEngine: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
            && MTMenuBarShim.isAvailable()
    }

    // Preference keys
    private let kAlwaysHidden = "alwaysHiddenEnabled"
    private let kAutoCollapse = "autoCollapseEnabled"
    private let kAutoCollapseSeconds = "autoCollapseSeconds"
    private let kHotKeyChoice = "hotKeyChoice" // 0 none, 1 cmd+shift+<, 2 cmd+opt+H, 3 ctrl+opt+H, 4 custom
    private let kHoverShow = "hoverShowEnabled"
    private let kPerAppList = "perAppListEnabled"
    private let kHiddenAppIDs = "hiddenAppIDs"
    private let kIconStyle = "iconStyle" // 0 chevron, 1 dot, 2 line, 3 eye
    private let kHideSystemIcons = "hideSystemIcons"
    private let kCustomKeyCode = "customKeyCode"
    private let kCustomModifiers = "customModifiers"
    private let kGitHubRepo = "githubRepo"
    private let kGuideShown = "setupGuideShown"
    private let kSeparatorStyle = "separatorStyle" // 0 line, 1 dot, 2 blank
    private let kHideOnLaunch = "hideOnLaunch"
    private let kAutoCheckUpdates = "autoCheckUpdates"

    private let expandedSeparatorLength: CGFloat = 20
    private var collapsedSeparatorLength: CGFloat {
        let widest = NSScreen.screens.map { $0.frame.width }.max() ?? 1440
        return max(500, min(widest * 2, 10000))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)
        registerDefaults()
        createStatusItems()
        installHotKeyHandler()
        registerHotKey()
        // Start expanded without the auto-hide timer so there is time to
        // Cmd-drag icons into place on first run.
        collapsed = false
        separatorItem.length = expandedSeparatorLength
        updateToggleIcon()
        installHoverMonitor()
        if defaults.bool(forKey: kAutoCheckUpdates) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                self?.checkForUpdates(silent: true)
            }
            // Keep checking while running; prompts only when an update exists.
            Timer.scheduledTimer(withTimeInterval: 6 * 60 * 60, repeats: true) { [weak self] _ in
                guard let self, self.defaults.bool(forKey: self.kAutoCheckUpdates) else { return }
                self.checkForUpdates(silent: true)
            }
        }
        if !defaults.bool(forKey: kGuideShown) {
            DispatchQueue.main.async { [weak self] in self?.showSetupGuide() }
        } else if defaults.bool(forKey: kHideOnLaunch) {
            // At boot, menu bar items register gradually and positions
            // settle late, so re-scan and re-hide a few times.
            for delay in [0.5, 1.5, 3.0, 5.0, 8.0, 12.0, 18.0, 25.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, !self.userInteracted else { return }
                    self.collapsed = false
                    self.setCollapsed(true, silent: true)
                }
            }
        }
    }

    private func registerDefaults() {
        defaults.register(defaults: [
            kAlwaysHidden: false,
            kAutoCollapse: true,
            kAutoCollapseSeconds: 5,
            kHotKeyChoice: 1,
            kHoverShow: false,
            kPerAppList: false,
            kIconStyle: 0,
            kHideSystemIcons: false,
            kGitHubRepo: "SAIF0709/menutuck",
            kGuideShown: false,
            kHideOnLaunch: true,
            kAutoCheckUpdates: true,
        ])
    }

    // MARK: - Status items

    private func createStatusItems() {
        let bar = NSStatusBar.system

        // New status items land leftmost, so creation order is the reverse
        // of the desired on-screen order:
        // [always-hidden][AH separator][hidden][separator][toggle][visible]
        toggleItem = bar.statusItem(withLength: NSStatusItem.variableLength)
        toggleItem.autosaveName = "MenuTuckToggle"
        if let button = toggleItem.button {
            button.target = self
            button.action = #selector(toggleClicked)
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "MenuTuck — click to show/hide icons, right-click for options"
        }
        updateToggleIcon()

        separatorItem = makeSeparator(autosaveName: "MenuTuckSeparator")

        if defaults.bool(forKey: kAlwaysHidden) {
            alwaysHiddenItem = makeSeparator(autosaveName: "MenuTuckAlwaysHidden")
        }
    }

    private func makeSeparator(autosaveName: String) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: expandedSeparatorLength)
        item.autosaveName = autosaveName
        if let button = item.button {
            button.title = separatorTitle()
            button.toolTip = "MenuTuck separator — Cmd-drag icons to arrange sections"
        }
        return item
    }

    private func updateToggleIcon() {
        guard let button = toggleItem.button else { return }
        switch defaults.integer(forKey: kIconStyle) {
        case 1:
            button.image = nil
            button.title = collapsed ? "●" : "○"
        case 2:
            button.image = nil
            button.title = "│"
        case 3:
            button.title = ""
            button.image = NSImage(systemSymbolName: collapsed ? "eye.slash" : "eye",
                                   accessibilityDescription: "Toggle hidden menu bar icons")
        default:
            button.title = ""
            button.image = NSImage(systemSymbolName: collapsed ? "chevron.left" : "chevron.right",
                                   accessibilityDescription: "Toggle hidden menu bar icons")
        }
    }

    // MARK: - Collapse / expand

    func setCollapsed(_ value: Bool, silent: Bool = false) {
        if useNativeEngine {
            if value {
                guard applyNativeRestriction(silent: silent) else { return } // stay expanded
            } else {
                applyNativeExpansion()
            }
            collapsed = value
            updateSeparatorVisibility()
        } else {
            collapsed = value
            separatorItem.length = value ? collapsedSeparatorLength : expandedSeparatorLength
            separatorItem.button?.title = value ? "" : "│"
        }
        updateToggleIcon()
        collapseTimer?.invalidate()
        collapseTimer = nil
        if !value && defaults.bool(forKey: kAutoCollapse) {
            let seconds = max(1, defaults.integer(forKey: kAutoCollapseSeconds))
            collapseTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(seconds),
                                                 repeats: false) { [weak self] _ in
                guard let self else { return }
                if self.defaults.bool(forKey: self.kHoverShow), self.mouseInMenuBarBand() {
                    self.setCollapsed(false) // pointer still up there; wait again
                } else {
                    self.setCollapsed(true, silent: true)
                }
            }
        }
    }

    @objc private func toggleClicked() {
        userInteracted = true
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showMenu()
        } else {
            setCollapsed(!collapsed)
        }
    }

    private func showMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: collapsed ? "Show Hidden Icons" : "Hide Icons",
                     action: #selector(menuToggle), keyEquivalent: "")
        let presentation = NSMenuItem(title: "Presentation Mode (hide everything)",
                                      action: #selector(menuPresentation), keyEquivalent: "")
        presentation.state = presentationMode ? .on : .off
        menu.addItem(presentation)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Setup Guide…",
                     action: #selector(menuSetupGuide), keyEquivalent: "")
        menu.addItem(withTitle: "Check for Updates…",
                     action: #selector(menuCheckUpdates), keyEquivalent: "")
        menu.addItem(withTitle: "Preferences…",
                     action: #selector(openPreferences), keyEquivalent: ",")
        menu.addItem(withTitle: "Quit MenuTuck",
                     action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        for item in menu.items where item.action != #selector(NSApplication.terminate(_:)) {
            item.target = self
        }
        if let button = toggleItem.button, let event = NSApp.currentEvent {
            NSMenu.popUpContextMenu(menu, with: event, for: button)
        }
    }

    @objc private func menuToggle() {
        userInteracted = true
        setCollapsed(!collapsed)
    }

    // MARK: - Global hot key (Carbon)

    private func installHotKeyHandler() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                 eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
            DispatchQueue.main.async {
                if let app = AppDelegate.shared {
                    app.setCollapsed(!app.collapsed)
                }
            }
            return noErr
        }, 1, &spec, nil, nil)
    }

    private func registerHotKey() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
        let choice = defaults.integer(forKey: kHotKeyChoice)
        let keyCode: UInt32
        let modifiers: UInt32
        switch choice {
        case 1: keyCode = 43; modifiers = UInt32(cmdKey | shiftKey)   // Cmd+Shift+< (comma key)
        case 2: keyCode = 4;  modifiers = UInt32(cmdKey | optionKey)  // Cmd+Option+H
        case 3: keyCode = 4;  modifiers = UInt32(controlKey | optionKey) // Ctrl+Option+H
        case 4:
            keyCode = UInt32(defaults.integer(forKey: kCustomKeyCode))
            modifiers = UInt32(defaults.integer(forKey: kCustomModifiers))
            if modifiers == 0 { return }
        default: return
        }
        let hotKeyID = EventHotKeyID(signature: OSType(0x4D54554B), id: 1) // 'MTUK'
        RegisterEventHotKey(keyCode, modifiers, hotKeyID,
                            GetApplicationEventTarget(), 0, &hotKeyRef)
    }


    // MARK: - Native engine (macOS 27+)

    /// Reads which apps sit in each section via Accessibility and asks macOS
    /// to show only the visible section. Returns false (and explains) when
    /// a requirement is missing, leaving the bar expanded.
    private func applyNativeRestriction(silent: Bool = false) -> Bool {
        guard Bundle.main.bundlePath.hasPrefix("/Applications/") else {
            if !silent { showAlert(title: "Move MenuTuck to /Applications",
                      text: "On macOS 27 the system only honours menu bar hiding for apps in /Applications. Quit MenuTuck, drag MenuTuck.app into /Applications, and launch it from there.") }
            return false
        }
        // Per-app list and presentation mode know the hidden set without
        // reading positions, so they need no Accessibility permission.
        if presentationMode {
            cachedHidden = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
            cachedAlwaysHidden = []
            activateRestriction(hiding: cachedHidden)
            return true
        }
        if defaults.bool(forKey: kPerAppList) {
            cachedHidden = Set(defaults.stringArray(forKey: kHiddenAppIDs) ?? [])
            cachedAlwaysHidden = []
            activateRestriction(hiding: cachedHidden)
            return true
        }
        guard AXIsProcessTrusted() else {
            if silent { return false }
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            showAlert(title: "Accessibility permission needed",
                      text: "Open System Settings > Privacy & Security, scroll down to System & App Protection Override (called Accessibility on older macOS), click +, choose MenuTuck from /Applications, pick Override System Protections, and turn it on. Then click the chevron again.")
            return false
        }
        guard let sections = scanSections() else {
            if !silent { showAlert(title: "Could not read the menu bar",
                      text: "MenuTuck could not locate its separator. Try Cmd-dragging the separator, then click the chevron again.") }
            return false
        }
        cachedAlwaysHidden = sections.alwaysHidden
        cachedHidden = sections.hidden.union(sections.alwaysHidden)
        activateRestriction(hiding: cachedHidden)
        return true
    }


    /// On macOS 27 the separators are just markers, so hide them whenever
    /// their section is hidden. (Legacy macOS needs them in the layout.)
    private func updateSeparatorVisibility() {
        guard useNativeEngine else { return }
        separatorItem.isVisible = !collapsed
        let ahActive = defaults.bool(forKey: kAlwaysHidden) && !cachedAlwaysHidden.isEmpty
        alwaysHiddenItem?.isVisible = !(collapsed || ahActive)
    }

    private func applyNativeExpansion() {
        if defaults.bool(forKey: kAlwaysHidden), !cachedAlwaysHidden.isEmpty {
            activateRestriction(hiding: cachedAlwaysHidden)
        } else {
            MTMenuBarShim.invalidate(restrictionToken)
            restrictionToken = nil
        }
    }

    private func activateRestriction(hiding hidden: Set<String>) {
        var allowed = Set(NSWorkspace.shared.runningApplications.compactMap { $0.bundleIdentifier })
        allowed.subtract(hidden)
        if let own = Bundle.main.bundleIdentifier { allowed.insert(own) }
        // All system items (clock, Wi-Fi, Control Center, ...). The ids go
        // well past 63; a narrow range silently drops Screen Mirroring.
        // Optional: hide system icons too, keeping clock (2) and Control
        // Center (8). Presentation mode always does this.
        let hideSystem = presentationMode || defaults.bool(forKey: kHideSystemIcons)
        let systemItems = hideSystem
            ? [NSNumber(value: 2), NSNumber(value: 8)]
            : (0...255).map { NSNumber(value: $0) }
        MTMenuBarShim.invalidate(restrictionToken)
        restrictionToken = MTMenuBarShim.activate(
            withAllowedBundleIdentifiers: Array(allowed),
            allowedSystemItems: systemItems) { _ in }
    }

    /// Bundle IDs of apps whose menu bar items sit left of the separator
    /// (hidden) and left of the always-hidden separator, if enabled.
    private func scanSections() -> (hidden: Set<String>, alwaysHidden: Set<String>)? {
        // The separator is hidden while collapsed, so its window frame is
        // unreliable then; fall back to the last position seen while visible.
        var sepX = cachedSeparatorX
        if separatorItem.isVisible,
           let frame = separatorItem.button?.window?.frame, frame.midX > 0 {
            sepX = frame.midX
            cachedSeparatorX = sepX
        }
        if sepX == nil, let frame = toggleItem.button?.window?.frame, frame.midX > 0 {
            // Separator sits just left of the toggle; approximate until a
            // real separator position has been seen.
            sepX = frame.minX - 10
        }
        guard let sepX else { return nil }
        var ahX = cachedAlwaysHiddenX
        if let item = alwaysHiddenItem, item.isVisible,
           let frame = item.button?.window?.frame, frame.midX > 0 {
            ahX = frame.midX
            cachedAlwaysHiddenX = ahX
        }
        var hidden: Set<String> = []
        var alwaysHidden: Set<String> = []
        for app in NSWorkspace.shared.runningApplications {
            guard let bundleID = app.bundleIdentifier,
                  bundleID != Bundle.main.bundleIdentifier else { continue }
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.25)
            var extrasRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &extrasRef) == .success,
                  let extras = extrasRef else { continue }
            var childrenRef: CFTypeRef?
            guard AXUIElementCopyAttributeValue(extras as! AXUIElement, kAXChildrenAttribute as CFString, &childrenRef) == .success,
                  let children = childrenRef as? [AXUIElement] else { continue }
            for child in children {
                guard let centerX = axCenterX(child) else { continue }
                if let ahX, centerX < ahX {
                    alwaysHidden.insert(bundleID)
                } else if centerX < sepX {
                    hidden.insert(bundleID)
                }
            }
        }
        return (hidden, alwaysHidden)
    }

    private func axCenterX(_ element: AXUIElement) -> CGFloat? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posValue = posRef, let sizeValue = sizeRef else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posValue as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { return nil }
        return point.x + size.width / 2
    }

    private func showAlert(title: String, text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    func applicationWillTerminate(_ notification: Notification) {
        MTMenuBarShim.invalidate(restrictionToken)
        restrictionToken = nil
    }

    // MARK: - Optional features

    private func mouseInMenuBarBand() -> Bool {
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) })
                ?? NSScreen.main else { return false }
        return mouse.y > screen.frame.maxY - NSStatusBar.system.thickness - 4
    }

    private func installHoverMonitor() {
        hoverMonitor = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, self.collapsed, self.defaults.bool(forKey: self.kHoverShow),
                  !self.presentationMode, self.mouseInMenuBarBand() else { return }
            // Expand when the pointer reaches the toggle item's area.
            if let frame = self.toggleItem.button?.window?.frame {
                let zone = frame.insetBy(dx: -14, dy: -6)
                if NSMouseInRect(NSEvent.mouseLocation, zone, false) {
                    self.setCollapsed(false)
                }
            }
        }
    }

    @objc private func menuPresentation() {
        presentationMode.toggle()
        if presentationMode {
            if collapsed {
                // Re-apply with the presentation allow-list.
                collapsed = false
            }
            setCollapsed(true)
            if !collapsed { presentationMode = false }
        } else if collapsed {
            setCollapsed(false)
        }
    }

    @objc private func menuSetupGuide() { showSetupGuide() }

    private func showSetupGuide() {
        if guideWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 380),
                                  styleMask: [.titled, .closable],
                                  backing: .buffered, defer: false)
            window.title = "Welcome to MenuTuck"
            window.center()
            window.isReleasedWhenClosed = false
            let inApps = Bundle.main.bundlePath.hasPrefix("/Applications/")
            let text = NSTextField(wrappingLabelWithString:
                "MenuTuck hides menu bar icons behind the chevron.\n\n" +
                "1. \(inApps ? "✓" : "✗") App in /Applications — \(inApps ? "done." : "quit MenuTuck, drag MenuTuck.app into /Applications, launch it from there (required on macOS 27).")\n\n" +
                "2. Permission — on macOS 27, grant System & App Protection Override (older: Accessibility) in System Settings > Privacy & Security so MenuTuck can see icon positions. Not needed if you use the per-app list in Preferences.\n\n" +
                "3. Arrange — hold Cmd and drag icons left of the │ separator to hide them; icons right of the chevron always stay.\n\n" +
                "4. Click the chevron (or press Cmd+Shift+<) to hide/show. Right-click it for options. Everything else is optional in Preferences.")
            text.preferredMaxLayoutWidth = 430
            let openSettings = NSButton(title: "Open Privacy Settings",
                                        target: self, action: #selector(openPrivacySettings))
            let done = NSButton(title: "Done", target: self, action: #selector(closeSetupGuide))
            done.keyEquivalent = "\r"
            let stack = NSStackView(views: [text, openSettings, done])
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 16
            stack.translatesAutoresizingMaskIntoConstraints = false
            let content = NSView(frame: NSRect(x: 0, y: 0, width: 480, height: 380))
            content.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
                stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
                stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 24),
            ])
            window.contentView = content
            guideWindow = window
        }
        guideWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func closeSetupGuide() {
        defaults.set(true, forKey: kGuideShown)
        guideWindow?.close()
    }

    // Update check + in-app install against GitHub Releases.
    @objc private func menuCheckUpdates() { checkForUpdates(silent: false) }

    private func checkForUpdates(silent: Bool) {
        // No GitHub API (unauthenticated rate limits): follow the
        // releases/latest redirect and read the tag from the final URL.
        guard let url = URL(string: "https://github.com/SAIF0709/menutuck/releases/latest") else { return }
        var request = URLRequest(url: url)
        request.setValue("MenuTuck", forHTTPHeaderField: "User-Agent")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { [weak self] _, response, error in
            DispatchQueue.main.async {
                guard let self else { return }
                let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
                let finalURL = response?.url
                let tag = finalURL?.lastPathComponent ?? ""
                let latest = tag.hasPrefix("v") ? String(tag.dropFirst()) : ""
                guard !latest.isEmpty, latest.first?.isNumber == true else {
                    if !silent {
                        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                        let detail = error?.localizedDescription ?? "HTTP \(status)"
                        self.showAlert(title: "Could not check for updates",
                                       text: "GitHub could not be reached (\(detail)). Try again later.")
                    }
                    return
                }
                if self.isVersion(latest, newerThan: current) {
                    self.promptInstallUpdate(version: latest, page: finalURL?.absoluteString ?? "")
                } else if !silent {
                    self.showAlert(title: "You're up to date",
                                   text: "MenuTuck \(current) is the latest release.")
                }
            }
        }.resume()
    }

    private func isVersion(_ a: String, newerThan b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private func promptInstallUpdate(version: String, page: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "MenuTuck \(version) is available"
        alert.informativeText = "Install it now? MenuTuck will download the update, replace itself, and relaunch."
        alert.addButton(withTitle: "Install and Relaunch")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "View Release")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            installUpdate(version: version)
        case .alertThirdButtonReturn:
            if let pageURL = URL(string: page) { NSWorkspace.shared.open(pageURL) }
        default:
            break
        }
    }

    private func installUpdate(version: String) {
        let base = "https://github.com/SAIF0709/menutuck/releases/download/v\(version)"
        guard let url = URL(string: "\(base)/MenuTuck.zip") else { return }
        URLSession.shared.downloadTask(with: url) { [weak self] tempURL, _, error in
            // The system deletes the download temp file when this handler
            // returns, so move it somewhere stable first.
            var stableURL: URL?
            if let tempURL {
                let dest = FileManager.default.temporaryDirectory
                    .appendingPathComponent("MenuTuckUpdate-\(UUID().uuidString).zip")
                if (try? FileManager.default.moveItem(at: tempURL, to: dest)) != nil {
                    stableURL = dest
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                guard let tempURL = stableURL, error == nil else {
                    self.showAlert(title: "Update download failed",
                                   text: "The update could not be downloaded. Try again later.")
                    return
                }
                // Fetch the published checksum, then install.
                guard let shaURL = URL(string: "\(base)/MenuTuck.zip.sha256") else { return }
                URLSession.shared.dataTask(with: shaURL) { shaData, _, _ in
                    DispatchQueue.main.async {
                        let digest = shaData.flatMap { String(data: $0, encoding: .utf8) }?
                            .split(separator: " ").first.map(String.init) ?? ""
                        do {
                            try self.replaceApp(withZipAt: tempURL, expectedVersion: version,
                                                digest: digest.isEmpty ? "" : "sha256:\(digest)")
                        } catch {
                            self.showAlert(title: "Update failed",
                                           text: "MenuTuck could not install the update (\(error.localizedDescription)). Your current version is unchanged.")
                        }
                    }
                }.resume()
            }
        }.resume()
    }

    private func replaceApp(withZipAt zipURL: URL, expectedVersion: String, digest: String) throws {
        let fm = FileManager.default
        // Verify the published SHA-256 when GitHub provides one.
        if digest.hasPrefix("sha256:") {
            let data = try Data(contentsOf: zipURL)
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard hash == String(digest.dropFirst("sha256:".count)) else {
                throw NSError(domain: "MenuTuck", code: 1,
                              userInfo: [NSLocalizedDescriptionKey: "checksum mismatch"])
            }
        }
        let work = fm.temporaryDirectory.appendingPathComponent("MenuTuckUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zipURL.path, work.path]
        try unzip.run()
        unzip.waitUntilExit()
        guard unzip.terminationStatus == 0 else {
            throw NSError(domain: "MenuTuck", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "could not unzip update"])
        }

        let newApp = work.appendingPathComponent("MenuTuck.app")
        guard let newBundle = Bundle(url: newApp),
              newBundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              (newBundle.infoDictionary?["CFBundleShortVersionString"] as? String) == expectedVersion
        else {
            throw NSError(domain: "MenuTuck", code: 3,
                          userInfo: [NSLocalizedDescriptionKey: "downloaded app did not match the release"])
        }

        // Swap bundles, keeping a backup until the new one is in place.
        let currentApp = URL(fileURLWithPath: Bundle.main.bundlePath)
        let backup = work.appendingPathComponent("MenuTuck-backup.app")
        try fm.moveItem(at: currentApp, to: backup)
        do {
            try fm.moveItem(at: newApp, to: currentApp)
        } catch {
            try? fm.moveItem(at: backup, to: currentApp)
            throw error
        }
        // Clear quarantine so the ad-hoc signed update launches cleanly.
        let xattr = Process()
        xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
        xattr.arguments = ["-dr", "com.apple.quarantine", currentApp.path]
        try? xattr.run()
        xattr.waitUntilExit()

        // Detached helper: waits for this process to exit, then opens the
        // updated app. Survives our own termination.
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; "
            + "open '\(currentApp.path)'"
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", script]
        try? helper.run()
        NSApp.terminate(nil)
    }

    /// Apps that own a menu bar item right now (for the per-app list).
    private func menuBarApps() -> [NSRunningApplication] {
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier != nil && $0.bundleIdentifier != Bundle.main.bundleIdentifier
        }
        guard AXIsProcessTrusted() else {
            return running.filter { $0.activationPolicy == .regular }
        }
        return running.filter { app in
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.25)
            var value: CFTypeRef?
            return AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &value) == .success
        }
    }

    // MARK: - Preferences

    @objc private func openPreferences() {
        if let old = prefsWindow {
            old.delegate = nil
            old.close()
            prefsWindow = nil
        }
        buildPreferencesWindow()
        // Reveal the always-hidden section while preferences are open.
        setAlwaysHiddenRevealed(true)
        prefsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func setAlwaysHiddenRevealed(_ revealed: Bool) {
        if useNativeEngine {
            if revealed {
                MTMenuBarShim.invalidate(restrictionToken)
                restrictionToken = nil
                separatorItem.isVisible = true
                alwaysHiddenItem?.isVisible = true
            } else if collapsed {
                _ = applyNativeRestriction()
                updateSeparatorVisibility()
            } else {
                applyNativeExpansion()
                updateSeparatorVisibility()
            }
            return
        }
        guard let item = alwaysHiddenItem else { return }
        item.length = revealed ? expandedSeparatorLength : collapsedSeparatorLength
        item.button?.title = revealed ? "│" : ""
    }

    private func buildPreferencesWindow() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 480),
                              styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = "MenuTuck Preferences"
        window.center()
        window.delegate = self
        window.isReleasedWhenClosed = false

        func makeStack() -> NSStackView {
            let stack = NSStackView()
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 12
            stack.translatesAutoresizingMaskIntoConstraints = false
            return stack
        }
        func note(_ stack: NSStackView, _ text: String) {
            let label = NSTextField(wrappingLabelWithString: text)
            label.preferredMaxLayoutWidth = 450
            label.textColor = .secondaryLabelColor
            stack.addArrangedSubview(label)
        }
        func addTab(_ tabs: NSTabView, _ title: String, _ stack: NSStackView) {
            let content = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 100))
            content.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
                stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
                stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            ])
            content.layoutSubtreeIfNeeded()
            let height = max(stack.fittingSize.height + 40, 420)
            content.setFrameSize(NSSize(width: 500, height: height))
            content.setBoundsOrigin(NSPoint(x: 0, y: height - 420))
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 420))
            scroll.hasVerticalScroller = true
            scroll.drawsBackground = false
            scroll.autoresizingMask = [.width, .height]
            scroll.documentView = content
            let item = NSTabViewItem(identifier: title)
            item.label = title
            item.view = scroll
            tabs.addTabViewItem(item)
        }

        let tabs = NSTabView(frame: NSRect(x: 0, y: 0, width: 520, height: 480))
        tabs.autoresizingMask = [.width, .height]

        // General
        let general = makeStack()
        note(general, "Hold Cmd and drag menu bar icons: left of the │ separator hides, " +
             "right of the chevron always stays. Or use the per-app list in the Apps tab.")
        general.addArrangedSubview(makeCheckbox(
            title: "Enable always-hidden section (second separator)",
            key: kAlwaysHidden, action: #selector(alwaysHiddenChanged(_:))))
        general.addArrangedSubview(makeCheckbox(
            title: "Hide icons automatically on launch",
            key: kHideOnLaunch, action: #selector(simpleToggleChanged(_:))))
        general.addArrangedSubview(makeCheckbox(
            title: "Check for updates automatically",
            key: kAutoCheckUpdates, action: #selector(simpleToggleChanged(_:))))
        general.addArrangedSubview(makeCheckbox(
            title: "Automatically hide icons again",
            key: kAutoCollapse, action: #selector(autoCollapseChanged(_:))))
        let secondsRow = NSStackView()
        secondsRow.orientation = .horizontal
        secondsRow.spacing = 8
        secondsRow.addArrangedSubview(NSTextField(labelWithString: "Hide again after (seconds):"))
        let stepper = NSStepper()
        stepper.minValue = 1
        stepper.maxValue = 60
        stepper.integerValue = defaults.integer(forKey: kAutoCollapseSeconds)
        stepper.target = self
        stepper.action = #selector(secondsChanged(_:))
        secondsRow.addArrangedSubview(stepper)
        let secondsLabel = NSTextField(labelWithString: "\(stepper.integerValue)")
        secondsLabel.tag = 100
        secondsRow.addArrangedSubview(secondsLabel)
        general.addArrangedSubview(secondsRow)
        general.addArrangedSubview(makeCheckbox(
            title: "Show hidden icons on hover over the chevron",
            key: kHoverShow, action: #selector(simpleToggleChanged(_:))))
        general.addArrangedSubview(makeCheckbox(
            title: "Also hide system icons when collapsed (keeps clock + Control Center)",
            key: kHideSystemIcons, action: #selector(simpleToggleChanged(_:))))
        let loginCheckbox = NSButton(checkboxWithTitle: "Start MenuTuck at login",
                                     target: self, action: #selector(loginChanged(_:)))
        if #available(macOS 13.0, *) {
            loginCheckbox.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        }
        general.addArrangedSubview(loginCheckbox)
        addTab(tabs, "General", general)

        // Appearance
        let appearance = makeStack()
        let styleRow = NSStackView()
        styleRow.orientation = .horizontal
        styleRow.spacing = 8
        styleRow.addArrangedSubview(NSTextField(labelWithString: "Menu bar icon:"))
        let stylePopup = NSPopUpButton()
        stylePopup.addItems(withTitles: ["Chevron ›", "Dot ●", "Line │", "Eye"])
        stylePopup.selectItem(at: defaults.integer(forKey: kIconStyle))
        stylePopup.target = self
        stylePopup.action = #selector(iconStyleChanged(_:))
        styleRow.addArrangedSubview(stylePopup)
        appearance.addArrangedSubview(styleRow)
        let sepRow = NSStackView()
        sepRow.orientation = .horizontal
        sepRow.spacing = 8
        sepRow.addArrangedSubview(NSTextField(labelWithString: "Separator style:"))
        let sepPopup = NSPopUpButton()
        sepPopup.addItems(withTitles: ["Line │", "Dot •", "Blank"])
        sepPopup.selectItem(at: defaults.integer(forKey: kSeparatorStyle))
        sepPopup.target = self
        sepPopup.action = #selector(separatorStyleChanged(_:))
        sepRow.addArrangedSubview(sepPopup)
        appearance.addArrangedSubview(sepRow)
        note(appearance, "The separator hides automatically while icons are collapsed " +
             "on macOS 27. Changes apply immediately.")
        addTab(tabs, "Appearance", appearance)

        // Apps
        let apps = makeStack()
        apps.addArrangedSubview(makeCheckbox(
            title: "Hide the ticked apps instead of using separator position",
            key: kPerAppList, action: #selector(simpleToggleChanged(_:))))
        note(apps, "Ticked apps hide when you collapse. This mode needs no " +
             "Accessibility permission.")
        let hiddenIDs = Set(defaults.stringArray(forKey: kHiddenAppIDs) ?? [])
        for app in menuBarApps().sorted(by: { ($0.localizedName ?? "") < ($1.localizedName ?? "") }) {
            guard let id = app.bundleIdentifier else { continue }
            let box = NSButton(checkboxWithTitle: app.localizedName ?? id,
                               target: self, action: #selector(perAppChanged(_:)))
            box.state = hiddenIDs.contains(id) ? .on : .off
            box.identifier = NSUserInterfaceItemIdentifier(id)
            apps.addArrangedSubview(box)
        }
        addTab(tabs, "Apps", apps)

        // Shortcut
        let shortcut = makeStack()
        let hotKeyRow = NSStackView()
        hotKeyRow.orientation = .horizontal
        hotKeyRow.spacing = 8
        let popup = NSPopUpButton()
        popup.addItems(withTitles: ["None", "Cmd+Shift+<", "Cmd+Option+H", "Ctrl+Option+H", "Custom"])
        popup.selectItem(at: defaults.integer(forKey: kHotKeyChoice))
        popup.target = self
        popup.action = #selector(hotKeyChanged(_:))
        hotKeyRow.addArrangedSubview(popup)
        hotKeyRow.addArrangedSubview(NSButton(title: "Record…",
                                              target: self, action: #selector(recordShortcut)))
        let label = NSTextField(labelWithString: shortcutDescription())
        shortcutLabel = label
        hotKeyRow.addArrangedSubview(label)
        shortcut.addArrangedSubview(hotKeyRow)
        note(shortcut, "The shortcut toggles hidden icons from anywhere. " +
             "Record lets you press any key combination.")
        addTab(tabs, "Shortcut", shortcut)

        // About
        let about = makeStack()
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let title = NSTextField(labelWithString: "MenuTuck \(version)")
        title.font = .boldSystemFont(ofSize: 16)
        about.addArrangedSubview(title)
        note(about, "Hide menu bar icons behind a chevron. Original open-source " +
             "app (MIT). No network except the optional update check, no telemetry.")
        about.addArrangedSubview(NSButton(title: "Show Setup Guide",
                                          target: self, action: #selector(menuSetupGuide)))
        let repoRow = NSStackView()
        repoRow.orientation = .horizontal
        repoRow.spacing = 8
        repoRow.addArrangedSubview(NSTextField(labelWithString: "Updates: github.com/SAIF0709/menutuck"))
        repoRow.addArrangedSubview(NSButton(title: "Check Now",
                                            target: self, action: #selector(menuCheckUpdates)))
        about.addArrangedSubview(repoRow)
        addTab(tabs, "About", about)

        window.contentView = tabs
        prefsWindow = window
    }

    private func shortcutDescription() -> String {
        switch defaults.integer(forKey: kHotKeyChoice) {
        case 1: return "Cmd+Shift+<"
        case 2: return "Cmd+Option+H"
        case 3: return "Ctrl+Option+H"
        case 4: return "Custom (key \(defaults.integer(forKey: kCustomKeyCode)))"
        default: return "None"
        }
    }

    @objc private func simpleToggleChanged(_ sender: NSButton) {
        // Map the checkbox to its defaults key by title.
        let key: String
        switch sender.title {
        case let t where t.hasPrefix("Show hidden icons on hover"): key = kHoverShow
        case let t where t.hasPrefix("Also hide system icons"): key = kHideSystemIcons
        case let t where t.hasPrefix("Hide the ticked apps"): key = kPerAppList
        case let t where t.hasPrefix("Hide icons automatically on launch"): key = kHideOnLaunch
        case let t where t.hasPrefix("Check for updates automatically"): key = kAutoCheckUpdates
        default: return
        }
        defaults.set(sender.state == .on, forKey: key)
    }

    @objc private func perAppChanged(_ sender: NSButton) {
        guard let id = sender.identifier?.rawValue else { return }
        var ids = Set(defaults.stringArray(forKey: kHiddenAppIDs) ?? [])
        if sender.state == .on { ids.insert(id) } else { ids.remove(id) }
        defaults.set(Array(ids), forKey: kHiddenAppIDs)
    }

    @objc private func iconStyleChanged(_ sender: NSPopUpButton) {
        defaults.set(sender.indexOfSelectedItem, forKey: kIconStyle)
        updateToggleIcon()
    }

    private func separatorTitle() -> String {
        switch defaults.integer(forKey: kSeparatorStyle) {
        case 1: return "•"
        case 2: return ""
        default: return "│"
        }
    }

    @objc private func separatorStyleChanged(_ sender: NSPopUpButton) {
        defaults.set(sender.indexOfSelectedItem, forKey: kSeparatorStyle)
        separatorItem.button?.title = separatorTitle()
        alwaysHiddenItem?.button?.title = separatorTitle()
    }

    @objc private func repoChanged(_ sender: NSTextField) {
        defaults.set(sender.stringValue.trimmingCharacters(in: .whitespaces), forKey: kGitHubRepo)
    }

    @objc private func recordShortcut() {
        shortcutLabel?.stringValue = "Press a key combo…"
        if let monitor = keyRecorderMonitor {
            NSEvent.removeMonitor(monitor)
        }
        keyRecorderMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            var modifiers: UInt32 = 0
            if event.modifierFlags.contains(.command) { modifiers |= UInt32(cmdKey) }
            if event.modifierFlags.contains(.option) { modifiers |= UInt32(optionKey) }
            if event.modifierFlags.contains(.control) { modifiers |= UInt32(controlKey) }
            if event.modifierFlags.contains(.shift) { modifiers |= UInt32(shiftKey) }
            if modifiers != 0 {
                self.defaults.set(Int(event.keyCode), forKey: self.kCustomKeyCode)
                self.defaults.set(Int(modifiers), forKey: self.kCustomModifiers)
                self.defaults.set(4, forKey: self.kHotKeyChoice)
                self.registerHotKey()
                self.shortcutLabel?.stringValue = self.shortcutDescription()
            }
            if let monitor = self.keyRecorderMonitor {
                NSEvent.removeMonitor(monitor)
                self.keyRecorderMonitor = nil
            }
            return nil // swallow the keystroke
        }
    }

    private func makeCheckbox(title: String, key: String, action: Selector) -> NSButton {
        let box = NSButton(checkboxWithTitle: title, target: self, action: action)
        box.state = defaults.bool(forKey: key) ? .on : .off
        return box
    }

    @objc private func alwaysHiddenChanged(_ sender: NSButton) {
        let enabled = sender.state == .on
        defaults.set(enabled, forKey: kAlwaysHidden)
        if enabled && alwaysHiddenItem == nil {
            alwaysHiddenItem = makeSeparator(autosaveName: "MenuTuckAlwaysHidden")
            setAlwaysHiddenRevealed(true) // preferences are open
        } else if !enabled, let item = alwaysHiddenItem {
            NSStatusBar.system.removeStatusItem(item)
            alwaysHiddenItem = nil
        }
    }

    @objc private func autoCollapseChanged(_ sender: NSButton) {
        defaults.set(sender.state == .on, forKey: kAutoCollapse)
        if !collapsed { setCollapsed(false) } // restart timer with new setting
    }

    @objc private func secondsChanged(_ sender: NSStepper) {
        defaults.set(sender.integerValue, forKey: kAutoCollapseSeconds)
        if let label = prefsWindow?.contentView?.viewWithTag(100) as? NSTextField {
            label.stringValue = "\(sender.integerValue)"
        }
    }

    @objc private func hotKeyChanged(_ sender: NSPopUpButton) {
        defaults.set(sender.indexOfSelectedItem, forKey: kHotKeyChoice)
        registerHotKey()
    }

    @objc private func loginChanged(_ sender: NSButton) {
        guard #available(macOS 13.0, *) else { return }
        do {
            if sender.state == .on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            sender.state = (SMAppService.mainApp.status == .enabled) ? .on : .off
        }
    }
}

extension AppDelegate: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) {
        if let window = notification.object as? NSWindow, window === prefsWindow {
            prefsWindow = nil
            // Re-hide the always-hidden section.
            setAlwaysHiddenRevealed(false)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
