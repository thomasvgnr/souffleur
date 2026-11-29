import Foundation
import NaturalLanguage

public struct Resultat: Sendable {
    public let id: String
    public let score: Double
    public let couverture: Double
    public init(id: String, score: Double, couverture: Double) {
        self.id = id
        self.score = score
        self.couverture = couverture
    }
}

/// Recherche locale dans l'arbre. Rien ne quitte le Mac.
public final class Moteur: @unchecked Sendable {
    public let arbre: Arbre
    nonisolated(unsafe) public static var poidsSens = Double(ProcessInfo.processInfo.environment["SOUFFLEUR_SENS"] ?? "") ?? 0.5

    private struct Doc { let id: String; var tf: [Int: Double] = [:]; var longueur = 0.0 }
    private var vocab: [String: Int] = [:]
    private var termes: [String] = []
    private var docs: [Doc] = []
    private var postings: [[(doc: Int, tf: Double)]] = []
    private var idf: [Double] = []
    private var moyenne = 1.0
    private var indexDoc: [String: Int] = [:]
    private let verrou = NSLock()
    private var sens: Sens?
    private var matrices: [Lang: Sens.Matrice] = [:]
    public var sensPret: Bool { verrou.withLock { sens != nil } }

    public init(arbre: Arbre) {
        self.arbre = arbre
        indexer()
    }

    private func ajouter(_ texte: String, poids: Double, doc: inout Doc) {
        for t in Texte.termes(texte) {
            let id: Int
            if let i = vocab[t] { id = i } else {
                id = termes.count
                vocab[t] = id
                termes.append(t)
            }
            doc.tf[id, default: 0] += poids
            doc.longueur += poids
        }
    }

    private func indexer() {
        let titres = Dictionary(uniqueKeysWithValues: arbre.branches.map { ($0.id, $0.titre) })
        for b in arbre.branches {
            for id in b.ids {
                guard let n = arbre.noeuds[id] else { continue }
                var d = Doc(id: id)
                ajouter(n.mots.joined(separator: " "), poids: 3, doc: &d)
                ajouter(n.q.maison + " " + n.q.etrangere, poids: 2.5, doc: &d)
                for r in n.r { ajouter(r.maison + " " + r.etrangere, poids: 1, doc: &d) }
                if let p = n.p { ajouter(p.maison + " " + p.etrangere, poids: 0.6, doc: &d) }
                for v in n.variantes.values.joined() { ajouter(v, poids: 0.8, doc: &d) }
                if let t = titres[b.id] { ajouter(t.maison + " " + t.etrangere, poids: 0.3, doc: &d) }
                indexDoc[id] = docs.count
                docs.append(d)
            }
        }
        postings = Array(repeating: [], count: termes.count)
        var somme = 0.0
        for (i, d) in docs.enumerated() {
            somme += d.longueur
            for (t, f) in d.tf { postings[t].append((i, f)) }
        }
        moyenne = max(1, somme / Double(max(1, docs.count)))
        let total = Double(docs.count)
        idf = postings.map { log(1 + (total - Double($0.count) + 0.5) / (Double($0.count) + 0.5)) }

    }

    /// Charge le modèle de sens d'Apple. Quelques secondes la première fois, puis le cache suffit.
    public func chargerSens() {
        guard let s = Sens() else { return }
        let textes = docs.compactMap { arbre.noeuds[$0.id] }
        let m = s.matrices(textes)
        verrou.withLock {
            sens = s
            matrices = m
        }
    }

    public static func langue(de texte: String) -> Lang {
        let r = NLLanguageRecognizer()
        r.languageConstraints = [Langues.nl(.maison), Langues.nl(.etrangere)]
        r.processString(texte)
        return r.dominantLanguage == Langues.nl(.maison) ? .maison : .etrangere
    }

