import Foundation

/// Scope condition for an Avro Phonetic context rule.
public enum AvroRuleScope: Sendable {
    case vowel
    case notVowel
    case consonant
    case notConsonant
    case punctuation
    case notPunctuation
    case exact(String)
    case notExact(String)
}

/// Whether a context rule inspects the substring before (`prefix`) or after (`suffix`) the matched token.
public enum AvroRulePosition: Sendable {
    case prefix
    case suffix
}

/// A single condition that must pass for an `AvroRule` to apply.
public struct AvroRuleMatch: Sendable {
    public let position: AvroRulePosition
    public let scope: AvroRuleScope

    public init(_ position: AvroRulePosition, _ scope: AvroRuleScope) {
        self.position = position
        self.scope = scope
    }
}

/// Conditional replacement rule attached to an `AvroPattern`.
public struct AvroRule: Sendable {
    public let matches: [AvroRuleMatch]
    public let replace: String

    public init(matches: [AvroRuleMatch], replace: String) {
        self.matches = matches
        self.replace = replace
    }
}

/// A single Avro Phonetic transliteration pattern (longest-match first).
public struct AvroPattern: Sendable {
    public let find: String
    public let replace: String
    public let rules: [AvroRule]

    public init(_ find: String, _ replace: String, rules: [AvroRule] = []) {
        self.find = find
        self.replace = replace
        self.rules = rules
    }
}

/// Complete Avro Phonetic Bengali grammar table verified 1-to-1 against OmicronLab's
/// official "Bangla Typing with Avro Phonetic" specification (Pages 2–9 & 14–17).
public enum AvroPhoneticGrammar {
    public static let vowels: Set<Character> = Set("aeiouAEIOU")
    public static let consonants: Set<Character> = Set("bcdfghjklmnpqrstvwxyzBCDFGHJKLMNPQRSTVWXYZ")
    /// Characters whose case is semantically significant in official Avro Phonetic (Pages 2 & 6).
    public static let caseSensitive: Set<Character> = Set("oiudgjnrstyz")

    public static let bengaliDigits: [Character: Character] = [
        "0": "০", "1": "১", "2": "২", "3": "৩", "4": "৪",
        "5": "৫", "6": "৬", "7": "৭", "8": "৮", "9": "৯"
    ]

    /// Patterns sorted descending by `find.count` for greedy longest-match scanning.
    public static let patterns: [AvroPattern] = {
        rawPatterns.sorted { lhs, rhs in
            if lhs.find.count != rhs.find.count {
                return lhs.find.count > rhs.find.count
            }
            return lhs.find < rhs.find
        }
    }()

    public static let maxPatternLength: Int = {
        patterns.first?.find.count ?? 1
    }()

