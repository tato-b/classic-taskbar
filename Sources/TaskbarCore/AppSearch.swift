import Foundation

/// An app in the Start menu list.
public struct AppEntry: Equatable, Hashable, Sendable {
    public var name: String
    public var path: String
    public var bundleID: String?

    public init(name: String, path: String, bundleID: String?) {
        self.name = name
        self.path = path
        self.bundleID = bundleID
    }
}

public struct AppSection: Equatable, Sendable {
    public var letter: String
    public var apps: [AppEntry]
}

public enum AppCatalogLogic {
    /// The folders the Start menu scans, in priority order (first wins on duplicates).
    public static func searchRoots(home: String) -> [String] {
        ["/Applications", "/System/Applications", "/System/Applications/Utilities",
         "/Applications/Utilities", home + "/Applications"]
    }

    /// Removes duplicate apps (same bundle ID, or same path) keeping the first one seen.
    public static func dedupe(_ entries: [AppEntry]) -> [AppEntry] {
        var seen = Set<String>()
        var out: [AppEntry] = []
        for e in entries {
            let key = e.bundleID.map { "b:" + $0.lowercased() } ?? "p:" + e.path
            if seen.insert(key).inserted { out.append(e) }
        }
        return out
    }

    /// The letter header for an app name: "#" for digits and symbols, A–Z for Latin names
    /// (accents folded), otherwise the uppercased first character.
    public static func letter(for name: String) -> String {
        guard let first = name.trimmingCharacters(in: .whitespaces).first else { return "#" }
        let folded = String(first).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).uppercased()
        guard let scalar = folded.unicodeScalars.first else { return "#" }
        if ("A"..."Z").contains(String(scalar)) && folded.count == 1 { return folded }
        if CharacterSet.letters.contains(scalar) { return String(first).uppercased() }
        return "#"
    }

    /// Alphabetical sections: "#" first, then A–Z, then other scripts.
    public static func sections(_ entries: [AppEntry]) -> [AppSection] {
        let sorted = entries.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var groups: [String: [AppEntry]] = [:]
        for e in sorted { groups[letter(for: e.name), default: []].append(e) }
        func rank(_ l: String) -> (Int, String) {
            if l == "#" { return (0, l) }
            if l.count == 1, ("A"..."Z").contains(l) { return (1, l) }
            return (2, l)
        }
        return groups.keys.sorted { rank($0) < rank($1) }.map { AppSection(letter: $0, apps: groups[$0]!) }
    }
}

public enum AppSearch {
    /// Scores how well `name` matches `query`; lower is better, nil means no match.
    /// 0 exact, 1 prefix, 2 word prefix, 3 initials, 4 substring, 5 subsequence.
    public static func score(name: String, query: String) -> Int? {
        let q = normalize(query)
        guard !q.isEmpty else { return nil }
        let n = normalize(name)
        if n == q { return 0 }
        if n.hasPrefix(q) { return 1 }
        let words = n.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        if words.contains(where: { $0.hasPrefix(q) }) { return 2 }
        let initials = String(words.compactMap(\.first))
        if q.count >= 2, initials.hasPrefix(q) { return 3 }
        if n.contains(q) { return 4 }
        if isSubsequence(q, of: n) { return 5 }
        return nil
    }

    /// Matching apps, best first; ties go to the shorter name, then alphabetical.
    /// Loose subsequence matches only appear when nothing matches more directly.
    public static func rank(query: String, entries: [AppEntry]) -> [AppEntry] {
        var scored: [(AppEntry, Int)] = entries.compactMap { e in
            guard let s = score(name: e.name, query: query) else { return nil }
            return (e, s)
        }
        if scored.contains(where: { $0.1 < 5 }) { scored.removeAll { $0.1 == 5 } }
        return scored.sorted { a, b in
            if a.1 != b.1 { return a.1 < b.1 }
            if a.0.name.count != b.0.name.count { return a.0.name.count < b.0.name.count }
            return a.0.name.localizedStandardCompare(b.0.name) == .orderedAscending
        }.map(\.0)
    }

    static func normalize(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func isSubsequence(_ needle: String, of hay: String) -> Bool {
        var it = hay.makeIterator()
        for c in needle where c != " " {
            var found = false
            while let h = it.next() { if h == c { found = true; break } }
            if !found { return false }
        }
        return true
    }
}