    /// Les termes de l'index qui correspondent à un mot de la requête.
    private func correspondances(_ t: String, saisie: Bool) -> [(id: Int, poids: Double)] {
        if let i = vocab[t] {
            var res = [(id: i, poids: 1.0)]
            if saisie, t.count >= 2 {
                for (terme, j) in vocab where j != i && terme.hasPrefix(t) { res.append((j, 0.6)) }
            }
            return res
        }
        if saisie, t.count >= 2 {
            let p = vocab.filter { $0.key.hasPrefix(t) }.map { (id: $0.value, poids: 0.8) }
            if !p.isEmpty { return p }
        }
        guard t.count >= 5 else { return [] }
        let limite = t.count >= 8 ? 2 : 1
        let a = Array(t)
        var res: [(id: Int, poids: Double)] = []
        for (terme, j) in vocab where abs(terme.count - t.count) <= limite {
            if Texte.distance(a, Array(terme), limite: limite) <= limite { res.append((j, 0.6)) }
        }
        return res
    }

    public func chercher(_ requete: String, courant: String? = nil, saisie: Bool = false, limite: Int = 8) -> [Resultat] {
        var toks = Texte.termes(requete)
        if toks.isEmpty { toks = Texte.mots(requete).map(Texte.racine) }
        toks = Array(NSOrderedSet(array: toks)) as? [String] ?? toks
        guard !toks.isEmpty else { return [] }

        let k1 = 1.2, b = 0.35
        var scores = Array(repeating: 0.0, count: docs.count)
        var touche = Array(repeating: 0.0, count: docs.count)
        var totalIdf = 0.0
        for t in toks {
            let cors = correspondances(t, saisie: saisie)
            guard !cors.isEmpty else { totalIdf += 2; continue }
            let poidsTerme = cors.map { idf[$0.id] }.max() ?? 0
            totalIdf += poidsTerme
            var vus = Set<Int>()
            for c in cors {
                for (d, f) in postings[c.id] {
                    let denom = f + k1 * (1 - b + b * docs[d].longueur / moyenne)
                    scores[d] += idf[c.id] * c.poids * f * (k1 + 1) / denom
                    if vus.insert(d).inserted { touche[d] += poidsTerme }
                }
            }
        }

        let maxScore = scores.max() ?? 0
        var cands: [(i: Int, s: Double, c: Double)] = []
        for i in docs.indices where scores[i] > 0 {
            let c = totalIdf > 0 ? touche[i] / totalIdf : 0
            cands.append((i, scores[i] / max(maxScore, 0.0001) * (0.45 + 0.55 * c), c))
        }

        // Le sens de la phrase aide quand les mots diffèrent de ceux de la question.
        let l = Moteur.langue(de: requete)
        let (s, matrice) = verrou.withLock { (sens, matrices[l]) }
        if let s, let matrice, toks.count >= 2, let q = s.vecteur(requete, l) {
            let sims = matrice.similarites(q)
            let moy = sims.reduce(0, +) / Double(max(sims.count, 1))
            let var2 = sims.reduce(0) { $0 + ($1 - moy) * ($1 - moy) } / Double(max(sims.count, 1))
            let ecart = max(sqrt(var2), 1e-6)
            var deja = Set(cands.map(\.i))
            for i in sims.indices.sorted(by: { sims[$0] > sims[$1] }).prefix(25) where !deja.contains(i) {
                deja.insert(i)
                cands.append((i, 0, 0))
            }
            let poids = Moteur.poidsSens
            cands = cands.map { c in
                let z = max(0, (sims[c.i] - moy) / ecart)
                return (c.i, c.s * (1 - poids) + min(z / 5, 1.2) * poids, c.c)
            }
        }

        // Une suite du noeud affiché est plus probable qu'un noeud lointain.
        if let courant, let n = arbre.noeuds[courant] {
            let suites = Set(n.suites)
            let freres = Set((arbre.parents[courant] ?? []).flatMap { arbre.noeuds[$0]?.suites ?? [] })
            cands = cands.map { c in
                let id = docs[c.i].id
                var f = 1.0
                if suites.contains(id) { f = 1.3 } else if freres.contains(id) { f = 1.12 } else if arbre.noeuds[id]?.branche == n.branche { f = 1.05 }
                return (c.i, c.s * f, c.c)
            }
        }

        cands = cands.map { c in
            let b = arbre.noeuds[docs[c.i].id].flatMap { arbre.branche($0.branche) }
            return (c.i, c.s * (b?.mission == true ? 1.12 : 1), c.c)
        }
        return cands.sorted { $0.s > $1.s }.prefix(limite).map { Resultat(id: docs[$0.i].id, score: $0.s, couverture: $0.c) }
    }
}
