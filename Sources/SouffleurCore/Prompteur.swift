import Foundation
import NaturalLanguage

/// Mise en lignes pour la lecture à voix haute : une ligne par groupe de souffle.
public enum Prompteur {
    // Seules les conjonctions ouvrent une nouvelle ligne : couper avant « to » ou « of » casse la voix.
    static func charnieres(_ l: Lang) -> Set<String> { Langues.mots(l).charnieres }

    /// Une phrase par bloc, puis une ligne par groupe de souffle dans la phrase.
    /// Sources : groupes de 3 à 7 mots coupés aux pauses naturelles, espace entre les blocs.
    public static func blocs(_ texte: String, langue: Lang, mots maxMots: Int = 7) -> [[String]] {
        var phrases: [String] = []
        var cur = ""
        var parentheses = 0
        let cs = Array(texte)
        for (i, c) in cs.enumerated() {
            cur.append(c)
            if c == "(" { parentheses += 1 }
            if c == ")" { parentheses = max(0, parentheses - 1) }
            let suivant = i + 1 < cs.count ? cs[i + 1] : " "
            if ".?!".contains(c), parentheses == 0, suivant == " " || i + 1 == cs.count {
                let t = cur.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { phrases.append(t) }
                cur = ""
            }
        }
        let fin = cur.trimmingCharacters(in: .whitespaces)
        if !fin.isEmpty { phrases.append(fin) }
        return phrases.map { lignes($0, langue: langue, mots: maxMots) }
    }

    public static func lignes(_ texte: String, langue: Lang, mots maxMots: Int = 7) -> [String] {
        var morceaux: [String] = []
        var cur = ""
        for c in texte {
            cur.append(c)
            if ".?!;,".contains(c), cur.filter({ $0 == "(" }).count == cur.filter({ $0 == ")" }).count {
                let t = cur.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty { morceaux.append(t) }
                cur = ""
            }
        }
        let fin = cur.trimmingCharacters(in: .whitespaces)
        if !fin.isEmpty { morceaux.append(fin) }

        // Les nombres écrits avec une virgule ou un point restent entiers.
        var recolles: [String] = []
        for m in morceaux {
            if let d = recolles.last, let a = d.last, a == "." || a == ",", a != "!" ,
               let avant = d.dropLast().last, avant.isNumber, let apres = m.first, apres.isNumber {
                recolles[recolles.count - 1] = d + m
            } else {
                recolles.append(m)
            }
        }

        var lignes: [String] = []
        for m in recolles { lignes += couper(m, langue: langue, maxMots: maxMots) }

        var res: [String] = []
        for l in lignes {
            let n = l.split(separator: " ").count
            if n <= 2, let d = res.last, d.split(separator: " ").count + n <= maxMots + 1, !d.hasSuffix(".") , !d.hasSuffix("?") {
                res[res.count - 1] = d + " " + l
            } else {
                res.append(l)
            }
        }
        return res
    }

    /// Une ligne de mots-clés par phrase, pour parler avec ses mots au lieu de lire.
    public static func reperes(_ texte: String, langue: Lang) -> [String] {
        var phrases: [String] = []
        texte.enumerateSubstrings(in: texte.startIndex..., options: .bySentences) { s, _, _, _ in
            if let s, !s.trimmingCharacters(in: .whitespaces).isEmpty { phrases.append(s) }
        }
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        return phrases.map { p in
            tagger.string = p
            tagger.setLanguage(Langues.nl(langue), range: p.startIndex..<p.endIndex)
            var mots: [String] = []
            tagger.enumerateTags(in: p.startIndex..<p.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, r in
                if tag == .noun || tag == .number || tag == .otherWord { mots.append(String(p[r])) }
                return mots.count < 4
            }
            return mots.isEmpty ? String(p.prefix(28)) : mots.joined(separator: " · ")
        }
    }

    private static func couper(_ s: String, langue: Lang, maxMots: Int) -> [String] {
        let mots = s.split(separator: " ").map(String.init)
        guard mots.count > maxMots else { return [s] }
        let milieu = mots.count / 2
        let ch = charnieres(langue)
        var meilleur: Int?
        var dedans = 0
        for i in 0..<mots.count {
            dedans += mots[i].filter { $0 == "(" }.count - mots[i].filter { $0 == ")" }.count
            guard i >= 2, i < mots.count - 1, dedans == 0 || mots[i].hasPrefix("(") else { continue }
            if mots[i].hasPrefix("(") { continue }
            if ch.contains(Texte.plier(mots[i])) {
                if meilleur == nil || abs(i - milieu) < abs(meilleur! - milieu) { meilleur = i }
            }
        }
        // Sans conjonction, la coupe tombe au milieu, jamais dans une parenthèse ni juste avant.
        var valides: [Int] = []
        var prof = 0
        for (k, m) in mots.enumerated() {
            if k >= 2, k <= mots.count - 2, prof == 0, !m.hasPrefix("(") { valides.append(k) }
            prof += m.filter { $0 == "(" }.count - m.filter { $0 == ")" }.count
        }
        guard let repli = valides.min(by: { abs($0 - milieu) < abs($1 - milieu) }) ?? meilleur else { return [s] }
        let i = meilleur ?? repli
        return couper(mots[..<i].joined(separator: " "), langue: langue, maxMots: maxMots)
            + couper(mots[i...].joined(separator: " "), langue: langue, maxMots: maxMots)
    }
}

