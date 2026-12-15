import Foundation

/// Controls where the floating suggestion box appears on screen.
public enum CandidatePositionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case followCursor = "follow_cursor"
    case lockedPosition = "locked_position"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .followCursor: return "Near Cursor (~0.5 in offset)"
        case .lockedPosition: return "Lock Last Position (Draggable)"
        }
    }
}

/// Shared configuration persisted to `~/.agentspeak/input_method.json` and synchronized
/// between `Agent Speak.app` and `AgentSpeakIM.app` via `DistributedNotificationCenter`.
///
/// Using `~/.agentspeak/` + Distributed Notifications avoids requiring paid Apple Developer
/// App Group entitlements, keeping compatibility with ad-hoc `swiftc` builds.
public struct InputMethodConfig: Codable, Equatable, Sendable {
    public var enabledLanguages: [InputLanguageID]
    public var activeLanguage: InputLanguageID

    // MARK: - Language Switch Shortcut
    /// Carbon/AppKit virtual key code (default: 11 = 'B' key).
    public var switchShortcutKeyCode: UInt16
    /// Raw `NSEvent.ModifierFlags` mask (default: Control + Shift).
    public var switchShortcutModifiers: UInt
    /// Human-readable display label (e.g., "⌃⇧B").
    public var switchShortcutDisplay: String

    // MARK: - Avro Phonetic Options
    public var avroTypingMode: PhoneticTypingMode
    public var showCandidateWindow: Bool
    public var showPhoneticPreview: Bool
    public var enableDictionary: Bool
    public var enableAutocorrect: Bool
    public var convertNumbersToBengali: Bool
    public var autoCommitOnSpace: Bool
    public var candidateFontSize: Double
    public var maxCandidates: Int
    public var candidatePositionMode: CandidatePositionMode
    public var lockedPanelX: Double?
    public var lockedPanelY: Double?

    public static let `default` = InputMethodConfig(
        enabledLanguages: [.english, .bengaliAvro],
        activeLanguage: .english,
        switchShortcutKeyCode: 11, // 'B'
        switchShortcutModifiers: (1 << 18) | (1 << 17), // .control | .shift
        switchShortcutDisplay: "⌃⇧B",
        avroTypingMode: .phoneticFirst,
        showCandidateWindow: true,
        showPhoneticPreview: true,
        enableDictionary: true,
        enableAutocorrect: true,
        convertNumbersToBengali: true,
        autoCommitOnSpace: true,
        candidateFontSize: 15.0,
        maxCandidates: 7,
        candidatePositionMode: .followCursor,
        lockedPanelX: nil,
        lockedPanelY: nil
    )

