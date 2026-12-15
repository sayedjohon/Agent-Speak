import Foundation

/// Full-scale phonetic-aware Bengali dictionary, autocorrect table, suffix engine, and user frequency store.
///
/// Architecture:
/// 1. Instant 0ms startup with built-in high-frequency core entries.
/// 2. Background loading of bundled resources from `Contents/Resources/Dictionaries/`:
///    - `avro_lexicon.tsv` (159,500+ Bengali words indexed by sorted phonetic skeletons for O(1) exact & O(log N) prefix search)
///    - `avro_autocorrect.json` (2,070+ Avro & modern tech/Bangladesh autocorrect entries)
///    - `avro_suffix.json` (737 official Avro Bengali grammatical suffixes)
/// 3. Optional user overrides & learned rankings in `~/.agentspeak/dictionaries/`:
///    - `avro_dict.json` (`{ "rawKey": ["word1", "word2"] }`)
///    - `avro_autocorrect.json` (`{ "rawKey": "replacement" }`)
///    - `avro_user_history.json` (auto-managed learned rankings)
public final class AvroDictionary: @unchecked Sendable {
    public static let shared = AvroDictionary()

    private var autocorrectMap: [String: String] = [:]
    private var phoneticMap: [String: [String]] = [:]
    private var lexiconMap: [String: [String]] = [:]
    private var sortedSkeletons: [String] = []
    private var suffixMap: [String: String] = [:]
    private var maxSuffixLength: Int = 0
    private var userHistory: [String: [String: Int]] = [:]
    private var customPhrases: [String: String] = [:]

    private let lock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.agentspeak.avro.io", qos: .userInitiated)

    public init(loadBundledAsync: Bool = true) {
        loadBuiltInEntries()
        loadUserOverridesAndHistory()
        DistributedNotificationCenter.default().addObserver(
            forName: InputMethodIPC.clearUserHistoryNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.clearUserHistory(broadcast: false)
        }
        DistributedNotificationCenter.default().addObserver(
            forName: InputMethodIPC.customPhrasesChangedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.reloadCustomPhrases()
        }
        if loadBundledAsync {
            if let bundledDir = Self.defaultBundledDictionariesDirectory() {
                ioQueue.async { [weak self] in
                    self?.loadBundledResources(from: bundledDir)
                }
            }
        }
    }

    /// Synchronously loads `avro_lexicon.tsv`, `avro_autocorrect.json`, and `avro_suffix.json`
    /// from the given directory. Safe to call from background threads or CLI tests.
    public func loadBundledResources(from directory: URL) {
        var loadedAutocorrect: [String: String] = [:]
        var loadedSuffix: [String: String] = [:]
        var loadedLexicon: [String: [String]] = [:]
        var loadedKeys: [String] = []

        // 1. Bundled autocorrect (2,070+ entries)
        let acURL = directory.appendingPathComponent("avro_autocorrect.json")
        if let data = try? Data(contentsOf: acURL),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            loadedAutocorrect = decoded
        }

