import Foundation

public struct Probleme: Sendable, CustomStringConvertible {
    public let fichier: String
    public let ligne: Int
    public let texte: String
    public var description: String { "\(fichier):\(ligne) \(texte)" }
}

/// Format d'un pack, un fichier texte par branche. « fr » et « en » sont ici les deux codes de langue
/// du profil (`langue` et `langue_call`) ; un utilisateur germanophone écrit « q de » et « q en ».
///
///     # Titre dans ta langue | Title in the call language
///     ordre: 20
///     partenaire: Paul
///     ia: non
///
///     ## identifiant
///     q fr: ce qu'ils disent
///     q en: what they say
///     r fr: ce que tu dis
///     r en: what you say
///     p fr: version plus technique
///     p en: more technical version
///     n: note pour toi
///     m: mots, de, recherche
///     s: suites, possibles
public enum Parser {
    public static func lire(fichier url: URL, mission: Bool = false) throws -> (Branche, [Node], [Probleme]) {
        let texte = try String(contentsOf: url, encoding: .utf8)
        return analyser(texte, nom: url.deletingPathExtension().lastPathComponent, mission: mission)
    }

    public static func analyser(_ texte: String, nom: String, mission: Bool) -> (Branche, [Node], [Probleme]) {
        var branche = Branche(id: nom, titre: Bi(maison: nom, etrangere: nom), ordre: 500, partenaire: nil, participants: nil, mission: mission, ia: !mission, ids: [])
        var noeuds: [Node] = []
        var pbs: [Probleme] = []
        var cur: Node?
        var rFr: [String] = [], rEn: [String] = []
        var qFr = "", qEn = "", pFr = "", pEn = ""
        var debut = 0
        let a = Langues.code(.maison), b = Langues.code(.etrangere)

        func clore() {
            guard var n = cur else { return }
            if qFr.isEmpty || qEn.isEmpty { pbs.append(.init(fichier: nom, ligne: debut, texte: "\(n.id) : q \(a) ou q \(b) manquant")) }
            if rFr.count != rEn.count { pbs.append(.init(fichier: nom, ligne: debut, texte: "\(n.id) : nombre de r \(a) et r \(b) différent")) }
            if rFr.isEmpty && n.note == nil { pbs.append(.init(fichier: nom, ligne: debut, texte: "\(n.id) : ni réponse ni note")) }
            if pFr.isEmpty != pEn.isEmpty { pbs.append(.init(fichier: nom, ligne: debut, texte: "\(n.id) : p \(a) ou p \(b) manquant")) }
            n.q = Bi(maison: qFr, etrangere: qEn)
            n.r = zip(rFr, rEn).map { Bi(maison: $0, etrangere: $1) }
            n.p = pFr.isEmpty ? nil : Bi(maison: pFr, etrangere: pEn)
            noeuds.append(n)
            branche.ids.append(n.id)
            cur = nil; rFr = []; rEn = []; qFr = ""; qEn = ""; pFr = ""; pEn = ""
        }

        for (i, brut) in texte.components(separatedBy: "\n").enumerated() {
            let l = brut.trimmingCharacters(in: .whitespaces)
            if l.isEmpty { continue }
            if l.hasPrefix("## ") {
                clore()
                let id = String(l.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                cur = Node(id: id, branche: nom, q: Bi(maison: "", etrangere: ""), r: [], p: nil, note: nil, mots: [], suites: [], ligne: i + 1)
                debut = i + 1
                continue
            }
            if l.hasPrefix("# ") {
                let t = l.dropFirst(2).components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                branche.titre = Bi(maison: t[0], etrangere: t.count > 1 ? t[1] : t[0])
                continue
            }
            guard let idx = l.range(of: ":") else {
                pbs.append(.init(fichier: nom, ligne: i + 1, texte: "ligne illisible : \(l)")); continue
            }
            let cle = String(l[..<idx.lowerBound]).trimmingCharacters(in: .whitespaces)
            let val = String(l[idx.upperBound...]).trimmingCharacters(in: .whitespaces)
            if cur == nil {
                switch cle {
                case "ordre": branche.ordre = Int(val) ?? 500
                case "partenaire": branche.partenaire = val
                case "participants": branche.participants = val
                case "ia": branche.ia = val == "oui"
                default: pbs.append(.init(fichier: nom, ligne: i + 1, texte: "en-tête inconnu : \(cle)"))
                }
                continue
            }
            switch cle {
            // Une seule langue (a == b) : chaque ligne remplit les deux côtés.
            case "q \(a)" where a == b: qFr = val; qEn = val
            case "r \(a)" where a == b: rFr.append(val); rEn.append(val)
            case "p \(a)" where a == b: pFr = val; pEn = val
            case "q \(a)": qFr = val
            case "q \(b)": qEn = val
            case "r \(a)": rFr.append(val)
            case "r \(b)": rEn.append(val)
            case "p \(a)": pFr = val
            case "p \(b)": pEn = val
            case "n": cur?.note = val
            case "m": cur?.mots = val.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            case "s": cur?.suites = val.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            default: pbs.append(.init(fichier: nom, ligne: i + 1, texte: "clé inconnue : \(cle)"))
            }
        }
        clore()
        return (branche, noeuds, pbs)
    }

    /// Charge plusieurs dossiers ; un pack de mission est marqué comme tel.
    public static func charger(dossiers: [URL], missions: [URL] = []) -> (Arbre, [Probleme]) {
        var branches: [Branche] = []
        var tous: [Node] = []
        var pbs: [Probleme] = []
        let fm = FileManager.default
        func lireTout(_ urls: [URL], mission: Bool) {
            for u in urls.sorted(by: { $0.path < $1.path }) where u.pathExtension == "md" {
                do {
                    let (b, n, p) = try lire(fichier: u, mission: mission)
                    branches.append(b); tous += n; pbs += p
                } catch {
                    pbs.append(.init(fichier: u.lastPathComponent, ligne: 0, texte: "lecture impossible"))
                }
            }
        }
        for d in dossiers {
            lireTout((try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? [], mission: false)
        }
        lireTout(missions, mission: true)
        var variantes: [URL] = dossiers.map { $0.appendingPathComponent("variantes.tsv") }
        variantes += missions.map { $0.deletingPathExtension().appendingPathExtension("variantes.tsv") }
        var arbre = Arbre(branches: branches)
        for n in tous {
            if arbre.noeuds[n.id] != nil {
                pbs.append(.init(fichier: n.branche, ligne: n.ligne, texte: "identifiant en double : \(n.id)"))
            }
            arbre.noeuds[n.id] = n
        }
        for n in tous {
            for s in n.suites {
                if arbre.noeuds[s] == nil {
                    pbs.append(.init(fichier: n.branche, ligne: n.ligne, texte: "\(n.id) : suite inconnue \(s)"))
                }
                arbre.parents[s, default: []].append(n.id)
            }
        }
        for u in variantes {
            guard let texte = try? String(contentsOf: u, encoding: .utf8) else { continue }
            for l in texte.split(separator: "\n") {
                let c = l.split(separator: "\t", maxSplits: 2).map(String.init)
                guard c.count == 3, let lg = Langues.lang(code: c[1]), arbre.noeuds[c[0]] != nil else { continue }
                arbre.noeuds[c[0]]?.variantes[lg, default: []].append(c[2])
            }
        }
        return (arbre, pbs)
    }
}