    // MARK: - Complete Official OmicronLab Avro Phonetic Pattern Table
    private static let rawPatterns: [AvroPattern] = [
        // 5-char conjuncts & consonant + rri collision guards
        AvroPattern("Ngkkh", "ঙ্ক্ষ"),
        AvroPattern("Ngghr", "ঙ্ঘ্র"),
        AvroPattern("bhrri", "ভৃ"),
        AvroPattern("shrri", "শৃ"),
        AvroPattern("khrri", "খৃ"),
        AvroPattern("ghrri", "ঘৃ"),
        AvroPattern("dhrri", "ধৃ"),
        AvroPattern("thrri", "থৃ"),
        AvroPattern("phrri", "ফৃ"),

        // 4-char conjuncts & consonant + rri (ঋ-কার) collision guards
        AvroPattern("krri", "কৃ"),
        AvroPattern("grri", "গৃ"),
        AvroPattern("trri", "তৃ"),
        AvroPattern("drri", "দৃ"),
        AvroPattern("prri", "পৃ"),
        AvroPattern("brri", "বৃ"),
        AvroPattern("mrri", "মৃ"),
        AvroPattern("srri", "সৃ"),
        AvroPattern("Srri", "শৃ"),
        AvroPattern("hrri", "হৃ"),
        AvroPattern("frri", "ফৃ"),
        AvroPattern("vrri", "ভৃ"),
        AvroPattern("nrri", "নৃ"),
        AvroPattern("Ngkx", "ঙ্ক্ষ"),
        AvroPattern("Ngkh", "ঙ্খ"),
        AvroPattern("Nggh", "ঙ্ঘ"),
        AvroPattern("NGch", "ঞ্ছ"),
        AvroPattern("NGjh", "ঞ্ঝ"),
        AvroPattern("cchw", "চ্ছ্ব"),
        AvroPattern("cchr", "চ্ছ্র"),
        AvroPattern("kkhw", "ক্ষ্ব"),
        AvroPattern("kkhN", "ক্ষ্ণ"),
        AvroPattern("kkhm", "ক্ষ্ম"),
        AvroPattern("kShN", "ক্ষ্ণ"),
        AvroPattern("kShm", "ক্ষ্ম"),
        AvroPattern("shch", "শ্ছ"),
        AvroPattern("ShTh", "ষ্ঠ"),
        AvroPattern("ShTr", "ষ্ট্র"),
        AvroPattern("Shpr", "ষ্প্র"),
        AvroPattern("Shph", "ষ্ফ"),
        AvroPattern("Shkr", "ষ্ক্র"),
        AvroPattern("ddhw", "দ্ধ্ব"),
        AvroPattern("ndhr", "ন্ধ্র"),
        AvroPattern("mbhr", "ম্ভ্র"),
        AvroPattern("NTr", "ণ্ট্র"),
        AvroPattern("NDr", "ণ্ড্র"),
        AvroPattern("nTr", "ন্ট্র"),
        AvroPattern("nDr", "ন্ড্র"),
        AvroPattern("NTh", "ণ্ঠ"),
        AvroPattern("NDh", "ণ্ঢ"),
        AvroPattern("nTh", "ন্ঠ"),

        // 3-char conjuncts, khanda-ta (`t```), and clusters
        AvroPattern("t``", "ৎ"),
        AvroPattern("bhl", "ভ্ল"),
        AvroPattern("bhr", "ভ্র"),
        AvroPattern("bdh", "ব্ধ"),
        AvroPattern("kkh", "ক্ষ"),
        AvroPattern("kSh", "ক্ষ"),
        AvroPattern("kSN", "ক্ষ্ণ"),
        AvroPattern("kSm", "ক্ষ্ম"),
        AvroPattern("kxw", "ক্ষ্ব"),
        AvroPattern("kxN", "ক্ষ্ণ"),
        AvroPattern("kxm", "ক্ষ্ম"),
        AvroPattern("ktr", "ক্ত্র"),
        AvroPattern("kTr", "ক্ট্র"),
        AvroPattern("kth", "ক্থ"),
        AvroPattern("gdh", "গ্ধ"),
        AvroPattern("ghn", "ঘ্ন"),
        AvroPattern("ghr", "ঘ্র"),
        AvroPattern("Ngk", "ঙ্ক"),
        AvroPattern("Ngg", "ঙ্গ"),
        AvroPattern("Ngm", "ঙ্ম"),
        AvroPattern("NGc", "ঞ্চ"),
        AvroPattern("NGj", "ঞ্জ"),
        AvroPattern("cch", "চ্ছ"),
        AvroPattern("cNG", "চ্ঞ"),
        AvroPattern("jNG", "জ্ঞ"),
        AvroPattern("jjh", "জ্ঝ"),
        AvroPattern("jjw", "জ্জ্ব"),
        AvroPattern("jhr", "ঝ্র"),
        AvroPattern("TTr", "ট্ট্র"),
        AvroPattern("Dhr", "ঢ্র"),
        AvroPattern("nch", "ঞ্ছ"),
        AvroPattern("njh", "ঞ্ঝ"),
        AvroPattern("nth", "ন্থ"),
        AvroPattern("ndh", "ন্ধ"),
        AvroPattern("ndw", "ন্দ্ব"),
        AvroPattern("ndr", "ন্দ্র"),
        AvroPattern("ntr", "ন্ত্র"),
        AvroPattern("ntw", "ন্ত্ব"),
        AvroPattern("tth", "ত্থ"),
        AvroPattern("ttw", "ত্ত্ব"),
        AvroPattern("ttr", "ত্ত্র"),
        AvroPattern("thw", "থ্ব"),
        AvroPattern("thr", "থ্র"),
        AvroPattern("ddh", "দ্ধ"),
        AvroPattern("ddw", "দ্দ্ব"),
        AvroPattern("dgh", "দ্ঘ"),
        AvroPattern("dbh", "দ্ভ"),
        AvroPattern("dhr", "ধ্র"),
        AvroPattern("dhw", "ধ্ব"),
        AvroPattern("dhm", "ধ্ম"),
        AvroPattern("dhn", "ধ্ন"),
        AvroPattern("phr", "ফ্র"),
        AvroPattern("phl", "ফ্ল"),
        AvroPattern("mth", "ম্থ"),
        AvroPattern("mpr", "ম্প্র"),
        AvroPattern("mbh", "ম্ভ"),
        AvroPattern("mbr", "ম্ব্র"),
        AvroPattern("mvr", "ম্ভ্র"),
        AvroPattern("mph", "ম্ফ"),
        AvroPattern("ldh", "ল্ধ"),
        AvroPattern("lbh", "ল্ভ"),
        AvroPattern("lph", "ল্ফ"),
        AvroPattern("shc", "শ্চ"),
        AvroPattern("Sch", "শ্ছ"),
        AvroPattern("sht", "শ্ত"),
        AvroPattern("shw", "শ্ব"),
        AvroPattern("shm", "শ্ম"),
        AvroPattern("shn", "শ্ন"),
        AvroPattern("shl", "শ্ল"),
        AvroPattern("shr", "শ্র"),
        AvroPattern("ShT", "ষ্ট"),
        AvroPattern("ShN", "ষ্ণ"),
        AvroPattern("Shp", "ষ্প"),
        AvroPattern("Shf", "ষ্ফ"),
        AvroPattern("Shk", "ষ্ক"),
        AvroPattern("Shm", "ষ্ম"),
        AvroPattern("Shw", "ষ্ব"),
        AvroPattern("sTr", "স্ট্র"),
        AvroPattern("sTh", "স্ঠ"),
        AvroPattern("stw", "স্ত্ব"),
        AvroPattern("str", "স্ত্র"),
        AvroPattern("sth", "স্থ"),
        AvroPattern("skh", "স্খ"),
        AvroPattern("skr", "স্ক্র"),
        AvroPattern("skl", "স্ক্ল"),
        AvroPattern("sph", "স্ফ"),
        AvroPattern("spr", "স্প্র"),
        AvroPattern("spl", "স্প্ল"),
        AvroPattern("khr", "খ্র"),
        AvroPattern("hri", "হৃ"),
        AvroPattern("...", "..."),

        // 2-char special modifiers & accent-key escapes (Pages 2, 6, 8)
        AvroPattern("gG", "জ্ঞ"),
        AvroPattern("gg", "জ্ঞ"),
        AvroPattern("rZ", "র\u{200D}্য"), // র‍্য (ZWJ + য-ফলা, e.g., র‍্যাব)
        AvroPattern("Ng", "ঙ"),
        AvroPattern("NG", "ঞ"),
        AvroPattern("ng", "ং"),
        AvroPattern(",,", "্"),
        AvroPattern(".`", "."),
        AvroPattern(":`", ":"),
        AvroPattern("``", "`"),

        // Reph (`rr` between vowel/non-consonant and consonant -> র্; Pages 2 & 7)
        AvroPattern("rr", "রর", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .consonant)
            ], replace: "র্")
        ]),

        // Aspirated consonants (Page 2 & 6: c = চ, ch = ছ!)
        AvroPattern("kh", "খ"),
        AvroPattern("gh", "ঘ"),
        AvroPattern("ch", "ছ"),
        AvroPattern("jh", "ঝ"),
        AvroPattern("Th", "ঠ"),
        AvroPattern("Dh", "ঢ"),
        AvroPattern("th", "থ"),
        AvroPattern("dh", "ধ"),
        AvroPattern("ph", "ফ"),
        AvroPattern("bh", "ভ"),
        AvroPattern("sh", "শ"),
        AvroPattern("Sh", "ষ"),
        AvroPattern("Rh", "ঢ়"),

        // 2-char conjuncts (Pages 14–17)
        AvroPattern("kk", "ক্ক"),
        AvroPattern("kT", "ক্ট"),
        AvroPattern("kt", "ক্ত"),
        AvroPattern("kl", "ক্ল"),
        AvroPattern("kr", "ক্র"),
        AvroPattern("ks", "ক্স"),
        AvroPattern("km", "ক্ম"),
        AvroPattern("kn", "ক্ন"),
        AvroPattern("kw", "ক্ব"),
        AvroPattern("kx", "ক্ষ"),
        AvroPattern("kS", "ক্ষ"),
        AvroPattern("gd", "গ্দ"),
        AvroPattern("gn", "গ্ন"),
        AvroPattern("gN", "গ্ণ"),
        AvroPattern("gm", "গ্ম"),
        AvroPattern("gl", "গ্ল"),
        AvroPattern("gr", "গ্র"),
        AvroPattern("gw", "গ্ব"),
        AvroPattern("cc", "চ্চ"),
        AvroPattern("jj", "জ্জ"),
        AvroPattern("jr", "জ্র"),
        AvroPattern("jw", "জ্ব"),
        AvroPattern("TT", "ট্ট"),
        AvroPattern("Tw", "ট্ব"),
        AvroPattern("Tm", "ট্ম"),
        AvroPattern("Tr", "ট্র"),
        AvroPattern("DD", "ড্ড"),
        AvroPattern("Dr", "ড্র"),
        AvroPattern("NT", "ণ্ট"),
        AvroPattern("ND", "ণ্ড"),
        AvroPattern("NN", "ণ্ণ"),
        AvroPattern("Nn", "ণ্ণ"),
        AvroPattern("Nm", "ণ্ম"),
        AvroPattern("Nw", "ণ্ব"),
        AvroPattern("nk", "ঙ্ক"),
        AvroPattern("nc", "ঞ্চ"),
        AvroPattern("nT", "ন্ট"),
        AvroPattern("nD", "ন্ড"),
        AvroPattern("nt", "ন্ত"),
        AvroPattern("nd", "ন্দ"),
        AvroPattern("nj", "ঞ্জ"),
        AvroPattern("nn", "ন্ন"),
        AvroPattern("nm", "ন্ম"),
        AvroPattern("nw", "ন্ব"),
        AvroPattern("ns", "ন্স"),
        AvroPattern("tt", "ত্ত"),
        AvroPattern("tm", "ত্ম"),
        AvroPattern("tn", "ত্ন"),
        AvroPattern("tr", "ত্র"),
        AvroPattern("tw", "ত্ব"),
        AvroPattern("dg", "দ্গ"),
        AvroPattern("dd", "দ্দ"),
        AvroPattern("dm", "দ্ম"),
        AvroPattern("dr", "দ্র"),
        AvroPattern("dw", "দ্ব"),
        AvroPattern("db", "দ্ব"),
        AvroPattern("dv", "দ্ভ"),
        AvroPattern("pp", "প্প"),
        AvroPattern("pT", "প্ট"),
        AvroPattern("pt", "প্ত"),
        AvroPattern("pn", "প্ন"),
        AvroPattern("pl", "প্ল"),
        AvroPattern("pr", "প্র"),
        AvroPattern("ps", "প্স"),
        AvroPattern("fr", "ফ্র"),
        AvroPattern("fl", "ফ্ল"),
        AvroPattern("bj", "ব্জ"),
        AvroPattern("bd", "ব্দ"),
        AvroPattern("bb", "ব্ব"),
        AvroPattern("bl", "ব্ল"),
        AvroPattern("br", "ব্র"),
        AvroPattern("vl", "ভ্ল"),
        AvroPattern("vr", "ভ্র"),
        AvroPattern("mp", "ম্প"),
        AvroPattern("mf", "ম্ফ"),
        AvroPattern("mb", "ম্ব"),
        AvroPattern("mw", "ম্ব"),
        AvroPattern("mv", "ম্ভ"),
        AvroPattern("mm", "ম্ম"),
        AvroPattern("mn", "ম্ন"),
        AvroPattern("ml", "ম্ল"),
        AvroPattern("mr", "ম্র"),
        AvroPattern("lk", "ল্ক"),
        AvroPattern("lg", "ল্গ"),
        AvroPattern("lT", "ল্ট"),
        AvroPattern("lD", "ল্ড"),
        AvroPattern("lp", "ল্প"),
        AvroPattern("lb", "ল্ব"),
        AvroPattern("lw", "ল্ব"),
        AvroPattern("lv", "ল্ভ"),
        AvroPattern("lm", "ল্ম"),
        AvroPattern("ll", "ল্ল"),
        AvroPattern("Sc", "শ্চ"),
        AvroPattern("St", "শ্ত"),
        AvroPattern("Sn", "শ্ন"),
        AvroPattern("Sw", "শ্ব"),
        AvroPattern("Sm", "শ্ম"),
        AvroPattern("Sr", "শ্র"),
        AvroPattern("Sl", "শ্ল"),
        AvroPattern("sT", "স্ট"),
        AvroPattern("sk", "স্ক"),
        AvroPattern("st", "স্ত"),
        AvroPattern("sp", "স্প"),
        AvroPattern("sf", "স্ফ"),
        AvroPattern("sw", "স্ব"),
        AvroPattern("sm", "স্ম"),
        AvroPattern("sn", "স্ন"),
        AvroPattern("sl", "স্ল"),
        AvroPattern("sr", "স্র"),
        AvroPattern("ss", "স্স"),
        AvroPattern("hm", "হ্ম"),
        AvroPattern("hn", "হ্ন"),
        AvroPattern("hN", "হ্ণ"),
        AvroPattern("hl", "হ্ল"),
        AvroPattern("hr", "হ্র"),
        AvroPattern("hw", "হ্ব"),
        AvroPattern("hb", "হ্ব"),

        // Vowels & Force-Kar / Force-Vowel rules (Pages 3–6)
        // Default = kar so `vowel + backtick` always forces the kar;
        // independent vowel applies when prefix is notConsonant AND suffix is not backtick.
        AvroPattern("rri", "ৃ", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "ঋ")
        ]),
        AvroPattern("OI", "ৈ", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "ঐ")
        ]),
        AvroPattern("OU", "ৌ", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "ঔ")
        ]),
        AvroPattern("oo", "ু", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "উ")
        ]),
        AvroPattern("ee", "ী", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "ঈ")
        ]),
        // Capital `aZ` -> অ্যা / ্যা (Page 7: aZDmin, aZromeTik); lowercase `az` stays আ/া + য!
        AvroPattern("aZ", "অ্যা", rules: [
            AvroRule(matches: [AvroRuleMatch(.prefix, .consonant)], replace: "্যা")
        ]),
        AvroPattern("a", "া", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .punctuation),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "আ"),
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .vowel),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "য়া") // Page 6: samia -> সামিয়া
        ]),
        AvroPattern("i", "ি", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "ই")
        ]),
        AvroPattern("I", "ী", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "ঈ")
        ]),
        AvroPattern("u", "ু", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "উ")
        ]),
        AvroPattern("U", "ূ", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "ঊ")
        ]),
        AvroPattern("e", "ে", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "এ")
        ]),
        AvroPattern("O", "ো", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .notConsonant),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "ও")
        ]),
        AvroPattern("o", "", rules: [
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .punctuation),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "অ"),
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .vowel),
                AvroRuleMatch(.suffix, .notExact("`"))
            ], replace: "ও")
        ]),

        // Single consonants & semi-vowels (Pages 2, 6, 7)
        AvroPattern("k", "ক"),
        AvroPattern("g", "গ"),
        AvroPattern("c", "চ"),
        AvroPattern("j", "জ"),
        AvroPattern("J", "জ\u{09BC}"), // জ় (Jo + Nukta, Pages 2 & 6)
        AvroPattern("T", "ট"),
        AvroPattern("D", "ড"),
        AvroPattern("N", "ণ"),
        AvroPattern("t", "ত"),
        AvroPattern("d", "দ"),
        AvroPattern("n", "ন"),
        AvroPattern("p", "প"),
        AvroPattern("f", "ফ"),
        AvroPattern("b", "ব"),
        AvroPattern("v", "ভ"),
        AvroPattern("m", "ম"),
        AvroPattern("z", "য"),
        AvroPattern("Z", "্য"), // Page 7: force z-fola anywhere
        AvroPattern("r", "র"),
        AvroPattern("l", "ল"),
        AvroPattern("S", "শ"),
        AvroPattern("s", "স"),
        AvroPattern("h", "হ"),
        AvroPattern("R", "ড়"),
        AvroPattern("q", "ক"),
        AvroPattern("x", "ক্স", rules: [
            AvroRule(matches: [AvroRuleMatch(.prefix, .punctuation)], replace: "এক্স")
        ]),
        AvroPattern("w", "ও", rules: [
            AvroRule(matches: [AvroRuleMatch(.prefix, .consonant)], replace: "্ব"),
            AvroRule(matches: [AvroRuleMatch(.prefix, .vowel)], replace: "ওয়"),
            AvroRule(matches: [
                AvroRuleMatch(.prefix, .punctuation),
                AvroRuleMatch(.suffix, .vowel)
            ], replace: "ওয়")
        ]),
        AvroPattern("y", "য়", rules: [
            AvroRule(matches: [AvroRuleMatch(.prefix, .consonant)], replace: "্য"),
            AvroRule(matches: [AvroRuleMatch(.prefix, .punctuation)], replace: "ইয়")
        ]),
        AvroPattern("Y", "য়"),

        // Punctuation & symbols
        AvroPattern(".", "।"),
        AvroPattern(":", "ঃ"),
        AvroPattern("^", "ঁ"),
        AvroPattern("$", "৳"),
        AvroPattern("`", "")
    ]
}
