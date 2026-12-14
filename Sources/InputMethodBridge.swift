import AppKit
import Carbon
import Combine
import Foundation

/// Host-app bridge inside `Agent Speak.app` that manages installing, registering,
/// observing, and switching `AgentSpeakIM.app` via Carbon Text Input Sources (TIS)
/// and `DistributedNotificationCenter`.
@MainActor
public final class InputMethodManager: ObservableObject {
    public static let shared = InputMethodManager()

    @Published public var config: InputMethodConfig
    @Published public private(set) var isBundleInstalled: Bool = false
    @Published public private(set) var isRegisteredWithSystem: Bool = false
    @Published public private(set) var isEnabledInSystem: Bool = false
    @Published public private(set) var activeSystemSourceID: String = ""
    @Published public private(set) var statusMessage: String?

    /// Optional callback invoked whenever the active language changes (e.g., to flash Agent Speak's Notch HUD).
    public var onLanguageSwitched: ((InputLanguageID) -> Void)?

    nonisolated(unsafe) private var distributedObservers: [NSObjectProtocol] = []

    private init() {
        self.config = InputMethodIPC.loadConfig()
        refreshSystemStatus()
        startObservingSystemChanges()
    }

    deinit {
        for observer in distributedObservers {
            DistributedNotificationCenter.default().removeObserver(observer)
        }
    }

    // MARK: - System Status & Registration

    public func refreshSystemStatus() {
        let installedURL = InputMethodIPC.installedIMBundleURL
        isBundleInstalled = FileManager.default.fileExists(atPath: installedURL.path)

        let sources = findAgentSpeakInputSources(includeAllInstalled: true)
        isRegisteredWithSystem = !sources.isEmpty
        isEnabledInSystem = sources.contains { isSourceEnabled($0) }

        if let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
           let idPtr = TISGetInputSourceProperty(current, kTISPropertyInputSourceID) {
            let currentID = Unmanaged<CFString>.fromOpaque(idPtr).takeUnretainedValue() as String
            activeSystemSourceID = currentID

            if let matched = InputLanguageID.allCases.first(where: { $0.inputModeID == currentID }) {
                if config.activeLanguage != matched {
                    config.activeLanguage = matched
                }
            } else if !currentID.hasPrefix(InputMethodIPC.imBundleID) {
                if config.activeLanguage != .english {
                    config.activeLanguage = .english
                }
            }
        }
    }

    /// Copies the bundled `AgentSpeakIM.app` into `~/Library/Input Methods/`,
    /// registers it via `TISRegisterInputSource`, and enables it via `TISEnableInputSource`.
    @discardableResult
    public func installAndRegister() -> Bool {
        let fm = FileManager.default
        let destinationURL = InputMethodIPC.installedIMBundleURL

        if let bundledURL = locateBundledInputMethod() {
            do {
                try fm.createDirectory(
                    at: InputMethodIPC.userInputMethodsDirectory,
                    withIntermediateDirectories: true
                )
                if fm.fileExists(atPath: destinationURL.path) {
                    try fm.removeItem(at: destinationURL)
                }
                try fm.copyItem(at: bundledURL, to: destinationURL)
            } catch {
                statusMessage = "Could not copy AgentSpeakIM.app: \(error.localizedDescription)"
                return false
            }
        } else if !fm.fileExists(atPath: destinationURL.path) {
            statusMessage = "AgentSpeakIM.app not found. Run scripts/install_im.sh first."
            return false
        }

        let regStatus = TISRegisterInputSource(destinationURL as CFURL)
        if regStatus != noErr {
            statusMessage = "TISRegisterInputSource returned error \(regStatus)."
            refreshSystemStatus()
            return false
        }

        // Enable parent bundle first, then individual modes (Apple TIS requirement)
        let allSources = findAgentSpeakInputSources(includeAllInstalled: true)
        for source in allSources where isParentInputMethod(source) {
            _ = TISEnableInputSource(source)
        }
        for source in allSources where !isParentInputMethod(source) {
            _ = TISEnableInputSource(source)
        }

        refreshSystemStatus()
        statusMessage = isEnabledInSystem
            ? "Agent Speak Keyboard is installed and enabled."
            : "Installed. If not visible immediately, enable it in System Settings → Keyboard → Input Sources."
        return isRegisteredWithSystem
    }

    /// Opens macOS System Settings directly to Keyboard → Input Sources.
    public func openKeyboardInputSourceSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Language Switching (One-Click Menu Bar & Global Shortcut)

    public func selectLanguage(_ language: InputLanguageID) {
        config.activeLanguage = language
        InputMethodIPC.saveConfig(config, notify: true)

        if language == .english {
            if !selectTISSource(withID: language.inputModeID) {
                if !selectTISSource(withID: "com.apple.keylayout.ABC") {
                    _ = selectTISSource(withID: "com.apple.keylayout.US")
                }
            }
        } else {
            if !isEnabledInSystem {
                _ = installAndRegister()
            }
            _ = selectTISSource(withID: language.inputModeID)
        }

        // Do not synchronously call refreshSystemStatus() here: TISSelectInputSource
        // completes asynchronously and will notify via kTISNotifySelectedKeyboardInputSourceChanged.
        onLanguageSwitched?(language)
    }

