import Foundation

public enum Texte {
    /// Les mots vides des deux langues du profil, voir `MotsLangue`.
    static let vides: Set<String> = Langues.tous(\.vides)

    public static func plier(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .replacingOccurrences(of: "œ", with: "oe")
    }

    public static func mots(_ s: String) -> [String] {
        plier(s).split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    public static func racine(_ m: String) -> String {
        var s = m
        guard s.count > 3, !s.allSatisfy({ $0.isNumber }) else { return s }
        if s.hasSuffix("eaux") { s.removeLast(1) }
        else if s.hasSuffix("aux"), s.count > 5 { s.removeLast(2); s += "l" }
        else if s.hasSuffix("ies"), s.count > 5 { s.removeLast(3); s += "y" }
        else if s.hasSuffix("ss") {}
        else if s.hasSuffix("s") || s.hasSuffix("x") { s.removeLast() }
        if s.hasSuffix("ing"), s.count > 6 { s.removeLast(3) }
        else if s.hasSuffix("ed"), s.count > 5 { s.removeLast(2) }
        else if s.hasSuffix("er"), s.count > 5 { s.removeLast(2) }
        if s.hasSuffix("e"), s.count > 4 { s.removeLast() }
        return s
    }

    public static func termes(_ s: String) -> [String] {
        mots(s).filter { !vides.contains($0) }.map(racine)
    }

    /// Distance de Damerau-Levenshtein, pour tolérer les fautes de frappe.
    public static func distance(_ a: [Character], _ b: [Character], limite: Int) -> Int {
        if abs(a.count - b.count) > limite { return limite + 1 }
        if a.isEmpty || b.isEmpty { return Swift.max(a.count, b.count) }
        var pp: [Int] = []
        var p = Array(0...b.count)
        for i in 1...a.count {
            var c = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                c[j] = Swift.min(p[j] + 1, c[j - 1] + 1, p[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { c[j] = Swift.min(c[j], pp[j - 2] + 1) }
            }
            pp = p
            p = c
        }
        return p[b.count]
    }
}
