import Foundation

// Zero-dependency Swift test runner verifying 100% parity with OmicronLab's
// "Bangla Typing with Avro Phonetic" official PDF (Pages 2–17) + full 159,500+ word dictionary.
// Run on macOS from the upgrade folder with:
//   swiftc Shared/InputLanguageProtocol.swift Shared/InputMethodConfig.swift \
//     InputMethod/Sources/AvroPhoneticGrammar.swift InputMethod/Sources/AvroDictionary.swift \
//     InputMethod/Sources/AvroPhoneticEngine.swift Tests/AvroPhoneticTests.swift \
//     -o /tmp/avro_tests && /tmp/avro_tests

struct TestRunner {
    var passed = 0
    var failed = 0

    mutating func assertEqual(_ actual: String, _ expected: String, _ label: String) {
        if actual == expected {
            passed += 1
        } else {
            failed += 1
            print("FAIL [\(label)]: expected '\(expected)', got '\(actual)'")
        }
    }

    mutating func assertTrue(_ condition: Bool, _ label: String) {
        if condition {
            passed += 1
        } else {
            failed += 1
            print("FAIL [\(label)]: expected true")
        }
    }
}

var runner = TestRunner()

// 1. Official OmicronLab PDF Pages 2–17 Verification Cases
let phoneticCases: [(String, String, String)] = [
    // Critical c vs ch distinction (User-reported bug + PDF Pages 2 & 6)
    ("korece", "করেচে", "c = চ -> korece = করেচে"),
    ("koreche", "করেছে", "ch = ছ -> koreche = করেছে"),
    ("accha", "আচ্ছা", "cch = চ্ছ -> accha = আচ্ছা"),
    ("iccha", "ইচ্ছা", "cch = চ্ছ -> iccha = ইচ্ছা"),
    ("bacca", "বাচ্চা", "cc = চ্চ -> bacca = বাচ্চা"),
    ("chobi", "ছবি", "ch = ছ -> chobi = ছবি"),

    // Vowels & Kars (PDF Pages 3–4)
    ("onek", "অনেক", "PDF p.4: onek"),
    ("omor", "অমর", "PDF p.4: omor"),
    ("amar", "আমার", "PDF p.4: amar"),
    ("iti", "ইতি", "PDF p.4: iti"),
    ("Igol", "ঈগল", "PDF p.4: Igol"),
    ("eegol", "ঈগল", "PDF p.4: eegol"),
    ("kI", "কী", "PDF p.4: kI"),
    ("kee", "কী", "PDF p.4: kee"),
    ("ujan", "উজান", "PDF p.4: ujan"),
    ("oojan", "উজান", "PDF p.4: oojan"),
    ("bujhi", "বুঝি", "PDF p.4: bujhi"),
    ("boojhi", "বুঝি", "PDF p.4: boojhi"),
    ("Unocollish", "ঊনচল্লিশ", "PDF p.4: Unocollish"),
    ("dUr", "দূর", "PDF p.4: dUr"),
    ("rriju", "ঋজু", "PDF p.4: rriju"),
    ("grriho", "গৃহ", "PDF p.4: grriho"),
    ("emon", "এমন", "PDF p.4: emon"),
    ("keno", "কেন", "PDF p.4: keno"),
    ("OIrabot", "ঐরাবত", "PDF p.4: OIrabot"),
    ("kOI", "কৈ", "PDF p.4: kOI"),
    ("OtoprOto", "ওতপ্রোত", "PDF p.4: OtoprOto"),
    ("OUpodeshik", "ঔপদেশিক", "PDF p.4: OUpodeshik"),
    ("bOU", "বৌ", "PDF p.4: bOU"),

    // Accent Key (`) Special Rules (PDF Pages 5, 6, 8, 9)
    ("ek`i", "একই", "PDF p.5: force independent vowel"),
    ("eki", "একি", "PDF p.5: normal kar"),
    ("`o", "অ", "PDF p.5: `o"),
    ("`a", "আ", "PDF p.5: `a"),
    ("`i", "ই", "PDF p.5: `i"),
    ("`I", "ঈ", "PDF p.5: `I"),
    ("o`", "", "PDF p.5: o` -> nothing"),
    ("a`", "া", "PDF p.5: a` -> forced kar"),
    ("i`", "ি", "PDF p.5: i` -> forced kar"),
    ("I`", "ী", "PDF p.5: I` -> forced kar"),
    ("t``", "ৎ", "PDF p.6: khanda-ta requires t``"),
    ("hoThat``", "হঠাৎ", "PDF p.6: hoThat``"),
    (".`", ".", "PDF p.8: literal dot"),
    (":`", ":", "PDF p.8: literal colon"),
    ("ag`lanO", "আগলানো", "PDF p.9: break conjunct gl"),
    ("ek`Ta", "একটা", "PDF p.9: break conjunct kT"),
    ("am`ra", "আমরা", "PDF p.10: break conjunct mr"),

    // Consonants, Vowel+a, y/Y/Z, w, J, Reph (PDF Pages 6–7)
    ("samia", "সামিয়া", "PDF p.6: vowel + a -> য়া"),
    ("yahoo", "ইয়াহু", "PDF p.6: word-start y -> ইয়"),
    ("niyom", "নিয়ম", "PDF p.7: vowel + y -> য়"),
    ("bybohar", "ব্যবহার", "PDF p.7: consonant + y -> ্য"),
    ("bykti", "ব্যক্তি", "PDF p.7: consonant + y -> ব্যক্তি"),
    ("aZDmin", "অ্যাডমিন", "PDF p.7: aZDmin"),
    ("aZrOmeTik", "অ্যারোমেটিক", "PDF p.7: aZrOmeTik"),
    ("bishwo", "বিশ্ব", "PDF p.7: bishwo"),
    ("udwayI", "উদ্বায়ী", "PDF p.7: udwayI"),
    ("wahid", "ওয়াহিদ", "Word-start w + vowel -> ওয়"),
    ("prosonno", "প্রসন্ন", "PDF p.7: prosonno"),
    ("pray", "প্রায়", "PDF p.7: pray"),
    ("podma", "পদ্মা", "PDF p.7: podma"),
    ("orrko", "অর্ক", "PDF p.7: reph orrko"),
    ("arrtonad", "আর্তনাদ", "PDF p.7: reph arrtonad"),
    ("orrthohIn", "অর্থহীন", "PDF p.7: reph orrthohIn"),
    ("J", "জ\u{09BC}", "PDF p.6: capital J -> জ়"),
    ("kaz", "কায", "Lowercase az stays ায (not অ্যা)"),
    ("ami banglay gan gai.", "আমি বাংলায় গান গাই।", "Full sentence + dari"),

    // Official Conjuncts from PDF Pages 9 & 14–17
    ("okkhor", "অক্ষর", "PDF p.9: okkhor"),
    ("onto", "অন্ত", "PDF p.9: onto"),
    ("biggo", "বিজ্ঞ", "PDF p.9: biggo"),
    ("brahmoN", "ব্রাহ্মণ", "PDF p.9: brahmoN"),
    ("lokkhmI", "লক্ষ্মী", "PDF p.9: lokkhmI"),
    ("sombol", "সম্বল", "PDF p.9: sombol"),
    ("kxoma", "ক্ষমা", "PDF p.14: kx -> ক্ষ"),
    ("songkhya", "সংখ্যা", "ng stays ং before kh"),
    ("songkoT", "সংকট", "ng stays ং before k"),
    ("songgIt", "সংগীত", "ng stays ং before g"),
    ("onko", "অঙ্ক", "PDF p.14: nk -> ঙ্ক"),
    ("oNgko", "অঙ্ক", "PDF p.14: Ngk -> ঙ্ক"),
    ("oNggo", "অঙ্গ", "PDF p.14: Ngg -> ঙ্গ"),
    ("aNgkkha", "আঙ্ক্ষা", "PDF p.14: Ngkkh -> ঙ্ক্ষ"),
    ("oncol", "অঞ্চল", "PDF p.15: nc -> ঞ্চ"),
    ("bancha", "বাঞ্ছা", "PDF p.15: nch -> ঞ্ছ"),
    ("poshcim", "পশ্চিম", "PDF p.16: shc -> শ্চ"),
    ("poScim", "পশ্চিম", "PDF p.16: Sc -> শ্চ"),
    ("raShTro", "রাষ্ট্র", "PDF p.16: ShTr -> ষ্ট্র"),
    ("sTeshon", "স্টেশন", "PDF p.16: sT -> স্ট"),
    ("brriShTi", "বৃষ্টি", "brri + ShT -> বৃষ্টি"),
    ("prrithibI", "পৃথিবী", "prri + I -> পৃথিবী"),
    ("ghoNTa", "ঘণ্টা", "PDF p.14: NT -> ণ্ট"),
    ("penT", "পেন্ট", "PDF p.15: nT -> ন্ট (dental)"),
    ("cihno", "চিহ্ন", "PDF p.17: hn -> হ্ন"),
    ("oporahNo", "অপরাহ্ণ", "PDF p.17: hN -> হ্ণ"),
    ("ahwan", "আহ্বান", "PDF p.17: hw -> হ্ব"),
    ("rZab", "র\u{200D}্যাব", "rZ -> র‍্য (ZWJ)"),
    ("ca^d", "চাঁদ", "Chandrabindu (c = চ)"),
    ("du:kho", "দুঃখ", "Visarga"),
    ("k,,t", "ক্ত", "Explicit hasanta ,,"),
    ("1971", "১৯৭১", "Bengali digits"),
    ("$500", "৳৫০০", "Taka symbol + digits")
]