    /// Cycles to the next enabled language (ideal for binding to a global hotkey).
    public func cycleLanguage() {
        let enabled = config.enabledLanguages.isEmpty ? InputLanguageID.allCases : config.enabledLanguages
        guard !enabled.isEmpty else { return }

        if let idx = enabled.firstIndex(of: config.activeLanguage) {
            let next = enabled[(idx + 1) % enabled.count]
            selectLanguage(next)
        } else if let first = enabled.first {
            selectLanguage(first)
        }
    }

    /// Saves updated settings from `DashboardKeyboardView` and broadcasts to `AgentSpeakIM.app`.
    public func saveConfig() {
        if config.enabledLanguages.isEmpty {
            config.enabledLanguages = [.english]
        }
        if !config.enabledLanguages.contains(config.activeLanguage), let first = config.enabledLanguages.first {
            selectLanguage(first)
            return
        }
        InputMethodIPC.saveConfig(config, notify: true)
    }

    // MARK: - Menu Bar Integration Helper (for AppDelegate.swift)

    public func buildMenuItems() -> [NSMenuItem] {
        var items: [NSMenuItem] = []

        let header = NSMenuItem(title: "Keyboard Input (\(config.switchShortcutDisplay))", action: nil, keyEquivalent: "")
        header.isEnabled = false
        items.append(header)

        let languages = config.enabledLanguages.isEmpty ? InputLanguageID.allCases : config.enabledLanguages
        for lang in languages {
            let item = NSMenuItem(
                title: "\(lang.nativeName)",
                action: #selector(handleMenuSelection(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = lang.rawValue
            item.state = (config.activeLanguage == lang) ? .on : .off
            items.append(item)
        }

        if !isEnabledInSystem {
            let installItem = NSMenuItem(
                title: "Enable Agent Speak Keyboard…",
                action: #selector(handleMenuInstall(_:)),
                keyEquivalent: ""
            )
            installItem.target = self
            items.append(installItem)
        }

        return items
    }

    @objc private func handleMenuSelection(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let lang = InputLanguageID(rawValue: raw) else { return }
        selectLanguage(lang)
    }

    @objc private func handleMenuInstall(_ sender: NSMenuItem) {
        if !installAndRegister() {
            openKeyboardInputSourceSettings()
        }
    }

    // MARK: - Private Carbon TIS Helpers

    private func locateBundledInputMethod() -> URL? {
        let candidates: [URL?] = [
            Bundle.main.bundleURL.appendingPathComponent("Contents/Library/Input Methods/\(InputMethodIPC.imBundleName)"),
            Bundle.main.resourceURL?.appendingPathComponent(InputMethodIPC.imBundleName)
        ]
        for case let url? in candidates {
            if FileManager.default.fileExists(atPath: url.path) {
                return url
            }
        }
        return nil
    }

    private func findAgentSpeakInputSources(includeAllInstalled: Bool) -> [TISInputSource] {
        let filter: CFDictionary = [
            kTISPropertyBundleID as String: InputMethodIPC.imBundleID
        ] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, includeAllInstalled)?.takeRetainedValue() as? [TISInputSource] else {
            return []
        }
        return list
    }

    @discardableResult
    private func selectTISSource(withID sourceID: String) -> Bool {
        let filter: CFDictionary = [
            kTISPropertyInputSourceID as String: sourceID
        ] as CFDictionary
        guard let list = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource],
              let source = list.first else {
            return false
        }
        if !isSourceEnabled(source) {
            _ = TISEnableInputSource(source)
        }
        return TISSelectInputSource(source) == noErr
    }

    private func isSourceEnabled(_ source: TISInputSource) -> Bool {
        guard let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsEnabled) else {
            return false
        }
        let val = Unmanaged<CFBoolean>.fromOpaque(ptr).takeUnretainedValue()
        return CFBooleanGetValue(val)
    }

    private func isParentInputMethod(_ source: TISInputSource) -> Bool {
        guard let ptr = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else {
            return false
        }
        let typeStr = Unmanaged<CFString>.fromOpaque(ptr).takeUnretainedValue() as String
        return typeStr == (kTISTypeKeyboardInputMethodWithoutModes as String)
            || typeStr == (kTISTypeKeyboardInputMethodModeEnabled as String)
    }

    private func startObservingSystemChanges() {
        let center = DistributedNotificationCenter.default()

        let tisObserver = center.addObserver(
            forName: NSNotification.Name(rawValue: kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshSystemStatus()
            }
        }

        let langObserver = center.addObserver(
            forName: InputMethodIPC.languageChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshSystemStatus()
            }
        }

        distributedObservers = [tisObserver, langObserver]
    }
}
