import Foundation

/// 100% Native Swift implementation of the Avro Phonetic Bengali transliteration engine.
/// Conforms to `InputLanguageEngine` so it plugs cleanly into `InputEngineRegistry`.
public final class AvroPhoneticEngine: InputLanguageEngine {
    public let languageID: InputLanguageID = .bengaliAvro
    public private(set) var state: InputCompositionState = .empty

    private let dictionary: AvroDictionary
    private var config: InputMethodConfig = .default
    private var rawBuffer: String = ""
    private var selectedIndex: Int = 0

    public init(dictionary: AvroDictionary = .shared) {
        self.dictionary = dictionary
    }

    public func applyConfig(_ config: InputMethodConfig) {
        self.config = config
        if !rawBuffer.isEmpty {
            rebuildState()
        }
    }

    // MARK: - Static Pure Transliteration API

    /// Transliterates an arbitrary Latin string into Bengali using official OmicronLab Avro Phonetic rules.
    public static func transliterate(_ input: String, convertNumbers: Bool = true) -> String {
        guard !input.isEmpty else { return "" }

        let fixed = normalizeCase(input)
        let chars = Array(fixed)
        let count = chars.count
        var output = ""
        output.reserveCapacity(count * 2)

        var idx = 0
        while idx < count {
            let ch = chars[idx]

            // Optional Bengali digit conversion
            if convertNumbers, let bnDigit = AvroPhoneticGrammar.bengaliDigits[ch] {
                output.append(bnDigit)
                idx += 1
                continue
            }

            // Greedy longest-match against sorted Avro patterns
            var matched = false
            let maxLen = min(AvroPhoneticGrammar.maxPatternLength, count - idx)

            if maxLen > 0 {
                for pattern in AvroPhoneticGrammar.patterns {
                    let pLen = pattern.find.count
                    if pLen > maxLen { continue }

                    if matchesSlice(chars, at: idx, pattern: pattern.find) {
                        let replacement = evaluatePattern(pattern, in: chars, start: idx, end: idx + pLen)
                        output.append(replacement)
                        idx += pLen
                        matched = true
                        break
                    }
                }
            }

            if !matched {
                output.append(ch)
                idx += 1
            }
        }

        return output
    }

    /// Normalizes case according to Avro Phonetic's case-sensitivity specification (`oiudgjnrstyz`).
    public static func normalizeCase(_ input: String) -> String {
        var result = ""
        result.reserveCapacity(input.count)
        for ch in input {
            let lower = Character(ch.lowercased())
            if AvroPhoneticGrammar.caseSensitive.contains(lower) {
                result.append(ch)
            } else {
                result.append(lower)
            }
        }
        return result
    }

    // MARK: - InputLanguageEngine Conformance

    public func handleCharacter(_ character: Character) -> EngineKeyResult {
        // Commit triggers: whitespace
        if character == " " || character == "\t" || character == "\n" || character == "\r" {
            if rawBuffer.isEmpty {
                return .passThrough
            }
            return commitCurrent(appending: String(character))
        }

        // Digits: when composition is empty and number conversion is enabled, convert immediately
        if rawBuffer.isEmpty, character.isASCII, character.isNumber {
            if config.convertNumbersToBengali, let bnDigit = AvroPhoneticGrammar.bengaliDigits[character] {
                return .commit(text: String(bnDigit), trailingRaw: nil)
            }
            return .passThrough
        }

        // Allow `,` anywhere in buffer so both mid-word `k,,t` and standalone `,,` (explicit hasanta) work
        if character == "," {
            rawBuffer.append(character)
            rebuildState()
            return .updateComposition(state)
        }

        // Punctuation that terminates an active word cleanly
        let boundaryPunctuation: Set<Character> = Set("?!;()[]{}\"'/-+=@#%&*<>\\|")
        if boundaryPunctuation.contains(character) {
            if rawBuffer.isEmpty {
                return .passThrough
            }
            return commitCurrent(appending: String(character))
        }

        // Standard phonetic character (ASCII letters, `.`, `:`, `^`, `$`, `` ` ``, digits inside word)
        if character.isASCII {
            rawBuffer.append(character)
            selectedIndex = 0
            rebuildState()
            return .updateComposition(state)
        }

        return .passThrough
    }