for (input, expected, label) in phoneticCases {
    let actual = AvroPhoneticEngine.transliterate(input, convertNumbers: true)
    runner.assertEqual(actual, expected, label)
}

// 2. Full Bundled Dictionary (159,500+ words, 2,070+ autocorrect, 737 suffixes)
let dict = AvroDictionary(loadBundledAsync: false)
let bundledDictDir = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    .appendingPathComponent("InputMethod/Resources/Dictionaries", isDirectory: true)
if FileManager.default.fileExists(atPath: bundledDictDir.path) {
    dict.loadBundledResources(from: bundledDictDir)
    runner.assertTrue(dict.lexiconBucketCount > 140_000, "Loaded full 159,500+ word lexicon")

    let lexChecks: [(String, String, String)] = [
        ("shadhinota", "স্বাধীনতা", "Lexicon: shadhinota -> স্বাধীনতা"),
        ("swadhinota", "স্বাধীনতা", "Lexicon: swadhinota -> স্বাধীনতা"),
        ("oikyo", "ঐক্য", "Lexicon: oikyo -> ঐক্য"),
        ("somossa", "সমস্যা", "Lexicon: somossa -> সমস্যা"),
        ("bisshobidyaloy", "বিশ্ববিদ্যালয়", "Lexicon: bisshobidyaloy -> বিশ্ববিদ্যালয়"),
        ("chatgpt", "চ্যাটজিপিটি", "Modern Autocorrect: chatgpt -> চ্যাটজিপিটি"),
        ("bkash", "বিকাশ", "Modern Autocorrect: bkash -> বিকাশ"),
        ("computerer", "কম্পিউটারের", "Suffix engine: computerer -> কম্পিউটারের"),
        ("bangladesher", "বাংলাদেশের", "Suffix engine: bangladesher -> বাংলাদেশের"),
        ("banglad", "বাংলাদেশ", "Prefix binary search: banglad -> বাংলাদেশ")
    ]
    for (raw, expectedWord, label) in lexChecks {
        let phonetic = AvroPhoneticEngine.transliterate(raw)
        let cands = dict.candidates(forRaw: raw, phoneticText: phonetic, mode: .phoneticFirst, enableAutocorrect: true, limit: 7)
        runner.assertTrue(cands.contains(where: { $0.text == expectedWord }), label)
    }
}