/// Mots difficiles, lus depuis un fichier « mot = prononciation ».
public struct Prononciation: Sendable {
    public var table: [(mot: String, cle: [String], son: String)] = []

    public init(url: URL?) {
        guard let url, let t = try? String(contentsOf: url, encoding: .utf8) else { return }
        for l in t.components(separatedBy: "\n") where !l.hasPrefix("#") {
            let p = l.components(separatedBy: " = ")
            guard p.count == 2 else { continue }
            let mot = p[0].trimmingCharacters(in: .whitespaces)
            table.append((mot, Texte.mots(mot), p[1].trimmingCharacters(in: .whitespaces)))
        }
    }

    public func dans(_ texte: String, limite: Int = 3) -> [(mot: String, son: String)] {
        let mots = Texte.mots(texte)
        var res: [(mot: String, son: String)] = []
        for e in table where res.count < limite {
            guard !e.cle.isEmpty, mots.count >= e.cle.count else { continue }
            for i in 0...(mots.count - e.cle.count) where Array(mots[i..<(i + e.cle.count)]) == e.cle {
                res.append((e.mot, e.son))
                break
            }
        }
        return res
    }
}

/// Mots techniques du call et leur définition courte, lus depuis un fichier « terme = définition ».
/// Les variantes d'un terme se séparent par « | ». La recherche se fait sur les racines, pour les pluriels.
public struct Lexique: Sendable {
    public var table: [(mot: String, cle: [String], sens: String)] = []

    public init(url: URL?) {
        guard let url, let t = try? String(contentsOf: url, encoding: .utf8) else { return }
        for l in t.components(separatedBy: "\n") where !l.hasPrefix("#") {
            let p = l.components(separatedBy: " = ")
            guard p.count == 2 else { continue }
            let formes = p[0].components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard let titre = formes.first else { continue }
            for f in formes {
                let cle = Texte.mots(f).map(Texte.racine)
                if !cle.isEmpty { table.append((titre, cle, p[1].trimmingCharacters(in: .whitespaces))) }
            }
        }
        // Les termes les plus longs d'abord : « price elasticity » passe avant « elasticity ».
        table.sort { $0.cle.count > $1.cle.count }
    }

    public func dans(_ texte: String, limite: Int = 2) -> [(mot: String, sens: String)] {
        let mots = Texte.mots(texte).map(Texte.racine)
        var pris = Set<Int>()
        var vus = Set<String>()
        var res: [(mot: String, sens: String, position: Int)] = []
        for e in table where !vus.contains(e.mot) {
            guard mots.count >= e.cle.count else { continue }
            for i in 0...(mots.count - e.cle.count) where Array(mots[i..<(i + e.cle.count)]) == e.cle {
                let r = Set(i..<(i + e.cle.count))
                guard r.isDisjoint(with: pris) else { continue }
                pris.formUnion(r)
                vus.insert(e.mot)
                res.append((e.mot, e.sens, i))
                break
            }
        }
        // Les derniers termes prononcés d'abord : ce sont ceux que tu viens d'entendre.
        return res.sorted { $0.position > $1.position }.prefix(limite).map { ($0.mot, $0.sens) }
    }
}

/// Suit la lecture à voix haute et dit où tu en es dans le texte.
public struct SuiviVoix: Sendable {
    let mots: [String]
    let debuts: [Int]
    public private(set) var position = 0

    public init(lignes: [String]) {
        var m: [String] = []
        var d: [Int] = []
        for l in lignes {
            d.append(m.count)
            m += Texte.mots(l)
        }
        mots = m
        debuts = d
    }

    public mutating func entendu(_ texte: String) -> Int {
        for t in Texte.mots(texte).suffix(8) {
            var j = position
            let fin = min(mots.count, position + 5)
            while j < fin {
                if mots[j] == t { position = j + 1; break }
                j += 1
            }
        }
        var ligne = 0
        for (i, d) in debuts.enumerated() where position >= d { ligne = i }
        return ligne
    }
}
