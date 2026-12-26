import Foundation

public enum MatchLevel: Int, Comparable {
    /// Only something that sounds like the name; ask Codex before disturbing the user.
    case possible = 1
    /// The name or group is there, but maybe nobody is asking the user anything. Alert at once, let Codex judge after.
    case mentioned = 2
    /// The wording addresses the user; alert and turn the Zoom sound on.
    case called = 3
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
}

public struct NameMatcher {
    private let names: [[String]]
    private let soundAlikes: [[String]]
    /// Full ways to call the user that contain the name, like "Khang nhóm 12".
    private let titles: [[String]]
    /// Groups on their own, like "nhóm 12".
    private let teams: [[String]]
    /// Groups of one ordinary word, like "tin", which is also part of "thông tin".
    private let looseTeams: Set<String>

    public init(config: Config) {
        func prepare(_ list: [String]) -> [[String]] { list.map(Self.tokens).filter { !$0.isEmpty } }
        names = prepare(config.names).sorted { $0.count > $1.count }
        soundAlikes = prepare(config.soundAlikes)
        var titles: [[String]] = [], teams: [[String]] = [], looseTeams: Set<String> = []
        for entry in config.teams {
            let words = Self.tokens(entry)
            guard let name = names.first(where: { !Self.positions(of: $0, in: words).isEmpty }) else {
                if words.count == 1, words[0].count > 1, words[0].allSatisfy(\.isLetter) {
                    looseTeams.insert(words[0])
                } else {
                    teams += SpokenForm.variants(entry)
                }
                continue
            }
            let at = Self.positions(of: name, in: words)[0]
            let rest = Array(words[..<at] + words[(at + name.count)...])
            guard !rest.isEmpty else { continue } // Already in the list of names.
            titles += SpokenForm.variants(entry)
            // "nhóm 12 lên trình bày" also means the user. One word alone, like "design", is said too often.
            if rest.count > 1 { teams += SpokenForm.variants(rest.joined(separator: " ")) }
        }
        func words(_ list: [String]) -> Set<String> { Set(list.flatMap(Self.tokens)) }
        after = words(config.wordsAfter)
        afterInQuestion = words(config.wordsAfterInQuestion)
        before = words(config.wordsBefore)
        notAfter = words(config.wordsNotAfter)
        self.titles = titles
        self.teams = teams
        self.looseTeams = looseTeams
    }

    // Words right after the name that turn it into an address: "Khang ơi", "Khang nghĩ sao".
    private let after: Set<String>
    // These also fit talk about a third person ("Khang đang làm phần đó"), so they need a question as well.
    private let afterInQuestion: Set<String>
    // Words shortly before the name: "mời Khang", "nhờ em Khang".
    private let before: Set<String>
    private static let honorifics: Set<String> = ["anh", "em", "bạn", "chị", "chú", "cậu", "ông", "thằng", "a", "e", "mr", "minh"]
    // "Khang bên đội khác", "khang trang": more likely about someone or something else.
    private let notAfter: Set<String>

    // The recognizer writes no question marks, so look at the wording instead.
    private static let questionEnds: Set<String> = ["không", "chưa", "gì", "nào", "sao", "đâu", "ai", "mấy", "à"]
    private static let trailing: Set<String> = ["ạ", "em", "anh", "chị", "bạn", "vậy", "thế", "nhỉ", "hả", "nha", "nhé", "ta", "đấy", "đó", "rồi"]
    private static let questionPhrases = [["khi", "nào"], ["bao", "giờ"], ["bao", "nhiêu"], ["bao", "lâu"], ["thế", "nào"], ["đến", "đâu"], ["tại", "sao"], ["vì", "sao"]]

    static func soundsLikeQuestion(_ words: [String]) -> Bool {
        if questionPhrases.contains(where: { !positions(of: $0, in: words).isEmpty }) { return true }
        if let last = words.last, last == "nhỉ" || last == "hả" { return true }
        guard let end = words.last(where: { !trailing.contains($0) }) else { return false }
        return questionEnds.contains(end)
    }

    public func match(_ text: String) -> MatchLevel? {
        let words = Self.tokens(text)
        let question = text.contains("?") || Self.soundsLikeQuestion(words)
        var best: MatchLevel?
        func raise(_ level: MatchLevel) { best = max(best ?? level, level) }

        for name in names {
            for i in Self.positions(of: name, in: words) {
                let next = i + name.count < words.count ? words[i + name.count] : nil
                if next == "trang" { raise(.possible); continue } // "khang trang" is an adjective.
                raise(isAddress(words, at: i, length: name.count, question: question) ? .called : .mentioned)
            }
        }

        let heard = SpokenForm.heard(text)
        if titles.contains(where: { !Self.positions(of: $0, in: heard).isEmpty }) { raise(.called) }
        for team in teams {
            for i in Self.positions(of: team, in: heard) {
                // `heard` lines up with `words` unless the text has digits, which only blurs this guess.
                raise(heard.count == words.count && isAddress(words, at: i, length: team.count, question: question) ? .called : .mentioned)
            }
        }
        for i in words.indices where looseTeams.contains(words[i]) {
            raise(isAddress(words, at: i, length: 1, question: false) ? .mentioned : .possible)
        }
        for alike in soundAlikes where best == nil || best == .possible {
            for i in Self.positions(of: alike, in: words) {
                if words[i] == "khăn", i > 0, words[i - 1] == "khó" { continue } // "khó khăn" is far too common.
                raise(isAddress(words, at: i, length: alike.count, question: question) ? .called : .possible)
            }
        }
        return best
    }

    private func isAddress(_ words: [String], at index: Int, length: Int, question: Bool) -> Bool {
        let next = index + length < words.count ? words[index + length] : nil
        if let next, notAfter.contains(next) { return false }
        if let next, after.contains(next) || (question && afterInQuestion.contains(next)) { return true }
        if words[(index + length)...].prefix(5).contains("ơi") { return true } // "Khang nhóm hai ơi"
        var i = index - 1
        while i >= 0, Self.honorifics.contains(words[i]) { i -= 1 }
        return i >= 0 && before.contains(words[i])
    }

    static func positions(of needle: [String], in words: [String]) -> [Int] {
        guard needle.count <= words.count else { return [] }
        return (0...(words.count - needle.count)).filter { Array(words[$0..<($0 + needle.count)]) == needle }
    }

    static func tokens(_ text: String) -> [String] {
        text.precomposedStringWithCanonicalMapping.lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }

    static func fold(_ word: String) -> String {
        word.replacingOccurrences(of: "đ", with: "d").folding(options: .diacriticInsensitive, locale: nil)
    }
}
