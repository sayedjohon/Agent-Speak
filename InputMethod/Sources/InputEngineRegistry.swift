import Foundation

/// Passthrough engine for English (ABC) mode so all characters flow directly to the client app.
public final class EnglishPassthroughEngine: InputLanguageEngine {
    public let languageID: InputLanguageID = .english
    public private(set) var state: InputCompositionState = .empty

    public init() {}

    public func applyConfig(_ config: InputMethodConfig) {}

    public func handleCharacter(_ character: Character) -> EngineKeyResult {
        .passThrough
    }

    public func handleBackspace() -> EngineKeyResult {
        .passThrough
    }

    public func commitCurrent(appending suffix: String?) -> EngineKeyResult {
        .passThrough
    }

    public func moveSelection(by delta: Int) -> InputCompositionState {
        .empty
    }

    public func selectCandidate(at index: Int) -> EngineKeyResult {
        .passThrough
    }

    public func reset() {
        state = .empty
    }
}

/// Central factory and registry for all language engines supported by Agent Speak IM.
public final class InputEngineRegistry: @unchecked Sendable {
    public typealias EngineFactory = @Sendable (InputMethodConfig) -> InputLanguageEngine

    private var factories: [InputLanguageID: EngineFactory] = [:]
    private let lock = NSLock()

    public static let shared = InputEngineRegistry()

    public init() {
        register(.english) { _ in
            EnglishPassthroughEngine()
        }
        register(.bengaliAvro) { config in
            let engine = AvroPhoneticEngine(dictionary: AvroDictionary.shared)
            engine.applyConfig(config)
            return engine
        }
    }

    public func register(_ id: InputLanguageID, factory: @escaping EngineFactory) {
        lock.lock()
        factories[id] = factory
        lock.unlock()
    }

    public func makeEngine(for id: InputLanguageID, config: InputMethodConfig) -> InputLanguageEngine {
        lock.lock()
        let factory = factories[id]
        lock.unlock()

        if let factory = factory {
            return factory(config)
        }
        return EnglishPassthroughEngine()
    }

    public func languageID(forInputMode modeID: String) -> InputLanguageID {
        for lang in InputLanguageID.allCases where lang.inputModeID == modeID {
            return lang
        }
        return .bengaliAvro
    }
}
