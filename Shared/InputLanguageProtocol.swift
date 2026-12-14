import Foundation

/// Identifies a supported input language/layout in Agent Speak's Input Method.
/// Add new cases here and register an `InputLanguageEngine` in `InputEngineRegistry`
/// to extend Agent Speak with additional languages.
public enum InputLanguageID: String, Codable, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case bengaliAvro = "bn-avro"

    public var id: String { rawValue }

    /// The `TISInputSourceID` registered in `AgentSpeakIM.app/Contents/Info.plist`.
    public var inputModeID: String {
        switch self {
        case .english:
            return "com.agentspeak.inputmethod.AgentSpeakIM.english"
        case .bengaliAvro:
            return "com.agentspeak.inputmethod.AgentSpeakIM.avro"
        }
    }

    public var displayName: String {
        switch self {
        case .english: return "English (ABC)"
        case .bengaliAvro: return "Bengali — Avro Phonetic"
        }
    }

    public var shortBadge: String {
        switch self {
        case .english: return "EN"
        case .bengaliAvro: return "অ"
        }
    }

    public var nativeName: String {
        switch self {
        case .english: return "English"
        case .bengaliAvro: return "বাংলা (অভ্র)"
        }
    }

    public var isPassthrough: Bool {
        self == .english
    }
}

/// Typing behavior for phonetic engines that offer dictionary suggestions.
public enum PhoneticTypingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Exact phonetic transliteration is Candidate #1; dictionary words appear below.
    case phoneticFirst = "phonetic_first"
    /// Dictionary / autocorrect best match is Candidate #1 on Space/Enter.
    case smartAutocorrect = "smart_autocorrect"
    /// Pure phonetic transliteration without dictionary or autocorrect popup.
    case purePhonetic = "pure_phonetic"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .phoneticFirst: return "Phonetic-First (Avro Classic)"
        case .smartAutocorrect: return "Smart Autocorrect"
        case .purePhonetic: return "Pure Phonetic (No Popup)"
        }
    }

    public var subtitle: String {
        switch self {
        case .phoneticFirst:
            return "Commits exact phonetic spelling by default; dictionary suggestions are one arrow key away."
        case .smartAutocorrect:
            return "Automatically selects the best dictionary or autocorrect match when you press Space."
        case .purePhonetic:
            return "Direct real-time phonetic transliteration with no candidate popup."
        }
    }
}

/// A single candidate suggestion displayed in the candidate window.
public struct CandidateItem: Equatable, Identifiable, Sendable {
    public enum Source: String, Sendable {
        case phonetic
        case autocorrect
        case dictionary
        case userHistory
    }

    public let id: String
    public let text: String
    public let source: Source
    public let annotation: String?

    public init(text: String, source: Source, annotation: String? = nil) {
        self.id = "\(source.rawValue):\(text)"
        self.text = text
        self.source = source
        self.annotation = annotation
    }
}

/// Snapshot of the active composition buffer returned by an `InputLanguageEngine`.
public struct InputCompositionState: Equatable, Sendable {
    /// The raw ASCII/Latin keystrokes currently being composed (e.g., "ami").
    public let rawBuffer: String
    /// The active transliterated/composed preview text (e.g., "আমি").
    public let composedText: String
    /// Ranked candidate list for the candidate HUD.
    public let candidates: [CandidateItem]
    /// Index of the currently highlighted candidate.
    public let selectedIndex: Int

    public var isEmpty: Bool { rawBuffer.isEmpty }

    public var activeText: String {
        guard !candidates.isEmpty, candidates.indices.contains(selectedIndex) else {
            return composedText
        }
        return candidates[selectedIndex].text
    }

    public static let empty = InputCompositionState(
        rawBuffer: "",
        composedText: "",
        candidates: [],
        selectedIndex: 0
    )

    public init(
        rawBuffer: String,
        composedText: String,
        candidates: [CandidateItem],
        selectedIndex: Int = 0
    ) {
        self.rawBuffer = rawBuffer
        self.composedText = composedText
        self.candidates = candidates
        self.selectedIndex = candidates.isEmpty ? 0 : max(0, min(selectedIndex, candidates.count - 1))
    }
}

/// Result of feeding a keystroke or editing command into an `InputLanguageEngine`.
public enum EngineKeyResult: Equatable, Sendable {
    /// The engine did not consume the key; pass it through to the client app.
    case passThrough
    /// Update marked (preedit) text and candidate window with the new state.
    case updateComposition(InputCompositionState)
    /// Commit `text` to the client app and clear (or replace) the composition buffer.
    case commit(text: String, trailingRaw: String? = nil)
    /// Clear the composition buffer without inserting anything.
    case cancel
}

/// Modular protocol implemented by every language/layout engine in Agent Speak IM.
public protocol InputLanguageEngine: AnyObject {
    var languageID: InputLanguageID { get }
    var state: InputCompositionState { get }

    /// Reload engine options from shared config (e.g., Avro toggles).
    func applyConfig(_ config: InputMethodConfig)

    /// Handle a printable character typed by the user.
    func handleCharacter(_ character: Character) -> EngineKeyResult

    /// Handle Backspace during active composition.
    func handleBackspace() -> EngineKeyResult

    /// Commit the currently selected candidate, optionally appending a trigger string (e.g., " ").
    func commitCurrent(appending suffix: String?) -> EngineKeyResult

    /// Move selection up/down in the candidate list.
    func moveSelection(by delta: Int) -> InputCompositionState

    /// Select and commit a specific candidate index (e.g., via number key 1–9 or mouse click).
    func selectCandidate(at index: Int) -> EngineKeyResult

    /// Reset internal buffer without committing.
    func reset()
}