        // 2. Bundled grammatical suffixes (737 entries)
        let sufURL = directory.appendingPathComponent("avro_suffix.json")
        if let data = try? Data(contentsOf: sufURL),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            loadedSuffix = decoded
        }

        // 3. Bundled 159,500+ word phonetic-skeleton lexicon (already sorted by skeleton)
        let lexURL = directory.appendingPathComponent("avro_lexicon.tsv")
        if let content = try? String(contentsOf: lexURL, encoding: .utf8) {
            loadedLexicon.reserveCapacity(150_000)
            loadedKeys.reserveCapacity(150_000)
            content.enumerateLines { line, _ in
                guard let tabIdx = line.firstIndex(of: "\t") else { return }
                let sk = String(line[..<tabIdx])
                let wordsPart = line[line.index(after: tabIdx)...]
                guard !sk.isEmpty, !wordsPart.isEmpty else { return }
                let words = wordsPart.split(separator: "|").map(String.init)
                loadedLexicon[sk] = words
                loadedKeys.append(sk)
            }
        }

        lock.lock()
        // Merge bundled autocorrect without clobbering user overrides already in autocorrectMap
        for (k, v) in loadedAutocorrect where autocorrectMap[k] == nil {
            autocorrectMap[k] = v
        }
        if !loadedSuffix.isEmpty {
            suffixMap = loadedSuffix
            maxSuffixLength = loadedSuffix.keys.map(\.count).max() ?? 0
        }
        if !loadedLexicon.isEmpty {
            lexiconMap = loadedLexicon
            sortedSkeletons = loadedKeys
        }
        lock.unlock()
    }

    /// Returns total loaded Bengali words across the full phonetic lexicon (for diagnostics/UI).
    public var lexiconBucketCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return sortedSkeletons.count
    }

    /// Generates ranked candidate items for the given raw Latin input and exact phonetic output.
    /// Preserves intentional Avro uppercase (e.g., `kI`, `poRa`, `Shob`) so dictionary entries
    /// never clobber explicit case-sensitive typing.
    public func candidates(
        forRaw raw: String,
        phoneticText: String,
        mode: PhoneticTypingMode,
        enableAutocorrect: Bool,
        limit: Int = 7
    ) -> [CandidateItem] {
        lock.lock()
        defer { lock.unlock() }

        let key = raw.lowercased()
        let hasExplicitAvroCase = raw != key
        var seen = Set<String>()
        var result: [CandidateItem] = []
        var learnedEnglish: [String] = []

        func appendUnique(_ text: String, source: CandidateItem.Source, annotation: String? = nil) {
            guard !text.isEmpty, !seen.contains(text) else { return }
            seen.insert(text)
            result.append(CandidateItem(text: text, source: source, annotation: annotation))
        }

        func isEnglishWord(_ text: String) -> Bool {
            !text.isEmpty && text.unicodeScalars.allSatisfy { $0.isASCII }
        }

        // 1. Autocorrect lookup (exact-case first; lowercase fallback only without explicit Avro caps)
        let autocorrectHit: String? = {
            guard enableAutocorrect else { return nil }
            if let exact = autocorrectMap[raw] { return exact }
            if !hasExplicitAvroCase, let lower = autocorrectMap[key] { return lower }
            return nil
        }()

        // Per OmicronLab PDF Page 13: Autocorrect ranks #1 when enabled, followed by Classic Phonetic
        if let corrected = autocorrectHit {
            appendUnique(corrected, source: .autocorrect, annotation: "auto")
        }

        if mode == .phoneticFirst {
            appendUnique(phoneticText, source: .phonetic)
        }

        // 2. Custom user phrases / snippets (matches Roman trigger OR Bengali phonetic output, exact & prefix)
        if key.count >= 2 || phoneticText.count >= 2 {
            let exactPhrase = customPhrases[raw] ?? customPhrases[key] ?? customPhrases[phoneticText]
            if let phrase = exactPhrase {
                appendUnique(phrase, source: .userHistory, annotation: "phrase")
            }
            let prefixPhrases = customPhrases
                .filter { trig, _ in
                    let matchesRoman = key.count >= 2 && (trig.hasPrefix(key) || trig.hasPrefix(raw)) && trig != key && trig != raw
                    let matchesBengali = phoneticText.count >= 2 && trig.hasPrefix(phoneticText) && trig != phoneticText
                    return matchesRoman || matchesBengali
                }
                .sorted { $0.key.count < $1.key.count }
            for (_, phrase) in prefixPhrases {
                appendUnique(phrase, source: .userHistory, annotation: "phrase")
                if result.count >= limit { break }
            }
        }

        // 2a. Learned user history for this exact raw key (Bengali on top; English deferred to lower area)
        if let learned = userHistory[raw] ?? (hasExplicitAvroCase ? nil : userHistory[key]) {
            let sortedLearned = learned.sorted { $0.value > $1.value }.map(\.key)
            for word in sortedLearned {
                if isEnglishWord(word) {
                    if !learnedEnglish.contains(word) { learnedEnglish.append(word) }
                } else {
                    appendUnique(word, source: .userHistory, annotation: "★")
                }
            }
        }

        // 2b. Prefix completions from learned user history (Bengali on top; English deferred to lower area)
        if key.count >= 2 && result.count < limit {
            let prefixEntries: [(word: String, count: Int, keyLen: Int)] = userHistory.flatMap { histKey, counts -> [(word: String, count: Int, keyLen: Int)] in
                let matchesPrefix = histKey.hasPrefix(raw) || (!hasExplicitAvroCase && histKey.lowercased().hasPrefix(key))
                guard matchesPrefix, histKey != raw, histKey != key else { return [] }
                return counts.map { (word: $0.key, count: $0.value, keyLen: histKey.count) }
            }

            let sortedPrefixes = prefixEntries.sorted {
                if $0.count != $1.count { return $0.count > $1.count }
                return $0.keyLen < $1.keyLen
            }
            for entry in sortedPrefixes {
                if isEnglishWord(entry.word) {
                    if !learnedEnglish.contains(entry.word) { learnedEnglish.append(entry.word) }
                } else {
                    appendUnique(entry.word, source: .userHistory, annotation: "★")
                    if result.count >= limit { break }
                }
            }
        }

        // 3. Curated exact phonetic dictionary matches
        if let exactWords = phoneticMap[raw] ?? (hasExplicitAvroCase ? nil : phoneticMap[key]) {
            for word in exactWords {
                appendUnique(word, source: .dictionary)
            }
        }

        // 4. Full 159,500+ word phonetic-skeleton O(1) lookup, ranked by similarity to phoneticText
        let skeleton = Self.latinToSkeleton(raw)
        if !hasExplicitAvroCase, !skeleton.isEmpty, let bucket = lexiconMap[skeleton] {
            let ranked = Self.rankByEditDistance(bucket, target: phoneticText)
            for word in ranked {
                appendUnique(word, source: .dictionary)
                if result.count >= limit { break }
            }
        }

        // 5. Compound root + grammatical suffix resolution (e.g., `computerer`, `bangladesher`, `manushgulo`)
        if !hasExplicitAvroCase && key.count >= 4 && result.count < limit {
            for compound in resolveWithSuffix(rawLower: key) {
                appendUnique(compound, source: .dictionary)
                if result.count >= limit { break }
            }
        }

        // 6. Fast O(log N) binary-search prefix completions on sorted skeletons
        if !hasExplicitAvroCase && skeleton.count >= 3 && result.count < limit && !sortedSkeletons.isEmpty {
            let startIdx = lowerBound(for: skeleton)
            var idx = startIdx
            var scanned = 0
            while idx < sortedSkeletons.count && scanned < 24 && result.count < limit {
                let candidateKey = sortedSkeletons[idx]
                if !candidateKey.hasPrefix(skeleton) { break }
                if candidateKey != skeleton, let words = lexiconMap[candidateKey] {
                    for word in words {
                        appendUnique(word, source: .dictionary)
                        if result.count >= limit { break }
                    }
                }
                idx += 1
                scanned += 1
            }
        }

        // 7. Curated prefix fallback (covers short 2-char prefixes & instant startup before async load)
        if !hasExplicitAvroCase && key.count >= 2 && result.count < limit {
            let prefixMatches = phoneticMap
                .filter { $0.key.hasPrefix(key) && $0.key != key }
                .sorted { $0.key.count < $1.key.count }
            for (_, words) in prefixMatches {
                for word in words {
                    appendUnique(word, source: .dictionary)
                    if result.count >= limit { break }
                }
                if result.count >= limit { break }
            }
        }

        // In smartAutocorrect mode, always include exact phonetic output as fallback
        if mode == .smartAutocorrect {
            appendUnique(phoneticText, source: .phonetic)
        }

        // 8. Reserve bottom slots for learned English words + the current raw English word as the very last item
        let showRawEnglish = !raw.isEmpty && raw != phoneticText && !seen.contains(raw)
        let extraEnglish = learnedEnglish.filter { $0 != raw && !seen.contains($0) }.prefix(2)
        let reservedTailCount = extraEnglish.count + (showRawEnglish ? 1 : 0)
        let bengaliCap = max(1, limit - reservedTailCount)

        var finalResult = Array(result.prefix(bengaliCap))
        for eng in extraEnglish {
            finalResult.append(CandidateItem(text: eng, source: .userHistory, annotation: "en ★"))
        }
        if showRawEnglish {
            finalResult.append(CandidateItem(text: raw, source: .phonetic, annotation: "en"))
        }

        return finalResult
    }

    private static let edgePunctuation = CharacterSet(charactersIn: ".,।॥!?;:\"'“”‘’()[]{}…")

    /// Records a user's candidate choice to boost future suggestions.
    public func recordSelection(raw: String, chosen: String) {
        let cleanRaw = raw.trimmingCharacters(in: Self.edgePunctuation)
        let cleanChosen = chosen.trimmingCharacters(in: Self.edgePunctuation)
        guard cleanRaw.count >= 2, !cleanChosen.isEmpty else { return }

        lock.lock()
        var counts = userHistory[cleanRaw] ?? [:]
        counts[cleanChosen, default: 0] += 1
        userHistory[cleanRaw] = counts
        let snapshot = userHistory
        lock.unlock()

        saveUserHistoryAsync(snapshot)
    }

    /// Number of distinct phonetic keys saved in the user's personal learned dictionary.
    public var learnedWordCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return userHistory.count
    }

    /// Clears all learned personal words from memory and disk.
    public func clearUserHistory(broadcast: Bool = true) {
        lock.lock()
        userHistory.removeAll()
        lock.unlock()

        ioQueue.async {
            let historyURL = InputMethodIPC.dictionariesDirectory.appendingPathComponent("avro_user_history.json")
            try? FileManager.default.removeItem(at: historyURL)
        }

        if broadcast {
            DistributedNotificationCenter.default().postNotificationName(
                InputMethodIPC.clearUserHistoryNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }

    // MARK: - Custom User Phrases / Snippets

    public func allCustomPhrases() -> [(trigger: String, phrase: String)] {
        lock.lock()
        defer { lock.unlock() }
        return customPhrases
            .map { (trigger: $0.key, phrase: $0.value) }
            .sorted { $0.trigger < $1.trigger }
    }

    public func upsertCustomPhrase(trigger: String, phrase: String) {
        let cleanTrigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanPhrase = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanTrigger.count >= 2, !cleanPhrase.isEmpty else { return }

        lock.lock()
        customPhrases[cleanTrigger] = cleanPhrase
        let snapshot = customPhrases
        lock.unlock()

        saveCustomPhrasesAsync(snapshot)
    }

    public func removeCustomPhrase(trigger: String) {
        let cleanTrigger = trigger.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        lock.lock()
        customPhrases.removeValue(forKey: cleanTrigger)
        let snapshot = customPhrases
        lock.unlock()

        saveCustomPhrasesAsync(snapshot)
    }

    private func reloadCustomPhrases() {
        let dir = InputMethodIPC.dictionariesDirectory
        let phrasesURL = dir.appendingPathComponent("avro_custom_phrases.json")
        if let data = try? Data(contentsOf: phrasesURL),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            lock.lock()
            customPhrases = decoded
            lock.unlock()
        }
    }

    private func saveCustomPhrasesAsync(_ snapshot: [String: String]) {
        ioQueue.async {
            let dir = InputMethodIPC.dictionariesDirectory
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let phrasesURL = dir.appendingPathComponent("avro_custom_phrases.json")
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: phrasesURL, options: .atomic)
            }
            DistributedNotificationCenter.default().postNotificationName(
                InputMethodIPC.customPhrasesChangedNotification,
                object: nil,
                userInfo: nil,
                deliverImmediately: true
            )
        }
    }

    // MARK: - Phonetic Skeleton & Suffix Helpers

    /// Converts Latin input into the canonical phonetic skeleton matching `avro_lexicon.tsv`.
    public static func latinToSkeleton(_ raw: String) -> String {
        var s = raw.lowercased()
        s = s.replacingOccurrences(of: "rri", with: "ri")
        s = s.replacingOccurrences(of: "sh", with: "s")
        s = s.replacingOccurrences(of: "bh", with: "v")
        s = s.replacingOccurrences(of: "ph", with: "f")
        s = s.replacingOccurrences(of: "kkh", with: "kh")
        s = s.replacingOccurrences(of: "kx", with: "kh")
        s = s.replacingOccurrences(of: "ee", with: "i")
        s = s.replacingOccurrences(of: "oo", with: "u")
        s = s.replacingOccurrences(of: "z", with: "j")
        s = s.replacingOccurrences(of: "w", with: "")

        let alpha = String(s.unicodeScalars.filter { $0.value >= 97 && $0.value <= 122 })
        guard !alpha.isEmpty else { return "" }

        // Preserve leading 'o' and diphthongs 'oi'/'ou', strip medial inherent 'o'
        let hasLeadingO = alpha.first == "o"
        var body = hasLeadingO ? String(alpha.dropFirst()) : alpha
        body = body.replacingOccurrences(of: "oi", with: "\u{0002}")
        body = body.replacingOccurrences(of: "ou", with: "\u{0003}")
        body = body.replacingOccurrences(of: "o", with: "")
        body = body.replacingOccurrences(of: "\u{0002}", with: "oi")
        body = body.replacingOccurrences(of: "\u{0003}", with: "ou")

        let combined = (hasLeadingO ? "o" : "") + body
        var collapsed = ""
        collapsed.reserveCapacity(combined.count)
        var prev: Character? = nil
        for ch in combined {
            if ch != prev {
                collapsed.append(ch)
                prev = ch
            }
        }
        return collapsed
    }

    private func resolveWithSuffix(rawLower: String) -> [String] {
        guard maxSuffixLength > 0 else { return [] }
        let chars = Array(rawLower)
        let n = chars.count
        let maxLen = min(maxSuffixLength, n - 2)
        guard maxLen >= 1 else { return [] }

        var matches: [String] = []
        // Longest suffix first
        for sufLen in stride(from: maxLen, through: 1, by: -1) {
            let split = n - sufLen
            let sufKey = String(chars[split..<n])
            guard let bnSuffix = suffixMap[sufKey] else { continue }
            let rootKey = String(chars[0..<split])

            var rootCandidates: [String] = []
            if let ac = autocorrectMap[rootKey] {
                rootCandidates.append(ac)
            }
            if let exact = phoneticMap[rootKey] {
                rootCandidates.append(contentsOf: exact)
            }
            let rootSkel = Self.latinToSkeleton(rootKey)
            if !rootSkel.isEmpty, let lex = lexiconMap[rootSkel] {
                rootCandidates.append(contentsOf: lex.prefix(2))
            }

            if !rootCandidates.isEmpty {
                for root in rootCandidates {
                    let joined = Self.joinRootAndSuffix(root: root, suffix: bnSuffix)
                    if !matches.contains(joined) {
                        matches.append(joined)
                    }
                    if matches.count >= 3 { return matches }
                }
                return matches
            }
        }
        return matches
    }

    /// Joins a Bengali root with a grammatical suffix, converting leading vowel `এ` to `ে` after consonants.
    private static func joinRootAndSuffix(root: String, suffix: String) -> String {
        guard let lastScalar = root.unicodeScalars.last,
              let firstSuffix = suffix.unicodeScalars.first else {
            return root + suffix
        }
        let isConsonant = (lastScalar.value >= 0x0995 && lastScalar.value <= 0x09B9)
            || lastScalar.value == 0x09DC || lastScalar.value == 0x09DD || lastScalar.value == 0x09DF
        if isConsonant {
            let karMap: [UInt32: String] = [
                0x0986: "\u{09BE}", // আ -> া
                0x0987: "\u{09BF}", // ই -> ি
                0x0988: "\u{09C0}", // ঈ -> ী
                0x0989: "\u{09C1}", // উ -> ু
                0x098A: "\u{09C2}", // ঊ -> ূ
                0x098F: "\u{09C7}", // এ -> ে
                0x0993: "\u{09CB}"  // ও -> ো
            ]
            if let kar = karMap[firstSuffix.value] {
                return root + kar + String(suffix.unicodeScalars.dropFirst())
            }
        }
        return root + suffix
    }

    private func lowerBound(for prefix: String) -> Int {
        var low = 0
        var high = sortedSkeletons.count
        while low < high {
            let mid = low + (high - low) / 2
            if sortedSkeletons[mid] < prefix {
                low = mid + 1
            } else {
                high = mid
            }
        }
        return low
    }

    private static func rankByEditDistance(_ words: [String], target: String) -> [String] {
        guard words.count > 1, !target.isEmpty else { return words }
        let targetArr = Array(target)
        return words.sorted { a, b in
            let da = editDistance(Array(a), targetArr)
            let db = editDistance(Array(b), targetArr)
            if da != db { return da < db }
            return a.count < b.count
        }
    }

    private static func editDistance(_ a: [Character], _ b: [Character]) -> Int {
        let m = a.count, n = b.count
        if m == 0 { return n }
        if n == 0 { return m }
        var prev = Array(0...n)
        var curr = Array(repeating: 0, count: n + 1)
        for i in 1...m {
            curr[0] = i
            for j in 1...n {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                curr[j] = min(prev[j] + 1, curr[j - 1] + 1, prev[j - 1] + cost)
            }
            swap(&prev, &curr)
        }
        return prev[n]
    }

    private static func defaultBundledDictionariesDirectory() -> URL? {
        guard let resURL = Bundle.main.resourceURL else { return nil }
        let dir = resURL.appendingPathComponent("Dictionaries", isDirectory: true)
        return FileManager.default.fileExists(atPath: dir.path) ? dir : nil
    }

    // MARK: - Instant Built-In Core Entries (0ms Startup Fallback)

    private func loadBuiltInEntries() {
        autocorrectMap = [
            "amra": "আমরা", "ekTa": "একটা", "ekta": "একটা",
            "kinte": "কিনতে", "aglano": "আগলানো", "aglanO": "আগলানো",
            "koreche": "করেছে", "korechen": "করেছেন", "hoyeche": "হয়েছে",
            "valo": "ভালো", "bhalo": "ভালো", "tmi": "তুমি", "tumi": "তুমি",
            "kmn": "কেমন", "kemon": "কেমন", "aso": "আছো", "acho": "আছো",
            "dhonnobad": "ধন্যবাদ", "bangladesh": "বাংলাদেশ", "bangla": "বাংলা",
            "facebook": "ফেসবুক", "youtube": "ইউটিউব", "google": "গুগল",
            "whatsapp": "হোয়াটসঅ্যাপ", "chatgpt": "চ্যাটজিপিটি", "gemini": "জেমিনি",
            "computer": "কম্পিউটার", "mobile": "মোবাইল", "internet": "ইন্টারনেট"
        ]

        phoneticMap = [
            "ami": ["আমি"], "amar": ["আমার"], "amra": ["আমরা"], "amader": ["আমাদের"],
            "tumi": ["তুমি"], "tomar": ["তোমার"], "apni": ["আপনি"], "apnar": ["আপনার"],
            "ki": ["কি", "কী"], "keno": ["কেন", "কেনো"], "kivabe": ["কীভাবে", "কিভাবে"],
            "bangla": ["বাংলা"], "bangladesh": ["বাংলাদেশ"], "bhalo": ["ভালো", "ভাল"],
            "valo": ["ভালো", "ভাল"], "bhalobashi": ["ভালোবাসি", "ভালবাসি"],
            "kore": ["করে", "ক'রে"], "koreche": ["করেছে"], "korece": ["করেচে", "করেছে"],
            "hobe": ["হবে"], "hoyeche": ["হয়েছে"], "ache": ["আছে"], "nei": ["নেই", "নাই"],
            "kotha": ["কথা"], "shomoy": ["সময়"], "manush": ["মানুষ"], "bhasha": ["ভাষা", "ভাসা"],
            "desh": ["দেশ"], "shomoshsha": ["সমস্যা"], "dhonnobad": ["ধন্যবাদ"]
        ]
    }

    // MARK: - User Overrides & Learned JSON Persistence

    private func loadUserOverridesAndHistory() {
        let dir = InputMethodIPC.dictionariesDirectory
        let dictURL = dir.appendingPathComponent("avro_dict.json")
        if let data = try? Data(contentsOf: dictURL),
           let extra = try? JSONDecoder().decode([String: [String]].self, from: data) {
            for (k, v) in extra {
                var existing = phoneticMap[k] ?? []
                for word in v where !existing.contains(word) {
                    existing.append(word)
                }
                phoneticMap[k] = existing
            }
        }

        let autoURL = dir.appendingPathComponent("avro_autocorrect.json")
        if let data = try? Data(contentsOf: autoURL),
           let extra = try? JSONDecoder().decode([String: String].self, from: data) {
            for (k, v) in extra {
                autocorrectMap[k] = v
            }
        }

        let historyURL = dir.appendingPathComponent("avro_user_history.json")
        if let data = try? Data(contentsOf: historyURL),
           let decoded = try? JSONDecoder().decode([String: [String: Int]].self, from: data) {
            var sanitized: [String: [String: Int]] = [:]
            for (rawKey, counts) in decoded {
                let cleanRaw = rawKey.trimmingCharacters(in: Self.edgePunctuation)
                guard cleanRaw.count >= 2 else { continue }
                var bucket = sanitized[cleanRaw] ?? [:]
                for (word, count) in counts {
                    let cleanWord = word.trimmingCharacters(in: Self.edgePunctuation)
                    guard !cleanWord.isEmpty else { continue }
                    bucket[cleanWord, default: 0] += count
                }
                if !bucket.isEmpty {
                    sanitized[cleanRaw] = bucket
                }
            }
            userHistory = sanitized
        }

        reloadCustomPhrases()
    }

    private func saveUserHistoryAsync(_ snapshot: [String: [String: Int]]) {
        ioQueue.async {
            let dir = InputMethodIPC.dictionariesDirectory
            let historyURL = dir.appendingPathComponent("avro_user_history.json")
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let data = try JSONEncoder().encode(snapshot)
                try data.write(to: historyURL, options: .atomic)
            } catch {
                NSLog("AgentSpeakIM: Failed saving user dictionary history: %@", error.localizedDescription)
            }
        }
    }
}
