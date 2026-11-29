import Foundation

/// Les deux langues d'un call : la tienne (maison) et celle de tes interlocuteurs (étrangère).
/// Leurs codes réels (fr, en, de…) viennent du profil, voir `Langues`.
public enum Lang: String, CaseIterable, Sendable {
    case maison, etrangere
    public var other: Lang { self == .maison ? .etrangere : .maison }
    public var code: String { Langues.code(self) }
}

/// Un texte dans les deux langues.
public struct Bi: Hashable, Sendable {
    public var maison: String
    public var etrangere: String
    public init(maison: String, etrangere: String) { self.maison = maison; self.etrangere = etrangere }
    public subscript(_ l: Lang) -> String { l == .maison ? maison : etrangere }
}

public struct Node: Identifiable, Sendable {
    public let id: String
    public var branche: String
    public var q: Bi
    public var r: [Bi]
    public var p: Bi?
    public var note: String?
    public var mots: [String]
    public var suites: [String]
    public var ligne: Int
    public var variantes: [Lang: [String]] = [:]
}

public struct Branche: Identifiable, Sendable {
    public let id: String
    public var titre: Bi
    public var ordre: Int
    public var partenaire: String?
    public var participants: String?
    public var mission: Bool
    public var ia: Bool
    public var ids: [String]
}

public struct Arbre: Sendable {
    public var branches: [Branche]
    public var noeuds: [String: Node]
    public var parents: [String: [String]]

    public init(branches: [Branche]) {
        self.branches = branches.sorted { ($0.ordre, $0.id) < ($1.ordre, $1.id) }
        self.noeuds = [:]
        self.parents = [:]
    }

    public func branche(_ id: String) -> Branche? { branches.first { $0.id == id } }

    /// Les entrées d'une branche sont les noeuds qu'aucun noeud de la même branche ne cite.
    /// Un groupe de noeuds qui se citent en boucle garde son premier noeud comme entrée.
    public func entrees(_ b: Branche) -> [Node] {
        var entrees = b.ids.filter { id in
            !(parents[id] ?? []).contains { noeuds[$0]?.branche == b.id }
        }
        var vus = Set<String>()
        func parcourir(_ depart: [String]) {
            var pile = depart
            while let id = pile.popLast() {
                if vus.insert(id).inserted { pile += noeuds[id]?.suites ?? [] }
            }
        }
        parcourir(entrees)
        for id in b.ids where !vus.contains(id) {
            entrees.append(id)
            parcourir([id])
        }
        return b.ids.filter { entrees.contains($0) }.compactMap { noeuds[$0] }
    }

    public var partenaire: String? { branches.first { $0.mission && $0.partenaire != nil }?.partenaire }
    public var participants: String? { branches.first { $0.mission && $0.participants != nil }?.participants }

    /// « {prenom} » devient ton prénom (profil), « {partenaire} » le partenaire de la mission.
    public func texte(_ brut: String) -> String {
        let s = brut.replacingOccurrences(of: "{prenom}", with: Profil.courant.prenom)
        if let partenaire { return s.replacingOccurrences(of: "{partenaire}", with: partenaire) }
        var r = s
        // Sans partenaire nommé dans la mission : le premier nom de l'équipe du profil, sinon « my colleague ».
        let equipe = Profil.courant["equipe"]?.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) }
        let defaut = equipe ?? "my colleague"
        let majuscule = equipe ?? "My colleague"
        for debut in ["", ". ", "? "] { r = r.replacingOccurrences(of: debut + "{partenaire}", with: debut + majuscule, options: debut.isEmpty ? .anchored : []) }
        return r.replacingOccurrences(of: "{partenaire}", with: defaut)
    }
}
