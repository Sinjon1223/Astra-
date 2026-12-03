import Foundation

/// On-device Banglish (Romanized Bengali) to Bengali Unicode transliterator.
///
/// Used for the live preview in Banglish mode and as an offline fallback when no AI provider can
/// answer (no API key, no Full Access, Offline Mode, no internet). It combines:
/// 1. A dictionary of common casual Banglish words with their standard Bengali spelling
///    (Romanized spelling is ambiguous: "jabo" -> যাবো not জাবো, "valo" -> ভালো).
/// 2. Common English loanwords written the way Bangladeshis write them in Bengali script.
/// 3. Avro-style phonetic rules (vowel/kar selection, inherent "o", conjuncts, phalas, য়, ং)
///    for every other word. Uppercase letters keep their Avro meaning (T=ট, D=ড, N=ণ, S=ষ, R=ড়…)
///    except when they only reflect sentence capitalisation ("Ami" is treated as "ami").
public final class BanglishTransliterator: @unchecked Sendable {
    public static let shared = BanglishTransliterator()

    public init() {}

    // MARK: - Public API

    /// Converts Banglish text to Bengali script. Non-Latin text (Bengali, emoji) passes through unchanged.
    /// `preserveEnglishWords` is accepted for parity with the AI setting; offline, English loanwords are
    /// always written in Bengali script because there is no translation model to replace them.
    public func transliterate(_ text: String, preserveEnglishWords: Bool = true) -> String {
        let chars = Array(text)
        var result = ""
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if Self.isWordStart(c) {
                var j = i
                while j < chars.count, Self.isWordChar(chars[j]) { j += 1 }
                let word = String(chars[i..<j]).replacingOccurrences(of: "'", with: "")
                result += convertWord(word)
                i = j
                continue
            }
            if let ascii = c.asciiValue, (48...57).contains(ascii),
               let digit = Unicode.Scalar(0x09E6 + UInt32(ascii - 48)) {
                result.unicodeScalars.append(digit)
                i += 1
                continue
            }
            if c == "." {
                let previous: Character? = i > 0 ? chars[i - 1] : nil
                let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
                let endsSentence = next == nil || next!.isWhitespace || "\"')".contains(next!)
                if let previous, !previous.isNumber, !previous.isWhitespace, previous != ".", endsSentence {
                    result.append("।")
                    i += 1
                    continue
                }
            }
            result.append(c)
            i += 1
        }
        return result
    }

    // MARK: - Word conversion

    private static func isWordStart(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c == "^")
    }

    private static func isWordChar(_ c: Character) -> Bool {
        c.isASCII && (c.isLetter || c == "^" || c == "'")
    }

    func convertWord(_ word: String) -> String {
        let normalized = Self.normalizeCase(word)
        let lower = normalized.lowercased()
        if let hit = lookup(lower) {
            return hit
        }
        for (suffix, bengaliSuffix) in Self.suffixes where lower.hasSuffix(suffix) && lower.count - suffix.count >= 2 {
            let stem = String(lower.dropLast(suffix.count))
            guard let stemBengali = lookup(stem) else { continue }
            let stemEndsInConsonant = Self.endsWithConsonant(stemBengali)
            if bengaliSuffix.hasPrefix("\u{09C7}") && !stemEndsInConsonant { continue }
            if suffix == "r" && stemEndsInConsonant { continue }
            return stemBengali + bengaliSuffix
        }
        return phonetic(normalized)
    }

    private func lookup(_ lower: String) -> String? {
        Self.words[lower] ?? Self.loanwords[lower]
    }

    /// Sentence-case and ALL-CAPS words are casual typing, not Avro case hints.
    static func normalizeCase(_ word: String) -> String {
        let letters = word.filter(\.isLetter)
        guard let first = word.first, !letters.isEmpty else { return word }
        if letters.count > 1 && letters.allSatisfy(\.isUppercase) {
            return word.lowercased()
        }
        let rest = word.dropFirst()
        if first.isUppercase && rest.contains(where: \.isLowercase) {
            if !rest.contains(where: \.isUppercase) {
                return word.lowercased()
            }
            return first.lowercased() + rest
        }
        return word
    }

    private static func endsWithConsonant(_ bengali: String) -> Bool {
        guard let last = bengali.unicodeScalars.last?.value else { return false }
        // 0x09BC (nukta) only ever follows a consonant: decomposed ড় / ঢ় / য় end with it.
        return (0x0995...0x09B9).contains(last) || [0x09BC, 0x09CE, 0x09DC, 0x09DD, 0x09DF].contains(last)
    }

    // MARK: - Phonetic engine

    private enum Previous {
        case start, consonant, vowel
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    func phonetic(_ word: String) -> String {
        let w = Array(word)
        let n = w.count
        var out: [Unicode.Scalar] = []
        var prev = Previous.start
        var lastConsonant: Unicode.Scalar?
        var joined = false
        var i = 0

        func append(_ s: String) {
            out.append(contentsOf: s.unicodeScalars)
        }

        func char(_ index: Int) -> Character? {
            index < n ? w[index] : nil
        }

        func matches(_ key: String, at index: Int, caseInsensitive: Bool) -> Bool {
            let keyChars = Array(key)
            guard index + keyChars.count <= n else { return false }
            for (offset, k) in keyChars.enumerated() {
                let c = w[index + offset]
                if caseInsensitive {
                    if Character(c.lowercased()) != k { return false }
                } else if c != k {
                    return false
                }
            }
            return true
        }

        func emitConsonant(_ bengali: String) {
            let scalars = Array(bengali.unicodeScalars)
            guard let first = scalars.first else { return }
            if prev == .consonant, let previousConsonant = lastConsonant {
                if scalars.count == 1, let special = Self.specialJoins["\(previousConsonant)\(first)"] {
                    out.removeLast()
                    out.append(special.0)
                    out.append(Self.hasanta)
                    out.append(special.1)
                    lastConsonant = special.1
                    prev = .consonant
                    joined = true
                    return
                }
                if Self.joinTable[previousConsonant]?.contains(first) == true {
                    out.append(Self.hasanta)
                    out.append(contentsOf: scalars)
                    lastConsonant = scalars.last
                    prev = .consonant
                    joined = true
                    return
                }
            }
            out.append(contentsOf: scalars)
            lastConsonant = scalars.last
            prev = .consonant
            joined = scalars.contains(Self.hasanta)
        }

        func emitVowel(independent: String, kar: String) {
            append(prev == .consonant ? kar : independent)
            prev = .vowel
            lastConsonant = nil
            joined = false
        }

        func markVowelBoundary() {
            prev = .vowel
            lastConsonant = nil
            joined = false
        }

        wordLoop: while i < n {
            let ch = w[i]
            let next = char(i + 1)

            if ch == "^" {
                append("\u{0981}")
                i += 1
                continue
            }

            // Lowercase "o": inherent vowel, ো at word end, অ at word start, ও after a vowel.
            if ch == "o" {
                switch prev {
                case .consonant:
                    if next == "u" {
                        emitVowel(independent: "ঔ", kar: "ৌ")
                        i += 2
                    } else if i == n - 1 && !joined {
                        emitVowel(independent: "ও", kar: "ো")
                        i += 1
                    } else {
                        markVowelBoundary()
                        i += 1
                    }
                case .vowel:
                    if next == "w" && char(i + 2) == "a" {
                        append("ওয়া")
                        i += 3
                    } else if next == "a" {
                        append("ওয়া")
                        i += 2
                    } else if next == "e" {
                        append("ওয়ে")
                        i += 2
                    } else {
                        append("ও")
                        i += 1
                    }
                    markVowelBoundary()
                case .start:
                    if next == "u" {
                        emitVowel(independent: "ঔ", kar: "ৌ")
                        i += 2
                    } else {
                        append("অ")
                        markVowelBoundary()
                        i += 1
                    }
                }
                continue
            }

            // Lowercase "y": য-ফলা after a consonant, otherwise য়.
            if ch == "y" {
                if prev == .consonant {
                    append("\u{09CD}\u{09AF}")
                    prev = .consonant
                    lastConsonant = nil
                    joined = true
                } else {
                    append("\u{09AF}\u{09BC}")
                    prev = .consonant
                    lastConsonant = nil
                    joined = false
                }
                i += 1
                continue
            }

            // "w": ব-ফলা after a consonant, otherwise the w-glide (ও / ওয়া / ওয়ে / উই).
            if ch == "w" || ch == "W" {
                if prev == .consonant {
                    append("\u{09CD}\u{09AC}")
                    lastConsonant = nil
                    joined = true
                    i += 1
                } else if next == "a" {
                    append("ওয়া")
                    markVowelBoundary()
                    i += 2
                } else if next == "e" {
                    append("ওয়ে")
                    markVowelBoundary()
                    i += 2
                } else if next == "i" {
                    append("উই")
                    markVowelBoundary()
                    i += 2
                } else {
                    append("ও")
                    markVowelBoundary()
                    i += 1
                }
                continue
            }

            // "ng": ঙ before a vowel or k/g, otherwise anusvara ং.
            if ch == "n" && next == "g" {
                let after = char(i + 2).map { Character($0.lowercased()) }
                if let after, "aeiou".contains(after) || after == "k" || after == "g" {
                    emitConsonant("ঙ")
                } else {
                    append("\u{0982}")
                    markVowelBoundary()
                }
                i += 2
                continue
            }

            // Case-sensitive Avro consonants (T=ট, D=ড, N=ণ, S=ষ, R=ড়, …).
            for (key, bengali) in Self.upperConsonants where matches(key, at: i, caseInsensitive: false) {
                emitConsonant(bengali)
                i += key.count
                continue wordLoop
            }

            // Vowels: exact (Avro capitals I/U/O/OI/OU) first, then case-insensitive.
            for (key, independent, kar) in Self.vowels where matches(key, at: i, caseInsensitive: false) {
                emitVowel(independent: independent, kar: kar)
                i += key.count
                continue wordLoop
            }
            for (key, independent, kar) in Self.vowels where key == key.lowercased() && matches(key, at: i, caseInsensitive: true) {
                emitVowel(independent: independent, kar: kar)
                i += key.count
                continue wordLoop
            }

            // Casual consonants (case-insensitive).
            for (key, bengali) in Self.lowerConsonants where matches(key, at: i, caseInsensitive: true) {
                emitConsonant(bengali)
                i += key.count
                continue wordLoop
            }

            // Anything else (stray symbols) passes through.
            out.append(contentsOf: String(ch).unicodeScalars)
            prev = .start
            lastConsonant = nil
            joined = false
            i += 1
        }

        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: out)
        return String(scalars)
    }

    // MARK: - Tables

    private static let hasanta: Unicode.Scalar = "\u{09CD}"

    /// Longest keys first so "kkh" wins over "kh" and "k".
    private static let lowerConsonants: [(String, String)] = [
        ("cchh", "চ্ছ"),
        ("cch", "চ্ছ"),
        ("chh", "ছ"),
        ("kkh", "ক্ষ"),
        ("ksh", "ক্ষ"),
        ("bh", "ভ"),
        ("ch", "চ"),
        ("dh", "ধ"),
        ("gg", "জ্ঞ"),
        ("gh", "ঘ"),
        ("jh", "ঝ"),
        ("kh", "খ"),
        ("ph", "ফ"),
        ("sh", "শ"),
        ("th", "থ"),
        ("b", "ব"),
        ("c", "চ"),
        ("d", "দ"),
        ("f", "ফ"),
        ("g", "গ"),
        ("h", "হ"),
        ("j", "জ"),
        ("k", "ক"),
        ("l", "ল"),
        ("m", "ম"),
        ("n", "ন"),
        ("p", "প"),
        ("q", "ক"),
        ("r", "র"),
        ("s", "স"),
        ("t", "ত"),
        ("v", "ভ"),
        ("x", "ক্স"),
        ("z", "জ")
    ]

    private static let upperConsonants: [(String, String)] = [
        ("DH", "ঢ"),
        ("Dh", "ঢ"),
        ("NG", "ঞ"),
        ("Ng", "ঙ"),
        ("RH", "ঢ়"),
        ("Rh", "ঢ়"),
        ("SH", "ষ"),
        ("Sh", "ষ"),
        ("TH", "ঠ"),
        ("Th", "ঠ"),
        ("D", "ড"),
        ("J", "জ"),
        ("N", "ণ"),
        ("R", "ড়"),
        ("S", "ষ"),
        ("T", "ট"),
        ("Y", "য়"),
        ("Z", "য")
    ]

    /// (roman, independent vowel, vowel sign / kar)
    private static let vowels: [(String, String, String)] = [
        ("rri", "ঋ", "ৃ"),
        ("aa", "আ", "া"),
        ("ee", "ঈ", "ী"),
        ("ii", "ঈ", "ী"),
        ("oo", "উ", "ু"),
        ("uu", "ঊ", "ূ"),
        ("OI", "ঐ", "ৈ"),
        ("OU", "ঔ", "ৌ"),
        ("ou", "ঔ", "ৌ"),
        ("a", "আ", "া"),
        ("i", "ই", "ি"),
        ("I", "ঈ", "ী"),
        ("u", "উ", "ু"),
        ("U", "ঊ", "ূ"),
        ("e", "এ", "ে"),
        ("E", "এ", "ে"),
        ("O", "ও", "ো")
    ]

    /// Consonant pairs that form a conjunct (যুক্তবর্ণ) when typed back-to-back.
    private static let joinTable: [Unicode.Scalar: Set<Unicode.Scalar>] = {
        let raw: [String: String] = [
            "ক": "কতলরসব",
            "গ": "গরলনধব",
            "ঙ": "কগ",
            "চ": "চছ",
            "জ": "জঞবর",
            "ঞ": "চজ",
            "ট": "টর",
            "ড": "ডর",
            "ত": "তরমথব",
            "দ": "দধরবভ",
            "ধ": "রব",
            "ন": "তদধনথটডসমব",
            "প": "পরলতন",
            "ব": "বরলদজ",
            "ভ": "র",
            "ম": "মপবভরল",
            "ল": "লপকটডম",
            "শ": "রচনমলবতটঠথ",
            "স": "তথকপমনরলটফব",
            "হ": "মনলব",
            "ষ": "টঠণকপম",
            "খ": "র",
            "ঘ": "র",
            "ফ": "রল",
            "থ": "র"
        ]
        var table: [Unicode.Scalar: Set<Unicode.Scalar>] = [:]
        for (first, followers) in raw {
            guard let key = first.unicodeScalars.first else { continue }
            table[key] = Set(followers.unicodeScalars)
        }
        return table
    }()

    /// Pairs whose first letter changes inside the conjunct (ন+ক -> ঙ্ক, শ+ট -> ষ্ট, …).
    private static let specialJoins: [String: (Unicode.Scalar, Unicode.Scalar)] = [
        "শত": ("ষ" as Unicode.Scalar, "ট" as Unicode.Scalar),
        "শট": ("ষ" as Unicode.Scalar, "ট" as Unicode.Scalar),
        "শঠ": ("ষ" as Unicode.Scalar, "ঠ" as Unicode.Scalar),
        "শথ": ("ষ" as Unicode.Scalar, "ঠ" as Unicode.Scalar),
        "নক": ("ঙ" as Unicode.Scalar, "ক" as Unicode.Scalar),
        "নগ": ("ঙ" as Unicode.Scalar, "গ" as Unicode.Scalar),
        "নচ": ("ঞ" as Unicode.Scalar, "চ" as Unicode.Scalar),
        "নজ": ("ঞ" as Unicode.Scalar, "জ" as Unicode.Scalar),
        "নছ": ("ঞ" as Unicode.Scalar, "ছ" as Unicode.Scalar)
    ]

    private static let suffixes: [(String, String)] = [
        ("gulo", "গুলো"),
        ("guli", "গুলি"),
        ("gula", "গুলা"),
        ("der", "দের"),
        ("ke", "কে"),
        ("ra", "রা"),
        ("ta", "টা"),
        ("ti", "টি"),
        ("te", "তে"),
        ("er", "ের"),
        ("r", "র"),
        ("o", "ও"),
        ("i", "ই"),
        ("e", "ে")
    ]

    /// Common casual Banglish words -> standard Bengali spelling.
    static let words: [String: String] = [
        "aat": "আট", "abar": "আবার", "abba": "আব্বা", "abbu": "আব্বু", "accha": "আচ্ছা", "acha": "আচ্ছা",
        "ache": "আছে", "achen": "আছেন", "achha": "আচ্ছা", "achhe": "আছে", "achi": "আছি", "achis": "আছিস",
        "acho": "আছো", "age": "আগে", "aj": "আজ", "ajib": "আজব", "ajke": "আজকে", "ajob": "আজব", "akdom": "একদম",
        "akta": "একটা", "aktu": "একটু", "alhamdulillah": "আলহামদুলিল্লাহ", "allah": "আল্লাহ", "amader": "আমাদের",
        "amake": "আমাকে", "amar": "আমার", "amay": "আমায়", "ami": "আমি", "amma": "আম্মা", "ammu": "আম্মু",
        "amra": "আমরা", "ananda": "আনন্দ", "anondo": "আনন্দ", "apnader": "আপনাদের", "apnake": "আপনাকে",
        "apnar": "আপনার", "apnara": "আপনারা", "apni": "আপনি", "apu": "আপু", "ar": "আর", "aro": "আরও", "asbe": "আসবে",
        "asbo": "আসবো", "aschi": "আসছি", "ase": "আছে", "ashbe": "আসবে", "ashbo": "আসবো", "ashchi": "আসছি",
        "ashe": "আসে", "ashlam": "আসলাম", "asho": "আসো", "ashole": "আসলে", "ashsi": "আসছি", "ashte": "আসতে",
        "asi": "আছি", "aso": "আছো", "asole": "আসলে", "assalamualaikum": "আসসালামু আলাইকুম", "aste": "আসতে",
        "baba": "বাবা", "baccha": "বাচ্চা", "bacha": "বাচ্চা", "baire": "বাইরে", "balo": "ভালো", "bangla": "বাংলা",
        "bangladesh": "বাংলাদেশ", "bari": "বাড়ি", "baro": "বড়", "basa": "বাসা", "basha": "বাসা", "beshi": "বেশি",
        "besi": "বেশি", "bhabchi": "ভাবছি", "bhabi": "ভাবি", "bhai": "ভাই", "bhaiya": "ভাইয়া", "bhalo": "ভালো",
        "bhalobasha": "ভালোবাসা", "bhalobashi": "ভালোবাসি", "bhasha": "ভাষা", "bhat": "ভাত", "bhitore": "ভিতরে",
        "bhoy": "ভয়", "bikal": "বিকাল", "bikel": "বিকেল", "biye": "বিয়ে", "bochor": "বছর", "boi": "বই",
        "bolbo": "বলবো", "bolche": "বলছে", "bolchi": "বলছি", "bole": "বলে", "bolen": "বলেন", "boli": "বলি",
        "bolis": "বলিস", "bollam": "বললাম", "bolo": "বলো", "bolse": "বলছে", "bolsi": "বলছি", "bolte": "বলতে",
        "bon": "বোন", "bondhu": "বন্ধু", "bondhura": "বন্ধুরা", "boro": "বড়", "bou": "বউ", "brishti": "বৃষ্টি",
        "bristi": "বৃষ্টি", "bujhchi": "বুঝছি", "bujhi": "বুঝি", "bujhlam": "বুঝলাম", "bujho": "বুঝো",
        "bujhsi": "বুঝছি", "bujhte": "বুঝতে", "cha": "চা", "chacha": "চাচা", "chai": "চাই", "chaile": "চাইলে",
        "chao": "চাও", "char": "চার", "chay": "চায়", "chele": "ছেলে", "chila": "ছিলা", "chilam": "ছিলাম",
        "chile": "ছিলে", "chilen": "ছিলেন", "chilo": "ছিল", "chinta": "চিন্তা", "chittagong": "চট্টগ্রাম",
        "chobi": "ছবি", "choto": "ছোট", "chottogram": "চট্টগ্রাম", "choy": "ছয়", "dada": "দাদা", "dadi": "দাদী",
        "dao": "দাও", "darun": "দারুণ", "dei": "দেই", "dekha": "দেখা", "dekhbo": "দেখবো", "dekhe": "দেখে",
        "dekhechi": "দেখেছি", "dekhi": "দেখি", "dekhlam": "দেখলাম", "dekho": "দেখো", "dekhsi": "দেখছি",
        "dekhte": "দেখতে", "den": "দেন", "deri": "দেরি", "desh": "দেশ", "dey": "দেয়", "dhaka": "ঢাকা",
        "dheri": "দেরি", "dhonnobaad": "ধন্যবাদ", "dhonnobad": "ধন্যবাদ", "dibo": "দিবো", "dicchi": "দিচ্ছি",
        "dicchilam": "দিচ্ছিলাম", "dichi": "দিচ্ছি", "dichilam": "দিচ্ছিলাম", "didi": "দিদি", "dilam": "দিলাম",
        "dilo": "দিলো", "din": "দিন", "dise": "দিছে", "dite": "দিতে", "diye": "দিয়ে", "dokan": "দোকান",
        "donnobad": "ধন্যবাদ", "dorkar": "দরকার", "dorkari": "দরকারি", "dosh": "দশ", "dost": "দোস্ত",
        "dosto": "দোস্ত", "dui": "দুই", "duita": "দুইটা", "dukho": "দুঃখ", "dukkho": "দুঃখ", "dupur": "দুপুর",
        "durdanto": "দুর্দান্ত", "duto": "দুটো", "ei": "এই", "eita": "এইটা", "ek": "এক", "ekdom": "একদম",
        "ekhane": "এখানে", "ekhon": "এখন", "ekhoni": "এখনই", "ekhuni": "এখুনি", "ekta": "একটা", "ekti": "একটি",
        "ektu": "একটু", "emne": "এমনে", "emon": "এমন", "erokom": "এরকম", "eshe": "এসে", "esho": "এসো", "eta": "এটা",
        "gaan": "গান", "gan": "গান", "geche": "গেছে", "gechi": "গেছি", "gelam": "গেলাম", "gelo": "গেলো",
        "gese": "গেছে", "gesi": "গেছি", "ghonta": "ঘণ্টা", "ghor": "ঘর", "ghum": "ঘুম", "ghumabo": "ঘুমাবো",
        "ghumacchi": "ঘুমাচ্ছি", "ghumai": "ঘুমাই", "ghumassi": "ঘুমাচ্ছি", "giye": "গিয়ে", "gorom": "গরম",
        "gram": "গ্রাম", "ha": "হ্যাঁ", "hae": "হ্যাঁ", "hmm": "হুম", "hobe": "হবে", "hobena": "হবে না",
        "hocche": "হচ্ছে", "hoi": "হই", "hoilo": "হইলো", "hoise": "হইছে", "hoitese": "হইতেছে", "holo": "হলো",
        "hosse": "হচ্ছে", "hote": "হতে", "hoto": "হতো", "hoy": "হয়", "hoye": "হয়ে", "hoyeche": "হয়েছে",
        "hoyni": "হয়নি", "hoyto": "হয়তো", "hum": "হুম", "hya": "হ্যাঁ", "iccha": "ইচ্ছা", "icche": "ইচ্ছে",
        "ichchha": "ইচ্ছা", "ichha": "ইচ্ছা", "inshaallah": "ইনশাআল্লাহ", "inshallah": "ইনশাআল্লাহ", "issa": "ইচ্ছা",
        "ja": "যা", "jaba": "যাবা", "jabe": "যাবে", "jabo": "যাবো", "jacche": "যাচ্ছে", "jacchi": "যাচ্ছি",
        "jaccho": "যাচ্ছো", "jai": "যাই", "jaite": "যাইতে", "jaitesi": "যাইতেছি", "jamai": "জামাই",
        "janabo": "জানাবো", "jane": "জানে", "janen": "জানেন", "jani": "জানি", "janina": "জানি না", "janis": "জানিস",
        "jano": "জানো", "jao": "যাও", "jar": "যার", "jara": "যারা", "jasse": "যাচ্ছে", "jassi": "যাচ্ছি",
        "jay": "যায়", "je": "যে", "jemon": "যেমন", "jeno": "যেন", "jeta": "যেটা", "jete": "যেতে", "jno": "যেন",
        "jodi": "যদি", "jokhon": "যখন", "jol": "জল", "jonne": "জন্যে", "jonno": "জন্য", "joruri": "জরুরি",
        "jos": "জোস", "joss": "জোস", "kaaj": "কাজ", "kache": "কাছে", "kaj": "কাজ", "kake": "কাকে", "kal": "কাল",
        "kalke": "কালকে", "kar": "কার", "karon": "কারণ", "ke": "কে", "kemne": "কেমনে", "kemon": "কেমন",
        "kemonacho": "কেমন আছো", "keno": "কেন", "keu": "কেউ", "kew": "কেউ", "khaba": "খাবা", "khabar": "খাবার",
        "khabe": "খাবে", "khabo": "খাবো", "khai": "খাই", "khaisi": "খাইছি", "khaiso": "খাইছো", "khana": "খানা",
        "khao": "খাও", "khaowa": "খাওয়া", "kharap": "খারাপ", "khawa": "খাওয়া", "khay": "খায়", "khela": "খেলা",
        "khelam": "খেলাম", "khete": "খেতে", "kheyechi": "খেয়েছি", "kheyecho": "খেয়েছো", "khobor": "খবর",
        "khoma": "ক্ষমা", "khub": "খুব", "khulna": "খুলনা", "khushi": "খুশি", "khusi": "খুশি", "ki": "কি",
        "kibhabe": "কিভাবে", "kicchu": "কিছু", "kichhu": "কিছু", "kichu": "কিছু", "kii": "কী", "kintu": "কিন্তু",
        "kisu": "কিছু", "kivabe": "কিভাবে", "kkhoma": "ক্ষমা", "kmon": "কেমন", "kno": "কেন", "kobe": "কবে",
        "kokhon": "কখন", "kolkata": "কলকাতা", "kom": "কম", "kon": "কোন", "kono": "কোনো", "konokichu": "কোনোকিছু",
        "konta": "কোনটা", "korba": "করবা", "korbe": "করবে", "korben": "করবেন", "korbo": "করবো", "korche": "করছে",
        "korchi": "করছি", "korcho": "করছো", "kore": "করে", "koreche": "করেছে", "korechi": "করেছি",
        "korecho": "করেছো", "koren": "করেন", "kori": "করি", "korla": "করলা", "korlam": "করলাম", "korle": "করলে",
        "korlen": "করলেন", "korlo": "করলো", "koro": "করো", "korse": "করছে", "korsi": "করছি", "korso": "করছো",
        "kortaci": "করতেছি", "kortaso": "করতেছো", "korte": "করতে", "korteche": "করতেছে", "kortechi": "করতেছি",
        "kortecho": "করতেছো", "kortese": "করছে", "kortesi": "করছি", "koshto": "কষ্ট", "kosto": "কষ্ট",
        "kotha": "কথা", "kothai": "কোথায়", "kothay": "কোথায়", "kothin": "কঠিন", "koto": "কত", "kototuku": "কতটুকু",
        "lagbe": "লাগবে", "lagche": "লাগছে", "lage": "লাগে", "laglo": "লাগলো", "lagse": "লাগছে",
        "lagtese": "লাগতেছে", "likhbo": "লিখবো", "likhi": "লিখি", "likhte": "লিখতে", "lok": "লোক", "ma": "মা",
        "madam": "ম্যাডাম", "maf": "মাফ", "majhe": "মাঝে", "mama": "মামা", "manush": "মানুষ", "mash": "মাস",
        "mashallah": "মাশাআল্লাহ", "meye": "মেয়ে", "minit": "মিনিট", "mitha": "মিথ্যা", "mittha": "মিথ্যা",
        "moja": "মজা", "mon": "মন", "mone": "মনে", "moto": "মতো", "na": "না", "naam": "নাম", "nah": "না",
        "nai": "নাই", "naki": "নাকি", "nam": "নাম", "nana": "নানা", "nani": "নানী", "nao": "নাও", "nei": "নেই",
        "nibo": "নিবো", "niche": "নিচে", "nilam": "নিলাম", "nise": "নিছে", "nite": "নিতে", "niye": "নিয়ে",
        "notun": "নতুন", "noy": "নয়", "o": "ও", "obosshoi": "অবশ্যই", "obossoi": "অবশ্যই", "oder": "ওদের",
        "oi": "ওই", "oita": "ওইটা", "oke": "ওকে", "okhane": "ওখানে", "onar": "ওনার", "onek": "অনেক", "or": "ওর",
        "ora": "ওরা", "orokom": "ওরকম", "osthir": "অস্থির", "ota": "ওটা", "pach": "পাঁচ", "pagol": "পাগল",
        "pani": "পানি", "parbo": "পারবো", "pare": "পারে", "pari": "পারি", "parina": "পারি না", "parlam": "পারলাম",
        "paro": "পারো", "parsi": "পারছি", "pochondo": "পছন্দ", "poisa": "পয়সা", "pora": "পড়া",
        "porashona": "পড়াশোনা", "porashuna": "পড়াশুনা", "porasona": "পড়াশোনা", "porbo": "পড়বো",
        "porchi": "পড়ছি", "pore": "পরে", "pori": "পড়ি", "porikha": "পরীক্ষা", "porikkha": "পরীক্ষা",
        "porshu": "পরশু", "porte": "পড়তে", "portesi": "পড়তেছি", "posondo": "পছন্দ", "pran": "প্রাণ",
        "projukti": "প্রযুক্তি", "proshno": "প্রশ্ন", "prothom": "প্রথম", "puran": "পুরান", "purono": "পুরনো",
        "raag": "রাগ", "raat": "রাত", "rag": "রাগ", "rajshahi": "রাজশাহী", "rasta": "রাস্তা", "rat": "রাত",
        "ratri": "রাত্রি", "re": "রে", "salam": "সালাম", "sat": "সাত", "sathe": "সাথে", "se": "সে", "sei": "সেই",
        "sekhane": "সেখানে", "sesh": "শেষ", "seta": "সেটা", "shathe": "সাথে", "she": "সে", "shei": "সেই",
        "shekhane": "সেখানে", "shesh": "শেষ", "sheta": "সেটা", "shob": "সব", "shobai": "সবাই", "shobkichu": "সবকিছু",
        "shobshomoy": "সবসময়", "shohoj": "সহজ", "shohor": "শহর", "shokal": "সকাল", "shomoy": "সময়", "shon": "শোন",
        "shondha": "সন্ধ্যা", "shondhay": "সন্ধ্যায়", "shonge": "সঙ্গে", "shono": "শোনো", "shopno": "স্বপ্ন",
        "shotti": "সত্যি", "shotyo": "সত্য", "shubhechha": "শুভেচ্ছা", "shubho": "শুভ", "shudhu": "শুধু",
        "shunchi": "শুনছি", "shundor": "সুন্দর", "shuno": "শুনো", "shuvechha": "শুভেচ্ছা", "shuvo": "শুভ",
        "silam": "ছিলাম", "silo": "ছিল", "sir": "স্যার", "sob": "সব", "sobai": "সবাই", "sobi": "ছবি",
        "sobkichu": "সবকিছু", "sobsomoy": "সবসময়", "sohoj": "সহজ", "sohor": "শহর", "sokal": "সকাল",
        "sokalbela": "সকালবেলা", "somoy": "সময়", "sondha": "সন্ধ্যা", "sondhay": "সন্ধ্যায়", "songe": "সঙ্গে",
        "sopno": "স্বপ্ন", "soto": "ছোট", "sotti": "সত্যি", "sotto": "সত্য", "srishti": "সৃষ্টি", "sristi": "সৃষ্টি",
        "subhechha": "শুভেচ্ছা", "subho": "শুভ", "sudhu": "শুধু", "sundor": "সুন্দর", "suno": "শুনো",
        "sylhet": "সিলেট", "tader": "তাদের", "tai": "তাই", "taka": "টাকা", "take": "তাকে", "tar": "তার",
        "tara": "তারা", "tarataari": "তাড়াতাড়ি", "taratari": "তাড়াতাড়ি", "temon": "তেমন", "tension": "টেনশন",
        "thakbo": "থাকবো", "thake": "থাকে", "thaki": "থাকি", "thako": "থাকো", "thakte": "থাকতে", "thanda": "ঠান্ডা",
        "theke": "থেকে", "thik": "ঠিক", "thikache": "ঠিক আছে", "tin": "তিন", "to": "তো", "tobe": "তবে",
        "toder": "তোদের", "toh": "তো", "toke": "তোকে", "tokhon": "তখন", "tomader": "তোমাদের", "tomake": "তোমাকে",
        "tomar": "তোমার", "tomay": "তোমায়", "tomra": "তোমরা", "tor": "তোর", "tora": "তোরা", "tui": "তুই",
        "tumi": "তুমি", "tw": "তো", "unar": "উনার", "unara": "উনারা", "uni": "উনি", "upore": "উপরে",
        "uttor": "উত্তর", "vabchi": "ভাবছি", "vabi": "ভাবি", "vai": "ভাই", "vaiya": "ভাইয়া", "valo": "ভালো",
        "valobasa": "ভালোবাসা", "valobashi": "ভালোবাসি", "valobasi": "ভালোবাসি", "vasha": "ভাষা", "vat": "ভাত",
        "vitore": "ভিতরে", "voy": "ভয়"
    ]

    /// English loanwords as Bangladeshis write them in Bengali script.
    static let loanwords: [String: String] = [
        "actually": "অ্যাকচুয়ালি", "already": "অলরেডি", "app": "অ্যাপ", "assignment": "অ্যাসাইনমেন্ট",
        "awesome": "অসাম", "bank": "ব্যাংক", "battery": "ব্যাটারি", "birthday": "বার্থডে", "boring": "বোরিং",
        "boss": "বস", "breakfast": "ব্রেকফাস্ট", "bro": "ব্রো", "bus": "বাস", "busy": "বিজি", "bye": "বাই",
        "call": "কল", "car": "কার", "charge": "চার্জ", "chill": "চিল", "class": "ক্লাস", "coffee": "কফি",
        "college": "কলেজ", "computer": "কম্পিউটার", "cool": "কুল", "dinner": "ডিনার", "doctor": "ডাক্তার",
        "email": "ইমেইল", "exam": "এক্সাম", "facebook": "ফেসবুক", "family": "ফ্যামিলি", "fan": "ফ্যান", "fb": "এফবি",
        "feel": "ফিল", "free": "ফ্রি", "friend": "ফ্রেন্ড", "friends": "ফ্রেন্ডস", "funny": "ফানি", "game": "গেম",
        "gift": "গিফট", "google": "গুগল", "hello": "হ্যালো", "hi": "হাই", "home": "হোম", "hospital": "হাসপাতাল",
        "hotel": "হোটেল", "internet": "ইন্টারনেট", "job": "জব", "just": "জাস্ট", "laptop": "ল্যাপটপ", "late": "লেট",
        "light": "লাইট", "link": "লিংক", "love": "লাভ", "lunch": "লাঞ্চ", "madam": "ম্যাডাম", "mail": "মেইল",
        "market": "মার্কেট", "match": "ম্যাচ", "meeting": "মিটিং", "message": "মেসেজ", "miss": "মিস",
        "mobile": "মোবাইল", "money": "মানি", "mood": "মুড", "movie": "মুভি", "msg": "মেসেজ", "net": "নেট",
        "nice": "নাইস", "office": "অফিস", "offline": "অফলাইন", "ok": "ওকে", "okay": "ওকে", "okk": "ওকে",
        "online": "অনলাইন", "party": "পার্টি", "phone": "ফোন", "photo": "ফটো", "plan": "প্ল্যান", "please": "প্লিজ",
        "pls": "প্লিজ", "plz": "প্লিজ", "post": "পোস্ট", "power": "পাওয়ার", "problem": "প্রবলেম",
        "project": "প্রজেক্ট", "really": "রিয়েলি", "reply": "রিপ্লাই", "restaurant": "রেস্টুরেন্ট",
        "result": "রেজাল্ট", "rickshaw": "রিকশা", "room": "রুম", "school": "স্কুল", "send": "সেন্ড",
        "shopping": "শপিং", "sir": "স্যার", "sorry": "সরি", "status": "স্ট্যাটাস", "story": "স্টোরি",
        "student": "স্টুডেন্ট", "sure": "শিওর", "tea": "টি", "teacher": "টিচার", "tension": "টেনশন", "test": "টেস্ট",
        "thank": "থ্যাংক", "thanks": "থ্যাংকস", "ticket": "টিকেট", "time": "টাইম", "tired": "টায়ার্ড",
        "university": "ইউনিভার্সিটি", "update": "আপডেট", "varsity": "ভার্সিটি", "video": "ভিডিও", "week": "উইক",
        "weekend": "উইকেন্ড", "whatsapp": "হোয়াটসঅ্যাপ", "wifi": "ওয়াইফাই", "youtube": "ইউটিউব"
    ]
}