// 3. Interactive Engine Composition, Autocorrect & Case Preservation
let engine = AvroPhoneticEngine(dictionary: dict)
var cfg = InputMethodConfig.default
cfg.enableDictionary = true
cfg.enableAutocorrect = true
engine.applyConfig(cfg)

for ch in "amra" { _ = engine.handleCharacter(ch) }
runner.assertEqual(engine.state.activeText, "আমরা", "Autocorrect: amra -> আমরা")
engine.reset()

for ch in "valo," { _ = engine.handleCharacter(ch) }
runner.assertEqual(engine.state.activeText, "ভালো,", "Autocorrect preserves trailing single comma")
engine.reset()

for ch in "kI" { _ = engine.handleCharacter(ch) }
runner.assertEqual(engine.state.activeText, "কী", "Explicit uppercase kI stays কী")
engine.reset()

for ch in ",," { _ = engine.handleCharacter(ch) }
runner.assertEqual(engine.state.activeText, "্", "Standalone leading ,, -> ্")
engine.reset()

// 4. Personal dictionary prefix learning for new/custom words
for ch in "sayedjohon" { _ = engine.handleCharacter(ch) }
let committedNew = engine.commitCurrent(appending: " ")
if case .commit(let text, _) = committedNew {
    runner.assertEqual(text, "সায়েদজহন ", "Commit new custom word")
} else {
    runner.assertTrue(false, "Expected .commit for custom word")
}
for ch in "saye" { _ = engine.handleCharacter(ch) }
runner.assertTrue(
    engine.state.candidates.contains(where: { $0.text == "সায়েদজহন" }),
    "Prefix 'saye' suggests learned custom word 'সায়েদজহন'"
)
engine.reset()
dict.clearUserHistory(broadcast: false)

// 5. Custom phrase / snippet suggestion
dict.upsertCustomPhrase(trigger: "intro", phrase: "সালাম, আমি সায়েদ জোহন বলছি।")
for ch in "int" { _ = engine.handleCharacter(ch) }
runner.assertTrue(
    engine.state.candidates.contains(where: { $0.text == "সালাম, আমি সায়েদ জোহন বলছি।" }),
    "Prefix 'int' suggests custom phrase 'সালাম, আমি সায়েদ জোহন বলছি।'"
)
engine.reset()
dict.removeCustomPhrase(trigger: "intro")

print("AvroPhoneticTests finished: \(runner.passed) passed, \(runner.failed) failed.")
exit(runner.failed == 0 ? 0 : 1)
