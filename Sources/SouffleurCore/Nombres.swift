import Foundation

/// Sur le prompteur, un nombre se lit en lettres, avec les chiffres entre parenthèses.
/// « 11% » devient « eleven percent (11%) », « 8 January » devient « the eighth of January (8 January) ».
public enum Nombres {
    private static let moisEn = "January|February|March|April|May|June|July|August|September|October|November|December"
    private static let ordinaux = ["", "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth",
                                   "eleventh", "twelfth", "thirteenth", "fourteenth", "fifteenth", "sixteenth", "seventeenth", "eighteenth",
                                   "nineteenth", "twentieth", "twenty-first", "twenty-second", "twenty-third", "twenty-fourth", "twenty-fifth",
                                   "twenty-sixth", "twenty-seventh", "twenty-eighth", "twenty-ninth", "thirtieth", "thirty-first"]

    private static func motif(_ l: String) -> NSRegularExpression {
        // Un code comme ISO 27001, PL-300 ou Gen2 n'est pas un nombre à dire.
        let avant = "(?<![\\p{L}\\d\\-/:.,])(?<![A-Z]{2} )"
        let entier = l == "en" ? "\\d{1,3}(?:,\\d{3})+|\\d+" : "\\d{1,3}(?:[ \\u00a0\\u202f]\\d{3})+|\\d+"
        let dec = l == "en" ? "\\.\\d+" : ",\\d+"
        let date = l == "en" ? "(?<jour>\\d{1,2}) (?<mois>\(moisEn))\\b|" : ""
        let s = avant + "(?:" + date
            + "(?<de>\\d+)\\s?[-–]\\s?(?<a>\\d+)(?![\\p{L}\\d])|"
            + "(?<dev>[£€$])?(?<ent>\(entier))(?<dec>\(dec))?(?<suf>\\s?%|\\s?€|\\s?£| ?k\\b)?(?![\\p{L}\\d])"
            + ")"
        return try! NSRegularExpression(pattern: s)
    }
    private static let motifs: [String: NSRegularExpression] = ["en": motif("en"), "fr": motif("fr")]

    private static func mots(_ n: Int, _ l: String) -> String {
        let f = NumberFormatter()
        f.numberStyle = .spellOut
        f.locale = Locale(identifier: l == "en" ? "en_GB" : "fr_FR")
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }

    private static func annee(_ n: Int) -> String? {
        guard (1900...2099).contains(n), !(2000...2009).contains(n) else { return nil }
        let h = n / 100, b = n % 100
        if b == 0 { return mots(h, "en") + " hundred" }
        return mots(h, "en") + " " + (b < 10 ? "oh " + mots(b, "en") : mots(b, "en"))
    }

    /// Le français et l'anglais seulement : dans une autre langue, le texte reste tel quel.
    public static func enLettres(_ texte: String, langue: Lang) -> String {
        let l = langue.code
        guard let re = motifs[l] else { return texte }
        let ns = texte as NSString
        var sortie = ""
        var pos = 0
        for m in re.matches(in: texte, range: NSRange(location: 0, length: ns.length)) {
            sortie += ns.substring(with: NSRange(location: pos, length: m.range.location - pos))
            pos = m.range.location + m.range.length
            let brut = ns.substring(with: m.range)
            func g(_ nom: String) -> String? {
                let r = m.range(withName: nom)
                return r.location == NSNotFound ? nil : ns.substring(with: r)
            }
            if let j = g("jour"), let mo = g("mois"), let d = Int(j), (1...31).contains(d) {
                sortie += "the \(ordinaux[d]) of \(mo) (\(brut))"
            } else if let de = g("de").flatMap(Int.init), let a = g("a").flatMap(Int.init) {
                sortie += mots(de, l) + (l == "en" ? " to " : " à ") + mots(a, l) + " (\(brut))"
            } else if let e = g("ent") {
                let chiffres = e.filter(\.isNumber)
                guard let n = Int(chiffres) else { sortie += brut; continue }
                var dit: String
                let suf = g("suf")?.trimmingCharacters(in: .whitespaces) ?? ""
                if l == "en", g("dev") == nil, suf.isEmpty, g("dec") == nil, chiffres.count == 4, let y = annee(n) {
                    dit = y
                } else {
                    dit = mots(n, l)
                }
                if let d = g("dec") {
                    let ch = d.dropFirst().compactMap { Int(String($0)) }.map { mots($0, l) }.joined(separator: " ")
                    dit += (l == "en" ? " point " : " virgule ") + ch
                }
                switch suf {
                case "%": dit += l == "en" ? " percent" : " pour cent"
                case "k": dit += l == "en" ? " thousand" : " mille"
                default: break
                }
                let devise = g("dev") ?? (suf == "€" || suf == "£" ? suf : nil)
                if let devise {
                    let pluriel = n != 1 || g("dec") != nil
                    switch devise {
                    case "£": dit += l == "en" ? (pluriel ? " pounds" : " pound") : (pluriel ? " livres" : " livre")
                    case "€": dit += pluriel ? " euros" : " euro"
                    case "$": dit += pluriel ? " dollars" : " dollar"
                    default: break
                    }
                }
                sortie += dit + " (\(brut.trimmingCharacters(in: .whitespaces)))"
            } else {
                sortie += brut
            }
        }
        sortie += ns.substring(from: pos)
        return sortie
    }
}