    public init(
        enabledLanguages: [InputLanguageID],
        activeLanguage: InputLanguageID,
        switchShortcutKeyCode: UInt16,
        switchShortcutModifiers: UInt,
        switchShortcutDisplay: String,
        avroTypingMode: PhoneticTypingMode,
        showCandidateWindow: Bool,
        showPhoneticPreview: Bool,
        enableDictionary: Bool,
        enableAutocorrect: Bool,
        convertNumbersToBengali: Bool,
        autoCommitOnSpace: Bool,
        candidateFontSize: Double,
        maxCandidates: Int,
        candidatePositionMode: CandidatePositionMode = .followCursor,
        lockedPanelX: Double? = nil,
        lockedPanelY: Double? = nil
    ) {
        self.enabledLanguages = enabledLanguages
        self.activeLanguage = activeLanguage
        self.switchShortcutKeyCode = switchShortcutKeyCode
        self.switchShortcutModifiers = switchShortcutModifiers
        self.switchShortcutDisplay = switchShortcutDisplay
        self.avroTypingMode = avroTypingMode
        self.showCandidateWindow = showCandidateWindow
        self.showPhoneticPreview = showPhoneticPreview
        self.enableDictionary = enableDictionary
        self.enableAutocorrect = enableAutocorrect
        self.convertNumbersToBengali = convertNumbersToBengali
        self.autoCommitOnSpace = autoCommitOnSpace
        self.candidateFontSize = candidateFontSize
        self.maxCandidates = maxCandidates
        self.candidatePositionMode = candidatePositionMode
        self.lockedPanelX = lockedPanelX
        self.lockedPanelY = lockedPanelY
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.default
        enabledLanguages = try c.decodeIfPresent([InputLanguageID].self, forKey: .enabledLanguages) ?? d.enabledLanguages
        activeLanguage = try c.decodeIfPresent(InputLanguageID.self, forKey: .activeLanguage) ?? d.activeLanguage
        switchShortcutKeyCode = try c.decodeIfPresent(UInt16.self, forKey: .switchShortcutKeyCode) ?? d.switchShortcutKeyCode
        switchShortcutModifiers = try c.decodeIfPresent(UInt.self, forKey: .switchShortcutModifiers) ?? d.switchShortcutModifiers
        switchShortcutDisplay = try c.decodeIfPresent(String.self, forKey: .switchShortcutDisplay) ?? d.switchShortcutDisplay
        avroTypingMode = try c.decodeIfPresent(PhoneticTypingMode.self, forKey: .avroTypingMode) ?? d.avroTypingMode
        showCandidateWindow = try c.decodeIfPresent(Bool.self, forKey: .showCandidateWindow) ?? d.showCandidateWindow
        showPhoneticPreview = try c.decodeIfPresent(Bool.self, forKey: .showPhoneticPreview) ?? d.showPhoneticPreview
        enableDictionary = try c.decodeIfPresent(Bool.self, forKey: .enableDictionary) ?? d.enableDictionary
        enableAutocorrect = try c.decodeIfPresent(Bool.self, forKey: .enableAutocorrect) ?? d.enableAutocorrect
        convertNumbersToBengali = try c.decodeIfPresent(Bool.self, forKey: .convertNumbersToBengali) ?? d.convertNumbersToBengali
        autoCommitOnSpace = try c.decodeIfPresent(Bool.self, forKey: .autoCommitOnSpace) ?? d.autoCommitOnSpace
        candidateFontSize = try c.decodeIfPresent(Double.self, forKey: .candidateFontSize) ?? d.candidateFontSize
        maxCandidates = try c.decodeIfPresent(Int.self, forKey: .maxCandidates) ?? d.maxCandidates
        candidatePositionMode = try c.decodeIfPresent(CandidatePositionMode.self, forKey: .candidatePositionMode) ?? d.candidatePositionMode
        lockedPanelX = try c.decodeIfPresent(Double.self, forKey: .lockedPanelX)
        lockedPanelY = try c.decodeIfPresent(Double.self, forKey: .lockedPanelY)
    }
}

/// Constants and persistence helpers shared by both `Agent Speak.app` and `AgentSpeakIM.app`.
public enum InputMethodIPC {
    public static let imBundleID = "com.agentspeak.inputmethod.AgentSpeakIM"
    public static let imConnectionName = "com.agentspeak.inputmethod.AgentSpeakIM_Connection"
    public static let imBundleName = "AgentSpeakIM.app"

    public static let configChangedNotification = Notification.Name("com.agentspeak.inputmethod.configChanged")
    public static let languageChangedNotification = Notification.Name("com.agentspeak.inputmethod.languageChanged")
    public static let clearUserHistoryNotification = Notification.Name("com.agentspeak.inputmethod.clearUserHistory")
    public static let customPhrasesChangedNotification = Notification.Name("com.agentspeak.inputmethod.customPhrasesChanged")

    public static var configDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".agentspeak", isDirectory: true)
    }

    public static var configFileURL: URL {
        configDirectory.appendingPathComponent("input_method.json")
    }

    public static var dictionariesDirectory: URL {
        configDirectory.appendingPathComponent("dictionaries", isDirectory: true)
    }

    public static var userInputMethodsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Input Methods", isDirectory: true)
    }

    public static var installedIMBundleURL: URL {
        userInputMethodsDirectory.appendingPathComponent(imBundleName, isDirectory: true)
    }

    public static func loadConfig() -> InputMethodConfig {
        guard let data = try? Data(contentsOf: configFileURL),
              let decoded = try? JSONDecoder().decode(InputMethodConfig.self, from: data) else {
            return .default
        }
        return decoded
    }

    @discardableResult
    public static func saveConfig(_ config: InputMethodConfig, notify: Bool = true) -> Bool {
        do {
            try FileManager.default.createDirectory(at: configDirectory, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(config)
            try data.write(to: configFileURL, options: .atomic)

            if notify {
                DistributedNotificationCenter.default().postNotificationName(
                    configChangedNotification,
                    object: config.activeLanguage.rawValue,
                    userInfo: nil,
                    deliverImmediately: true
                )
            }
            return true
        } catch {
            NSLog("AgentSpeakIM: Failed to save config: %@", error.localizedDescription)
            return false
        }
    }

    public static func postLanguageChanged(_ language: InputLanguageID) {
        DistributedNotificationCenter.default().postNotificationName(
            languageChangedNotification,
            object: language.rawValue,
            userInfo: nil,
            deliverImmediately: true
        )
    }
}
