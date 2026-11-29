import AppKit
import ApplicationServices
import Foundation

/// Un élément de la fenêtre Teams, tel que l'accessibilité du Mac le décrit.
public struct NoeudAX: Codable {
    public var role = ""
    public var titre = ""
    public var desc = ""
    public var valeur = ""
    public var dom = ""
    public var classes: [String] = []
    public var enfants: [NoeudAX] = []

    public init() {}

    public var nom: String { [titre, desc].first { !$0.isEmpty } ?? "" }
    public var tousLesTextes: [String] {
        var r: [String] = []
        if role == "AXStaticText", !valeur.trimmingCharacters(in: .whitespaces).isEmpty { r.append(valeur) }
        for e in enfants { r += e.tousLesTextes }
        return r
    }
    func parcourir(_ f: (NoeudAX) -> Void) {
        f(self)
        for e in enfants { e.parcourir(f) }
    }
}

public struct SousTitre: Equatable, Sendable {
    public var nom: String
    public var texte: String
    public init(nom: String, texte: String) { self.nom = nom; self.texte = texte }
}

public struct LectureTeams: Equatable, Sendable {
    public var enReunion = false
    public var nombre: Int?
    public var noms: [String] = []
    public var sousTitres: [SousTitre] = []
    public var moi: String?
    public init() {}
}

/// Ce qu'on tire de la fenêtre d'une réunion : présence, nombre, noms, sous-titres.
public enum AnalyseTeams {
    private static let quitter = try! NSRegularExpression(pattern: "^(leave|quitter|hang up|raccrocher)\\b", options: .caseInsensitive)
    private static let compte = try! NSRegularExpression(pattern: "(?:(\\d+)\\s*(?:people|participants?|personnes?))|(?:(?:people|participants|personnes)\\D{0,12}(\\d+))", options: .caseInsensitive)