    public func handleBackspace() -> EngineKeyResult {
        guard !rawBuffer.isEmpty else {
            return .passThrough
        }
        rawBuffer.removeLast()
        selectedIndex = 0
        if rawBuffer.isEmpty {
            state = .empty
            return .cancel
        }
        rebuildState()
        return .updateComposition(state)
    }

    public func commitCurrent(appending suffix: String?) -> EngineKeyResult {
        guard !rawBuffer.isEmpty else {
            return .passThrough
        }
        let chosen = state.activeText
        let (cleanRaw, _) = splitTrailingSingleComma(rawBuffer)

        if config.enableDictionary, !chosen.isEmpty, !cleanRaw.isEmpty {
            let (strippedRaw, strippedChosen) = Self.stripEdgePunctuation(raw: cleanRaw, chosen: chosen)
            if !strippedRaw.isEmpty && !strippedChosen.isEmpty {
                dictionary.recordSelection(raw: strippedRaw, chosen: strippedChosen)
            }
        }

        reset()
        let finalText = chosen + (suffix ?? "")
        return .commit(text: finalText, trailingRaw: nil)
    }

    public func moveSelection(by delta: Int) -> InputCompositionState {
        guard !state.candidates.isEmpty else { return state }
        let count = state.candidates.count
        selectedIndex = ((selectedIndex + delta) % count + count) % count
        state = InputCompositionState(
            rawBuffer: state.rawBuffer,
            composedText: state.composedText,
            candidates: state.candidates,
            selectedIndex: selectedIndex
        )
        return state
    }

    public func selectCandidate(at index: Int) -> EngineKeyResult {
        guard !rawBuffer.isEmpty, state.candidates.indices.contains(index) else {
            return .passThrough
        }
        selectedIndex = index
        let chosen = state.candidates[index].text
        let (cleanRaw, _) = splitTrailingSingleComma(rawBuffer)

        if config.enableDictionary, !cleanRaw.isEmpty {
            let (strippedRaw, strippedChosen) = Self.stripEdgePunctuation(raw: cleanRaw, chosen: chosen)
            if !strippedRaw.isEmpty && !strippedChosen.isEmpty {
                dictionary.recordSelection(raw: strippedRaw, chosen: strippedChosen)
            }
        }

        reset()
        return .commit(text: chosen, trailingRaw: nil)
    }

    public func reset() {
        rawBuffer = ""
        selectedIndex = 0
        state = .empty
    }

    private static let edgePunctuation = CharacterSet(charactersIn: ".,।॥!?;:\"'“”‘’()[]{}…")

    private static func stripEdgePunctuation(raw: String, chosen: String) -> (String, String) {
        let cleanRaw = raw.trimmingCharacters(in: edgePunctuation)
        let cleanChosen = chosen.trimmingCharacters(in: edgePunctuation)
        return (cleanRaw, cleanChosen)
    }

    // MARK: - Private Composition & Rule Evaluation

    /// Splits a single trailing comma (e.g., `"valo,"` -> `("valo", ",")`) while leaving
    /// Avro's explicit hasanta `,,` untouched (e.g., `"k,,"` -> `("k,,", "")`).
    private func splitTrailingSingleComma(_ input: String) -> (core: String, trailingComma: String) {
        if input.hasSuffix(",") && !input.hasSuffix(",,") {
            return (String(input.dropLast()), ",")
        }
        return (input, "")
    }

    private func rebuildState() {
        let (coreRaw, trailingComma) = splitTrailingSingleComma(rawBuffer)
        let phoneticCore = Self.transliterate(coreRaw, convertNumbers: config.convertNumbersToBengali)
        let phoneticFull = phoneticCore + trailingComma

        let candidates: [CandidateItem]
        if config.avroTypingMode == .purePhonetic || !config.enableDictionary || coreRaw.isEmpty {
            candidates = [CandidateItem(text: phoneticFull, source: .phonetic, annotation: nil)]
        } else {
            let baseCandidates = dictionary.candidates(
                forRaw: coreRaw,
                phoneticText: phoneticCore,
                mode: config.avroTypingMode,
                enableAutocorrect: config.enableAutocorrect,
                limit: max(1, config.maxCandidates)
            )
            candidates = trailingComma.isEmpty
                ? baseCandidates
                : baseCandidates.map { CandidateItem(text: $0.text + trailingComma, source: $0.source, annotation: $0.annotation) }
        }

        selectedIndex = min(selectedIndex, max(0, candidates.count - 1))
        state = InputCompositionState(
            rawBuffer: rawBuffer,
            composedText: phoneticFull,
            candidates: candidates,
            selectedIndex: selectedIndex
        )
    }

