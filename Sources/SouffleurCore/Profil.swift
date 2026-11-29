import Foundation
import NaturalLanguage

/// Tout ce qui est propre à la personne qui utilise Souffleur vit dans son dossier de contenu,
/// jamais dans le code : profil, langues, consignes de l'IA, textes de l'interface, packs et base.
/// Voir docs/FORMATS.md pour le détail de chaque fichier.

// MARK: Dossier de contenu

public enum Dossier {
    /// Variable SOUFFLEUR_DOSSIER, sinon réglage « dossier » de l'app, sinon ~/Documents/Souffleur.
    public static var racine: URL {
        if let d = ProcessInfo.processInfo.environment["SOUFFLEUR_DOSSIER"], !d.isEmpty {
            return URL(fileURLWithPath: (d as NSString).expandingTildeInPath)
        }
        if let d = UserDefaults.standard.string(forKey: "dossier"), !d.isEmpty {
            return URL(fileURLWithPath: (d as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents/Souffleur")
    }

    /// Crée le dossier de contenu à partir du modèle livré avec Souffleur, sans rien écraser.
    @discardableResult
    public static func initialiser(depuis modele: URL, vers cible: URL = racine) -> [String] {
        let fm = FileManager.default
        var copies: [String] = []
        guard let liste = fm.enumerator(at: modele, includingPropertiesForKeys: [.isDirectoryKey]) else { return [] }
        for case let u as URL in liste {
            let relatif = String(u.standardizedFileURL.path.dropFirst(modele.standardizedFileURL.path.count + 1))
            let dest = cible.appendingPathComponent(relatif)
            if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
            } else if !fm.fileExists(atPath: dest.path) {
                try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
                if (try? fm.copyItem(at: u, to: dest)) != nil { copies.append(relatif) }
            }
        }
        return copies
    }
}

// MARK: Profil

/// `profil.txt` : une ligne « clé: valeur » par réglage, « # » pour un commentaire.
public struct Profil: Sendable {
    public var valeurs: [String: String] = [:]

    public init(texte: String) {
        for brut in texte.components(separatedBy: "\n") {
            let l = brut.trimmingCharacters(in: .whitespaces)
            guard !l.isEmpty, !l.hasPrefix("#"), let r = l.range(of: ":") else { continue }
            let cle = l[..<r.lowerBound].trimmingCharacters(in: .whitespaces).lowercased()
            let val = l[r.upperBound...].trimmingCharacters(in: .whitespaces)
            if !val.isEmpty { valeurs[cle] = val }
        }
    }

    public subscript(_ cle: String) -> String? { valeurs[cle] }

    public static let courant: Profil = Profil(texte: (try? String(contentsOf: Dossier.racine.appendingPathComponent("profil.txt"), encoding: .utf8)) ?? "")

    /// Le nom complet, tel qu'il apparaît dans l'app de visio.
    public var nom: String { self["nom"] ?? "" }
    public var prenom: String { self["prenom"] ?? nom.split(separator: " ").first.map(String.init) ?? "" }
    /// Le prénom, ou « the user » si le profil n'est pas rempli. Sert dans les consignes de l'IA.
    public var appel: String { prenom.isEmpty ? "the user" : prenom }

    /// Les variables des consignes : {{prenom}}, {{langue}}, {{je_porte}}…
    public func variables(participants: String? = nil) -> [String: String] {
        var v = valeurs
        v["prenom"] = appel
        v["nom"] = nom.isEmpty ? appel : nom
        v["langue"] = Langues.nom(.maison)
        v["langue_call"] = Langues.nom(.etrangere)
        v["metier"] = self["metier"] ?? "professional"
        v["je_porte"] = self["je_porte"] ?? "their own field of expertise"
        v["equipe"] = self["equipe"] ?? "nobody"
        v["equipe_porte"] = self["equipe_porte"] ?? "nothing in particular"
        v["proactif"] = self["proactif"] ?? v["je_porte"]
        v["participants"] = participants ?? "\(appel) and other people whose names you do not know"
        return v
    }
}

/// Remplace chaque {{cle}} d'un modèle par sa valeur. Une clé inconnue reste visible, pour la repérer.
public func remplir(_ modele: String, _ v: [String: String]) -> String {
    var s = modele
    for (k, val) in v { s = s.replacingOccurrences(of: "{{\(k)}}", with: val) }
    return s
}

// MARK: Langues

/// Deux langues : la tienne (maison), celle de tes interlocuteurs (étrangère, la langue du call par défaut).
/// Elles viennent du profil, en codes ISO : `langue: fr`, `langue_call: en`.
public enum Langues {
    public static func code(_ l: Lang) -> String {
        switch l {
        case .maison: return (Profil.courant["langue"] ?? "fr").lowercased()
        case .etrangere: return (Profil.courant["langue_call"] ?? "en").lowercased()
        }
    }

    /// Faux quand tes calls se font dans ta propre langue : une seule langue dans les packs, pas de traduction.
    public static var bilingue: Bool { code(.maison) != code(.etrangere) }

    public static func lang(code c: String) -> Lang? {
        let c = c.lowercased()
        if c == code(.maison) { return .maison }
        if c == code(.etrangere) { return .etrangere }
        return nil
    }

    /// La locale de la transcription. `locale:` et `locale_call:` dans le profil, sinon une région courante.
    public static func locale(_ l: Lang) -> Locale {
        if let s = Profil.courant[l == .maison ? "locale" : "locale_call"] { return Locale(identifier: s) }
        let regions = ["fr": "FR", "en": "US", "de": "DE", "es": "ES", "it": "IT", "pt": "BR", "nl": "NL", "sv": "SE", "da": "DK", "pl": "PL"]
        let c = code(l)
        return Locale(identifier: regions[c].map { "\(c)-\($0)" } ?? c)
    }

    public static func nl(_ l: Lang) -> NLLanguage { NLLanguage(rawValue: code(l)) }

    /// Le nom anglais de la langue, pour les consignes : « French », « German ».
    public static func nom(_ l: Lang) -> String {
        Locale(identifier: "en").localizedString(forLanguageCode: code(l)) ?? code(l)
    }

    private static let cache = Verrou<[String: MotsLangue]>([:])

    public static func mots(_ l: Lang) -> MotsLangue {
        let c = code(l)
        if let m = cache.lire({ $0[c] }) { return m }
        let m = MotsLangue.charger(code: c)
        cache.ecrire { $0[c] = m }
        return m
    }

    /// Les mots des deux langues réunis, pour ce qui ne dépend pas de la langue parlée.
    public static func tous(_ k: KeyPath<MotsLangue, Set<String>>) -> Set<String> {
        mots(.maison)[keyPath: k].union(mots(.etrangere)[keyPath: k])
    }
}

/// Les listes de mots qui servent à découper, chercher et repérer une question, pour une langue.
/// Le français et l'anglais sont intégrés. Pour une autre langue, ou pour corriger une liste,
/// `langues/<code>.txt` dans le dossier de contenu : une section `[nom]`, puis des mots séparés par des espaces.
public struct MotsLangue: Sendable {
    /// Mots trop courants pour la recherche.
    public var vides: Set<String> = []
    /// Bruits de conversation : « euh », « yeah », « okay ».
    public var parasites: Set<String> = []
    /// Mots qui ouvrent une question.
    public var interrogatifs: Set<String> = []
    /// Mots qui demandent une précision : « clarify », « exemple ».
    public var appels: Set<String> = []
    /// Petits mots de liaison en tête de phrase : « so », « donc ».
    public var liaisons: Set<String> = []
    /// Conjonctions où une ligne du prompteur peut se couper.
    public var charnieres: Set<String> = []
    /// Mots grisés sur le prompteur : on peut les dire ou les sauter.
    public var grises: Set<String> = []
    /// Tournures de plusieurs mots grisées elles aussi, une par ligne dans le fichier.
    public var tournures: [String] = []
    /// Mots très fréquents qui disent dans quelle langue est une phrase.
    public var reperes: Set<String> = []
    /// « and », « et » : là où une double question se coupe en deux.
    public var et: Set<String> = []

    static func charger(code: String) -> MotsLangue {
        var m = MotsLangue.integres[code] ?? MotsLangue()
        let u = Dossier.racine.appendingPathComponent("langues/\(code).txt")
        guard let t = try? String(contentsOf: u, encoding: .utf8) else { return m }
        var section = ""
        var lu: [String: [String]] = [:]
        for brut in t.components(separatedBy: "\n") {
            let l = brut.trimmingCharacters(in: .whitespaces)
            if l.isEmpty || l.hasPrefix("#") { continue }
            if l.hasPrefix("["), l.hasSuffix("]") { section = String(l.dropFirst().dropLast()); lu[section] = lu[section] ?? []; continue }
            if section == "tournures" { lu[section, default: []].append(l.lowercased()); continue }
            lu[section, default: []] += l.split(separator: " ").map { Texte.plier(String($0)) }
        }
        // Une section présente dans le fichier remplace la liste intégrée.
        func s(_ k: String) -> Set<String>? { lu[k].map(Set.init) }
        if let v = s("vides") { m.vides = v }
        if let v = s("parasites") { m.parasites = v }
        if let v = s("interrogatifs") { m.interrogatifs = v }
        if let v = s("appels") { m.appels = v }
        if let v = s("liaisons") { m.liaisons = v }
        if let v = s("charnieres") { m.charnieres = v }
        if let v = s("grises") { m.grises = v }
        if let v = lu["tournures"] { m.tournures = v }
        if let v = s("reperes") { m.reperes = v }
        if let v = s("et") { m.et = v }
        return m
    }

    private static func liste(_ s: String) -> Set<String> {
        Set(s.split(whereSeparator: { $0 == " " || $0 == "\n" }).map(String.init))
    }

    static let integres: [String: MotsLangue] = [
        "fr": MotsLangue(
            vides: liste("""
            a à au aux avec ce ces cet cette ca dans de des du elle en est et etre eux il ils je la le les leur lui ma mais me mes moi mon ne nos notre nous on ont ou par pas pour qu que qui sa se ses si son sur ta te tes toi ton tu un une vos votre vous y c d j l m n s t comment quoi quel quelle quels quelles pourquoi quand combien peut peux pouvez faire fait faites avez avons ai as sont sera ete cela ceci alors donc tres plus bien aussi comme
            dire donner dites donnez parlez parler moi savoir veux voulez pensez est-ce peu beaucoup chose choses exactement vraiment
            """),
            parasites: liste("euh hum ben bah hein oui non ouais merci pardon bon voila donc alors quoi enfin bref ah oh d accord"),
            interrogatifs: liste("comment pourquoi quand ou qui quel quelle quels quelles combien est peux pouvez peut avez"),
            appels: liste("comprends compris preciser precis concret exemple expliquer detailler repeter simplement encore"),
            liaisons: liste("et donc alors mais"),
            charnieres: liste("et mais donc car parce qui quand si ou puis où alors sinon"),
            grises: liste("donc puis ensuite et mais aussi alors enfin"),
            tournures: ["en gros", "en fait", "l'idée c'est", "ce qu'on fait c'est", "parce que", "c'est pour ça"],
            reperes: liste("le la les des est et on que pour dans une un du pas c qu avec sur nous vous en"),
            et: ["et"]),
        "en": MotsLangue(
            vides: liste("""
            an the of to in is are was were be been do does did you we our your us how what why when which who whom can could will would should shall may might it its this that these those there their they them i me my mine he she his her for from with on at by as and or but not if so than then have has had about into over out up just really very
            tell give get got say said let know think want need like some any bit lot much many kind sort thing things exactly actually please mind s t d m re ve ll
            """),
            parasites: liste("um uh uhm er erm hmm hm mm mhm yeah yes yep yup no nope ok okay right so well like you know i mean sorry thanks thank fine good great cool alright sure wait see got it oh ah"),
            interrogatifs: liste("how what why when where who which whose can could would do does did is are will should have has"),
            appels: liste("follow understand clarify concrete example elaborate explain lost mean detail again repeat plain simple simpler simply easy easier sense unpack walk"),
            liaisons: liste("so and but ok okay"),
            charnieres: liste("and but so because which when if or then where while since unless"),
            grises: liste("so then and but also basically actually first second finally now well because plus"),
            tournures: ["in short", "the idea is", "what we do is", "in practice", "that's why", "which means", "put simply", "in plain words"],
            reperes: liste("the is and we that for in a of to it with on you our your are this"),
            et: ["and"]),
    ]
}

/// Un petit coffre partagé entre fils.
final class Verrou<T>: @unchecked Sendable {
    private var valeur: T
    private let l = NSLock()
    init(_ v: T) { valeur = v }
    func lire<R>(_ f: (T) -> R) -> R { l.lock(); defer { l.unlock() }; return f(valeur) }
    func ecrire(_ f: (inout T) -> Void) { l.lock(); defer { l.unlock() }; f(&valeur) }
}

// MARK: Consignes de l'IA

/// Les consignes de l'IA sont des fichiers du dossier de contenu, `consignes/souffleur.md` et
/// `consignes/compte-rendu.md`, avec des variables {{...}} remplies depuis le profil.
public enum Consignes {
    public static func lire(_ nom: String) -> String? {
        try? String(contentsOf: Dossier.racine.appendingPathComponent("consignes/\(nom).md"), encoding: .utf8)
    }
}

// MARK: Interface

/// Les textes de l'interface sont écrits en français dans le code. Pour une autre langue,
/// `interface/<code>.txt` donne une ligne « texte français = traduction » par texte.
/// Sans fichier pour ta langue, l'interface passe en anglais.
public enum Interface {
    static let table: [String: String] = {
        let c = Langues.code(.maison)
        if c == "fr" { return [:] }
        let dossier = Dossier.racine.appendingPathComponent("interface")
        let t = (try? String(contentsOf: dossier.appendingPathComponent("\(c).txt"), encoding: .utf8))
            ?? (try? String(contentsOf: dossier.appendingPathComponent("en.txt"), encoding: .utf8)) ?? ""
        var res: [String: String] = [:]
        for l in t.components(separatedBy: "\n") where !l.hasPrefix("#") {
            guard let r = l.range(of: " = ") else { continue }
            res[String(l[..<r.lowerBound])] = String(l[r.upperBound...])
        }
        return res
    }()
}

/// Le texte de l'interface dans la langue de l'utilisateur. « %@ » reste à sa place dans la traduction.
public func T(_ fr: String) -> String { Interface.table[fr] ?? fr }
public func T(_ fr: String, _ args: CVarArg...) -> String { String(format: T(fr), arguments: args) }