    private static func trouve(_ r: NSRegularExpression, _ s: String) -> NSTextCheckingResult? {
        r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))
    }

    private static func nombre(dans s: String) -> Int? {
        guard let m = trouve(compte, s) else { return nil }
        for i in 1...2 {
            if let g = Range(m.range(at: i), in: s), let n = Int(s[g]) { return n }
        }
        return nil
    }

    /// Relevé sur une vraie réunion le 2026-11-03 : chaque ligne est un groupe fui-ChatMessageCompact__body
    /// qui contient deux textes, le nom puis la phrase.
    public static func estSousTitre(_ n: NoeudAX) -> Bool {
        n.classes.contains { $0.hasPrefix("fui-ChatMessageCompact") }
    }

    /// Les vignettes vidéo portent « Nom, video is on » ou « Myself video, Nom, Unmuted ».
    private static let vignette = try! NSRegularExpression(pattern: "^(?:Myself video, )?([^,]{2,60}), (?:video is (?:on|off)|muted|unmuted|vidéo)", options: .caseInsensitive)

    static func nomVignette(_ s: String) -> String? {
        guard let m = trouve(vignette, s), let r = Range(m.range(at: 1), in: s) else { return nil }
        return String(s[r]).trimmingCharacters(in: .whitespaces)
    }

    public static func lire(_ fenetre: NoeudAX) -> LectureTeams {
        var l = LectureTeams()
        var lignes: [SousTitre] = []
        var vignettes: [String] = []
        func visiter(_ n: NoeudAX, dansListe: Bool) {
            if let v = nomVignette(n.nom), !vignettes.contains(v) { vignettes.append(v) }
            let bouton = n.role == "AXButton" || n.role == "AXPopUpButton" || n.role == "AXCheckBox"
            if bouton {
                if n.dom == "hangup-button" || trouve(quitter, n.nom) != nil { l.enReunion = true }
                if n.dom == "roster-button" || n.nom.lowercased().contains("people") || n.nom.lowercased().contains("participants"),
                   let c = nombre(dans: n.nom) { l.nombre = c }
            }
            if n.role == "AXStaticText", l.nombre == nil, let c = nombre(dans: n.valeur), n.valeur.count < 24 { l.nombre = c }
            if estSousTitre(n) {
                let t = n.tousLesTextes
                if t.count >= 2 {
                    lignes.append(SousTitre(nom: t[0].trimmingCharacters(in: .whitespaces), texte: t[1...].joined(separator: " ")))
                    return
                }
            }
            let liste = dansListe || n.dom.lowercased().contains("roster") || n.nom.lowercased().hasPrefix("attendees") || n.nom.lowercased().hasPrefix("participants")
            if liste, n.role == "AXTreeItem" || n.role == "AXRow" {
                if let nom = n.tousLesTextes.first, nom.count < 60, !l.noms.contains(nom) { l.noms.append(nom) }
            }
            for e in n.enfants { visiter(e, dansListe: liste) }
        }
        visiter(fenetre, dansListe: false)
        l.sousTitres = lignes
        for v in vignettes where !l.noms.contains(v) { l.noms.append(v) }
        if l.nombre == nil, !vignettes.isEmpty { l.nombre = vignettes.count }
        return l
    }

    /// Tu apparais sous ton nom (profil, `nom` et `noms_visio`), parfois suivi de (You) ou (Vous).
    static let mesNoms: [String] = {
        let p = Profil.courant
        var noms = p.nom.isEmpty ? [] : [p.nom]
        let mots = p.nom.split(separator: " ")
        if mots.count == 2 { noms.append("\(mots[1]) \(mots[0])") }
        noms += (p["noms_visio"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        return noms.map(Texte.plier).filter { !$0.isEmpty }
    }()

    public static func cestMoi(_ nom: String) -> Bool {
        let n = Texte.plier(nom)
        if n.hasSuffix("(you)") || n.hasSuffix("(vous)") || n.hasSuffix("(me)") || n.hasSuffix("(moi)") { return true }
        return mesNoms.contains { n.contains($0) }
    }

    /// Prénom seul, sauf si deux personnes le partagent. Deux Marie restent lisibles.
    public static func court(_ nom: String, parmi: [String]) -> String {
        let propre = nom.replacingOccurrences(of: "\\s*\\(.*\\)$", with: "", options: .regularExpression)
        let mots = propre.split(separator: " ").map(String.init)
        guard let p = mots.first, mots.count > 1 else { return propre }
        let memes = parmi.filter { $0.split(separator: " ").first.map(String.init)?.lowercased() == p.lowercased() }
        if memes.count > 1 { return propre }
        return p.count < 3 ? propre : p
    }
}

/// Lit Teams par l'accessibilité du Mac. Rien n'est envoyé dans la réunion, rien n'est ajouté à Teams.
public final class LecteurTeams: @unchecked Sendable {
    public static let identifiants = ["com.microsoft.teams2", "com.microsoft.teams"]
    private let file = DispatchQueue(label: "souffleur.teams", qos: .utility)
    private var actif = false
    private var activee = Set<pid_t>()
    public var surLecture: (@Sendable (LectureTeams) -> Void)?

    public init() {}

    public static var autorise: Bool { AXIsProcessTrusted() }

    /// Ouvre la demande système une seule fois si l'accès manque.
    @discardableResult
    public static func demanderAcces() -> Bool {
        let cle = "AXTrustedCheckOptionPrompt"
        return AXIsProcessTrustedWithOptions([cle: true] as CFDictionary)
    }

    public static var teamsOuvert: Bool { application() != nil }

    static func application() -> NSRunningApplication? {
        identifiants.lazy.compactMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0).first }.first
    }

    public func demarrer() {
        actif = true
        file.async { [weak self] in self?.boucle() }
    }

    public func arreter() { actif = false }

    private func boucle() {
        guard actif else { return }
        let debut = Date()
        if let l = lireMaintenant() { surLecture?(l) }
        let duree = Date().timeIntervalSince(debut)
        file.asyncAfter(deadline: .now() + max(0.5, duree * 2)) { [weak self] in self?.boucle() }
    }

    /// Les fenêtres de Teams. La réunion est celle qui a le bouton pour quitter.
    public func fenetres() -> [NoeudAX] {
        guard let a = LecteurTeams.application() else { return [] }
        let pid = a.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        if !activee.contains(pid) {
            // Teams est une page web : ce réglage lui demande d'exposer son contenu.
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            activee.insert(pid)
        }
        var v: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v) == .success, let f = v as? [AXUIElement] else { return [] }
        var reste = 12_000
        return f.map { lire($0, profondeur: 0, reste: &reste) }
    }

    public func lireMaintenant() -> LectureTeams? {
        let lectures = fenetres().map(AnalyseTeams.lire)
        guard !lectures.isEmpty else { return nil }
        return lectures.first { $0.enReunion } ?? lectures.first { !$0.sousTitres.isEmpty } ?? LectureTeams()
    }

    private func lire(_ e: AXUIElement, profondeur: Int, reste: inout Int) -> NoeudAX {
        var n = NoeudAX()
        guard reste > 0, profondeur < 90 else { return n }
        reste -= 1
        let attrs = ["AXRole", "AXTitle", "AXDescription", "AXValue", "AXDOMIdentifier", "AXDOMClassList", "AXChildren"] as CFArray
        var sortie: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e, attrs, AXCopyMultipleAttributeOptions(rawValue: 0), &sortie) == .success,
              let v = sortie as? [AnyObject], v.count == 7 else { return n }
        n.role = v[0] as? String ?? ""
        n.titre = v[1] as? String ?? ""
        n.desc = v[2] as? String ?? ""
        n.valeur = v[3] as? String ?? ""
        n.dom = v[4] as? String ?? ""
        n.classes = v[5] as? [String] ?? []
        if let ec = v[6] as? [AXUIElement] {
            for c in ec { n.enfants.append(lire(c, profondeur: profondeur + 1, reste: &reste)) }
        }
        return n
    }
}