    private static func matchesSlice(_ chars: [Character], at start: Int, pattern: String) -> Bool {
        var idx = start
        for pChar in pattern {
            if chars[idx] != pChar { return false }
            idx += 1
        }
        return true
    }

    private static func evaluatePattern(
        _ pattern: AvroPattern,
        in chars: [Character],
        start: Int,
        end: Int
    ) -> String {
        for rule in pattern.rules {
            if ruleMatches(rule, in: chars, start: start, end: end) {
                return rule.replace
            }
        }
        return pattern.replace
    }

    private static func ruleMatches(
        _ rule: AvroRule,
        in chars: [Character],
        start: Int,
        end: Int
    ) -> Bool {
        for condition in rule.matches {
            if !matchCondition(condition, in: chars, start: start, end: end) {
                return false
            }
        }
        return true
    }

    private static func matchCondition(
        _ condition: AvroRuleMatch,
        in chars: [Character],
        start: Int,
        end: Int
    ) -> Bool {
        switch condition.position {
        case .prefix:
            return matchPrefix(condition.scope, in: chars, start: start)
        case .suffix:
            return matchSuffix(condition.scope, in: chars, end: end)
        }
    }

    private static func matchPrefix(_ scope: AvroRuleScope, in chars: [Character], start: Int) -> Bool {
        let prevChar: Character? = start > 0 ? chars[start - 1] : nil
        switch scope {
        case .vowel:
            return prevChar.map { isVowel($0) } ?? false
        case .notVowel:
            return prevChar.map { !isVowel($0) } ?? true
        case .consonant:
            return prevChar.map { isConsonant($0) } ?? false
        case .notConsonant:
            return prevChar.map { !isConsonant($0) } ?? true
        case .punctuation:
            return prevChar.map { isPunctuation($0) } ?? true
        case .notPunctuation:
            return prevChar.map { !isPunctuation($0) } ?? false
        case .exact(let target):
            let tChars = Array(target)
            guard start >= tChars.count else { return false }
            let sliceStart = start - tChars.count
            for i in 0..<tChars.count where chars[sliceStart + i] != tChars[i] {
                return false
            }
            return true
        case .notExact(let target):
            return !matchPrefix(.exact(target), in: chars, start: start)
        }
    }

    private static func matchSuffix(_ scope: AvroRuleScope, in chars: [Character], end: Int) -> Bool {
        let nextChar: Character? = end < chars.count ? chars[end] : nil
        switch scope {
        case .vowel:
            return nextChar.map { isVowel($0) } ?? false
        case .notVowel:
            return nextChar.map { !isVowel($0) } ?? true
        case .consonant:
            return nextChar.map { isConsonant($0) } ?? false
        case .notConsonant:
            return nextChar.map { !isConsonant($0) } ?? true
        case .punctuation:
            return nextChar.map { isPunctuation($0) } ?? true
        case .notPunctuation:
            return nextChar.map { !isPunctuation($0) } ?? false
        case .exact(let target):
            let tChars = Array(target)
            guard end + tChars.count <= chars.count else { return false }
            for i in 0..<tChars.count where chars[end + i] != tChars[i] {
                return false
            }
            return true
        case .notExact(let target):
            return !matchSuffix(.exact(target), in: chars, end: end)
        }
    }

    private static func isVowel(_ ch: Character) -> Bool {
        AvroPhoneticGrammar.vowels.contains(ch)
    }

    private static func isConsonant(_ ch: Character) -> Bool {
        AvroPhoneticGrammar.consonants.contains(ch)
    }

    private static func isPunctuation(_ ch: Character) -> Bool {
        !isVowel(ch) && !isConsonant(ch)
    }
}
