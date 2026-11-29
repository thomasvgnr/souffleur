import Foundation

/// La base de verbatims : des fichiers texte, un par sujet, que l'IA lit pour répondre.
/// « portee: toujours » est chargé à chaque call, « portee: mission » seulement pour sa mission.
public enum Base {
    public static func texte(dossier: URL, mission: String?) -> String {
        let fm = FileManager.default
        let fichiers = ((try? fm.contentsOfDirectory(at: dossier, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "md" }
            .sorted { $0.path < $1.path }
        var res = ""
        for f in fichiers {
            guard let t = try? String(contentsOf: f, encoding: .utf8) else { continue }
            let nom = f.deletingPathExtension().lastPathComponent
            if t.contains("portee: mission"), nom != mission { continue }
            res += t.replacingOccurrences(of: "portee: toujours\n", with: "").replacingOccurrences(of: "portee: mission\n", with: "") + "\n\n"
        }
        return res
    }

    public static func lexique(_ url: URL) -> [String] {
        ((try? String(contentsOf: url, encoding: .utf8)) ?? "")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") }
    }
}

/// Ce qui mérite une réaction dans ce qui vient d'être dit.
public enum Tour {
    static let parasites = Langues.tous(\.parasites)

    static let interrogatifs = Langues.tous(\.interrogatifs)

    /// Faux pour « yeah », « okay, right » ou une fin de phrase de deux mots : rien à répondre.
    public static func utile(_ t: String) -> Bool {
        let contenu = Texte.mots(t).filter { !parasites.contains($0) }
        return contenu.count >= 3 || (t.contains("?") && contenu.count >= 2)
    }

    /// Ton prénom ou une demande de précision. Mots pliés (sans accents), comme ceux que rend Texte.mots.
    static let appels: Set<String> = {
        var s = Langues.tous(\.appels)
        for m in Texte.mots(Profil.courant.prenom) { s.insert(m) }
        return s
    }()

    static let liaisons: Set<String> = Langues.tous(\.liaisons).union(Texte.mots(Profil.courant.prenom))

    /// Vrai si la phrase peut appeler une réponse de ta part : un point d'interrogation, une phrase qui
    /// commence par un mot interrogatif, son nom ou une demande de précision. « You » seul ne suffit
    /// plus : presque toutes les phrases anglaises le contiennent. Le reste attend et part avec le tour suivant.
    public static func appel(_ t: String) -> Bool {
        if t.contains("?") { return true }
        let m = Texte.mots(t)
        if let p = m.first, interrogatifs.contains(p) { return true }
        if m.count > 1, liaisons.contains(m[0]), interrogatifs.contains(m[1]) { return true }
        return m.contains { appels.contains($0) }
    }

    public static func question(_ t: String) -> Bool {
        if t.contains("?") { return true }
        return Texte.mots(t).prefix(12).contains { interrogatifs.contains($0) }
    }

    /// Vrai si le micro a seulement repris ce que disent les autres.
    public static func echo(_ moi: String, de eux: String) -> Bool {
        let a = Set(Texte.mots(moi)), b = Set(Texte.mots(eux))
        guard a.count >= 3, !b.isEmpty else { return false }
        return Double(a.intersection(b).count) / Double(a.count) >= 0.6
    }
}
