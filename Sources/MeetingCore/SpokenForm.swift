import Foundation

/// The recognizer writes what it hears: "nhóm 12" becomes "nhóm mười hai" and "dự án B" becomes "dự án bê".
/// This lists the ways a written phrase may come out, without diacritics.
enum SpokenForm {
    private static let digits = ["không", "một", "hai", "ba", "bốn", "năm", "sáu", "bảy", "tám", "chín"]
    private static let letters: [String: [String]] = [
        "b": ["bê", "bờ", "bi"], "c": ["xê", "cê", "cờ", "si"], "d": ["đê", "dê", "đờ", "dờ", "đi"], "đ": ["đê", "đờ"], "e": ["ê"],
        "f": ["ép", "ép phờ", "phờ"], "g": ["gờ", "giê", "gi"], "h": ["hát", "hờ", "hắt"], "i": ["y"], "j": ["di", "gi"], "k": ["ka", "ca", "cờ", "kây"],
        "l": ["lờ", "eo", "en lờ"], "m": ["mờ", "em", "em mờ"], "n": ["nờ", "en", "en nờ"], "p": ["pê", "pờ", "pi"], "q": ["quy", "cu", "kiu"],
        "r": ["rờ", "e rờ", "a"], "s": ["sờ", "ét", "ét sờ"], "t": ["tê", "tờ", "ti"], "v": ["vê", "vờ", "vi"], "x": ["xờ", "ích", "ích xì"],
        "y": ["i", "y dài", "oai"], "z": ["dét", "giét"],
    ]

    static func number(_ n: Int) -> String {
        if n < 10 { return digits[n] }
        if n < 100 {
            let (tens, ones) = (n / 10, n % 10)
            let head = tens == 1 ? "mười" : digits[tens] + " mươi"
            return ones == 0 ? head : head + " " + (ones == 1 && tens > 1 ? "mốt" : ones == 5 ? "lăm" : digits[ones])
        }
        if n < 1000 {
            let rest = n % 100
            return digits[n / 100] + " trăm" + (rest == 0 ? "" : (rest < 10 ? " lẻ " : " ") + number(rest))
        }
        let rest = n % 1000
        return number(n / 1000) + " nghìn" + (rest == 0 ? "" : (rest < 100 ? " không trăm " : " ") + number(rest))
    }

    /// Every spoken variant of a phrase, as folded words.
    static func variants(_ phrase: String) -> [[String]] {
        var all: [[String]] = [[]]
        for part in split(phrase) {
            var options = [part]
            if let n = Int(part) {
                options = part.count <= 6 ? [number(n)] : []
                if n >= 20, n < 100, n % 10 != 0 { options.append(number(n).replacingOccurrences(of: " mươi", with: "")) } // "sáu lăm"
                options.append(part.compactMap { $0.wholeNumberValue.map { digits[$0] } }.joined(separator: " "))
            } else if part.count == 1 {
                options += letters[part] ?? []
            }
            let words = Set(options.map { $0.split(separator: " ").map { NameMatcher.fold(String($0)) } })
            all = all.flatMap { head in words.map { head + $0 } }
            if all.count > 200 { all = Array(all.prefix(200)) }
        }
        return Array(Set(all)).filter { !$0.isEmpty }
    }

    /// What was heard, as folded words. Digits are spelled out in case the recognizer ever writes them.
    static func heard(_ text: String) -> [String] {
        split(text).flatMap { part in
            (Int(part).map { $0 < 1_000_000 ? number($0) : part } ?? part).split(separator: " ").map { NameMatcher.fold(String($0)) }
        }
    }

    /// Words, with letters and digits apart: "K65" is said as two things.
    private static func split(_ text: String) -> [String] {
        NameMatcher.tokens(text).flatMap { word -> [String] in
            word.reduce(into: [String]()) { parts, c in
                if let last = parts.last?.last, last.isNumber == c.isNumber { parts[parts.count - 1].append(c) } else { parts.append(String(c)) }
            }
        }
    }
}
