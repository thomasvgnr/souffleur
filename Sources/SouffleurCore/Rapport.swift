import Foundation

/// Ce qui s'est dit pendant le call. Reste en mémoire vive et disparaît après le compte rendu.
public struct Journal: Sendable {
    public struct Prise: Sendable {
        public let quand: Date
        public let canal: Canal
        public let texte: String
        public var qui: String?
        public init(quand: Date, canal: Canal, texte: String, qui: String? = nil) {
            self.qui = qui
            self.quand = quand
            self.canal = canal
            self.texte = texte
        }
    }
    public var debut = Date()
    public var prises: [Prise] = []
    public var vus: [String] = []
    public var sansReponse: [String] = []
    public var hints: [String] = []
    public var participants: [String] = []
    public var conso: Conso?
    /// La fenêtre de 5 heures au premier tour de l'IA.
    public var quotaDebut: Double?

    public init() {}

    /// La part du compte rendu sur ce que le call a coûté en quota de l'IA.
    public var sectionConso: String {
        guard let c = conso, c.tours > 0 else { return "" }
        func pc(_ v: Double?) -> String { v.map { "\(Int(($0 * 100).rounded())) %" } ?? "?" }
        let mt = { (n: Int) in String(format: "%.1f", Double(n) / 1_000_000) }
        var s = "## " + T("Consommation de l'IA") + "\n\n"
        s += "- " + T("%@ tours, %@ millions de tokens, dont %@ relus en cache. Dernier tour : %@ k tokens.", "\(c.tours)", mt(c.tokens), mt(c.cacheLu), "\(c.contexte / 1000)") + "\n"
        s += "- " + T("Fenêtre de 5 heures de l'abonnement : %@ au début, %@ à la fin. Semaine : %@.", pc(quotaDebut), pc(c.cinqHeures), pc(c.semaine)) + "\n"
        s += "- " + T("Équivalent au prix public : %@ dollars, non facturé avec l'abonnement.", String(format: "%.2f", c.equivalentUSD)) + "\n\n"
        return s
    }

    public var duree: Int { Int(Date().timeIntervalSince(debut) / 60) }

    /// L'étiquette de tes répliques dans la transcription : ton prénom en majuscules.
    public static var etiquetteMoi: String { Profil.courant.prenom.isEmpty ? "ME" : Profil.courant.prenom.uppercased() }

    public func transcription() -> String {
        let moi = Journal.etiquetteMoi
        let tete = participants.isEmpty ? "" : "PRESENT: \(Profil.courant.appel), \(participants.joined(separator: ", "))\n"
        return tete + prises.map { "\($0.canal == .eux ? ($0.qui ?? "OTHERS") : moi): \($0.texte)" }.joined(separator: "\n")
    }

    /// La même transcription, avec la minute du call devant chaque prise, pour le déroulé du compte rendu.
    public func transcriptionHorodatee() -> String {
        let moi = Journal.etiquetteMoi
        let tete = participants.isEmpty ? "" : "PRESENT: \(Profil.courant.appel), \(participants.joined(separator: ", "))\n"
        return tete + prises.map { p in
            let m = max(0, Int(p.quand.timeIntervalSince(debut) / 60))
            return "[\(m)] \(p.canal == .eux ? (p.qui ?? "OTHERS") : moi): \(p.texte)"
        }.joined(separator: "\n")
    }
}

/// Suit la rédaction du compte rendu en direct : où en est l'IA, et le texte déjà écrit.
final class SuiviRapport: @unchecked Sendable {
    private let file = DispatchQueue(label: "souffleur.rapport")
    private var octets = Data()
    private var texte = ""
    private var pensee = 0
    private var resultat: String?
    private var avance = 0.0
    private var etape = T("Préparation")
    private var dernierEnvoi = Date.distantPast
    private var termine = false
    private var chrono: DispatchSourceTimer?
    private let debut = Date()
    private let attendu: Double
    private let avancement: (@Sendable (Double, String, String) -> Void)?
    private let fini: @Sendable (String?) -> Void

    init(attendu: Double, avancement: (@Sendable (Double, String, String) -> Void)?, fini: @escaping @Sendable (String?) -> Void) {
        self.attendu = attendu
        self.avancement = avancement
        self.fini = fini
    }

    /// Pendant que l'IA lit le call, rien ne s'écrit encore : la barre avance doucement avec le temps,
    /// et le processus est arrêté s'il dépasse sept minutes (le compte rendu local prend alors le relais).
    func demarrerChrono(_ p: Process) {
        let t = DispatchSource.makeTimerSource(queue: file)
        t.schedule(deadline: .now() + 0.5, repeating: 0.5)
        t.setEventHandler { [weak self, weak p] in
            guard let self, !self.termine else { return }
            let ecoule = Date().timeIntervalSince(self.debut)
            if ecoule > 420 { p?.terminate(); return }
            if self.texte.isEmpty { self.maj(0.10 + 0.18 * (1 - exp(-ecoule / 45)), T("Lecture du call")) }
        }
        t.resume()
        chrono = t
    }

    func recevoir(_ d: Data) { file.async { self.ajouter(d) } }

    func terminer(code: Int32, reste: Data) {
        file.async {
            self.ajouter(reste)
            guard !self.termine else { return }
            self.termine = true
            self.chrono?.cancel()
            let r = self.resultat ?? (self.texte.isEmpty ? nil : self.texte)
            self.fini(code == 0 ? r : nil)
        }
    }

    private func ajouter(_ d: Data) {
        guard !d.isEmpty else { return }
        octets.append(d)
        while let i = octets.firstIndex(of: 0x0A) {
            let ligne = octets.subdata(in: octets.startIndex..<i)
            octets.removeSubrange(octets.startIndex...i)
            traiter(ligne)
        }
    }

    private func traiter(_ d: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let type = o["type"] as? String else { return }
        switch type {
        case "system":
            maj(0.10, T("Lecture du call"))
        case "stream_event":
            guard let ev = o["event"] as? [String: Any], ev["type"] as? String == "content_block_delta",
                  let delta = ev["delta"] as? [String: Any] else { return }
            if delta["type"] as? String == "text_delta", let t = delta["text"] as? String {
                texte += t
                maj(0.30 + 0.65 * min(1, Double(texte.count) / attendu), T("Rédaction") + " · " + section())
            } else if delta["type"] as? String == "thinking_delta" {
                pensee += (delta["thinking"] as? String)?.count ?? 0
                maj(0.10 + 0.20 * (1 - exp(-Double(pensee) / 4000)), T("Lecture du call"))
            }
        case "result":
            if o["is_error"] as? Bool != true, let r = o["result"] as? String, !r.isEmpty { resultat = r }
            maj(0.97, T("Enregistrement"))
        default:
            break
        }
    }

    /// Le titre de la partie en cours d'écriture, pour dire où en est le compte rendu.
    private func section() -> String {
        guard let r = texte.range(of: "\n## ", options: .backwards) ?? (texte.hasPrefix("## ") ? texte.range(of: "## ") : nil) else { return T("début") }
        let fin = texte[r.upperBound...].firstIndex(of: "\n") ?? texte.endIndex
        let titre = texte[r.upperBound..<fin].trimmingCharacters(in: .whitespaces)
        return titre.isEmpty ? T("début") : String(titre.prefix(40))
    }

    private func maj(_ v: Double, _ e: String) {
        let neuf = max(avance, min(v, 0.97))
        let change = e != etape
        avance = neuf
        etape = e
        guard change || Date().timeIntervalSince(dernierEnvoi) > 0.2 else { return }
        dernierEnvoi = Date()
        avancement?(neuf, e, texte.components(separatedBy: "=== NOEUDS ===").first ?? texte)
    }
}

public enum Memoire {
    public static var dossier: URL { Dossier.racine }
    public static var arbre: URL { dossier.appendingPathComponent("arbre") }
    public static var missions: URL { dossier.appendingPathComponent("missions") }
    public static var verbatims: URL { dossier.appendingPathComponent("verbatims") }
    public static var essais: URL { dossier.appendingPathComponent("essais") }
    public static var appris: URL { dossier.appendingPathComponent("apprentissage/appris.tsv") }
    public static var aValider: URL { dossier.appendingPathComponent("apprentissage/a-valider.md") }

    public static func dossierRapports(mission: URL?) -> URL {
        let d = dossier.appendingPathComponent("comptes-rendus")
        return mission.map { d.appendingPathComponent($0.deletingPathExtension().lastPathComponent) } ?? d
    }

    static func ajouter(_ texte: String, a url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let h = try? FileHandle(forWritingTo: url) {
            _ = try? h.seekToEnd()
            try? h.write(contentsOf: Data(texte.utf8))
            try? h.close()
        } else {
            try? texte.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Quand tu ouvres un noeud juste après une phrase, cette phrase devient une façon de trouver ce noeud.
    public static func retenir(phrase: String, noeud: String) {
        let propre = phrase.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
        ajouter("\(noeud)\t\(propre)\n", a: appris)
    }

    public static func charger(dans arbre: inout Arbre) {
        guard let t = try? String(contentsOf: appris, encoding: .utf8) else { return }
        for l in t.components(separatedBy: "\n") {
            let c = l.components(separatedBy: "\t")
            guard c.count == 2 else { continue }
            arbre.noeuds[c[0]]?.mots.append(c[1])
        }
    }

    public static func nomRapport(_ d: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd_HH'h'mm"
        return f.string(from: d) + "_call.md"
    }

    public static func rapportLocal(_ j: Journal, arbre: Arbre) -> String {
        let f = DateFormatter()
        f.locale = Langues.locale(.maison)
        f.dateStyle = .long
        f.timeStyle = .short
        var s = "# " + T("Compte rendu du %@", f.string(from: j.debut)) + "\n\n" + T("Durée : %@ minutes.", "\(j.duree)") + "\n\n"
        let sujets = j.vus.compactMap { arbre.noeuds[$0]?.q.maison }
        if !sujets.isEmpty { s += "## " + T("Sujets abordés") + "\n\n" + sujets.map { "- \($0)" }.joined(separator: "\n") + "\n\n" }
        if !j.sansReponse.isEmpty { s += "## " + T("Questions sans réponse dans la base") + "\n\n" + j.sansReponse.map { "- \($0)" }.joined(separator: "\n") + "\n\n" }
        if !j.hints.isEmpty { s += "## " + T("Annexe, suggestions du Souffleur") + "\n\n" + j.hints.map { "- \($0)" }.joined(separator: "\n") + "\n\n" }
        return s + j.sectionConso
    }

    /// Ce que le compte rendu sait de la mission : les participants prévus et le début de la base de la mission,
    /// qui porte les noms propres, les chiffres et les dates de référence. Sert à corriger la transcription, jamais à la compléter.
    public static func contexteRapport(mission: URL?, participants: String?) -> String {
        var s = ""
        if let p = participants, !p.isEmpty { s += "Expected participants: \(p)\n\n" }
        if let m = mission {
            let f = verbatims.appendingPathComponent(m.deletingPathExtension().lastPathComponent + ".md")
            if let t = try? String(contentsOf: f, encoding: .utf8) {
                s += String(t.replacingOccurrences(of: "portee: mission\n", with: "").replacingOccurrences(of: "portee: toujours\n", with: "").prefix(16_000))
            }
        }
        return s
    }

    /// Ce que l'IA reçoit : le contexte, ce que le Souffleur a proposé, puis la transcription minute par minute.
    static func demande(_ j: Journal, contexte: String) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_GB")
        f.dateStyle = .long
        f.timeStyle = .short
        var s = "CALL DATE: \(f.string(from: j.debut)). LENGTH: \(j.duree) minutes.\n\n"
        if !contexte.isEmpty { s += "MISSION CONTEXT (to fix names and spot discrepancies, never to report as said during the call)\n\(contexte)\n\n" }
        if !j.hints.isEmpty { s += "SOUFFLEUR SUGGESTIONS DURING THE CALL\n" + j.hints.map { "- \($0)" }.joined(separator: "\n") + "\n\n" }
        if !j.sansReponse.isEmpty { s += "QUESTIONS WITH NO ANSWER IN THE SOUFFLEUR BASE\n" + j.sansReponse.map { "- \($0)" }.joined(separator: "\n") + "\n\n" }
        return s + "TRANSCRIPT (call minute in brackets; \(Journal.etiquetteMoi) is \(Profil.courant.appel))\n" + j.transcriptionHorodatee()
    }

    /// La consigne du compte rendu : `consignes/compte-rendu.md` du dossier de contenu, variables remplies.
    public static var consigneRapport: String {
        var v = Profil.courant.variables()
        v["code"] = Langues.code(.maison)
        v["code_call"] = Langues.code(.etrangere)
        let modele = Consignes.lire("compte-rendu")
            ?? "Write a short, factual meeting summary in {{langue}} for {{prenom}} from the transcript you receive. Invent nothing."
        return remplir(modele, v)
    }

    /// Séparé de la session en direct : une seule demande, puis le processus se termine.
    /// La réponse arrive en flux, ce qui donne l'avancement (de 0 à 1, l'étape en cours, le texte déjà écrit).
    public static func redigerAvecIA(_ j: Journal, contexte: String = "", avancement: (@Sendable (Double, String, String) -> Void)? = nil,
                                         fini: @escaping @Sendable (String?) -> Void) {
        guard let cmd = LienIA.trouverCommande() else { fini(nil); return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cmd)
        p.arguments = ["-p", "--output-format", "stream-json", "--include-partial-messages", "--verbose",
                       ] + LienIA.optionsModele(Profil.courant["modele_rapport"] ?? Profil.courant["modele"] ?? "") + ["--effort", "high", "--tools", "", "--no-session-persistence",
                       "--strict-mcp-config", "--setting-sources", "", "--system-prompt", consigneRapport]
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "\(URL(fileURLWithPath: cmd).deletingLastPathComponent().path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["DISABLE_ERROR_REPORTING"] = "1"
        p.environment = env
        let message = demande(j, contexte: contexte)
        // La longueur attendue du compte rendu croît avec celle du call : c'est la base de la barre pendant la rédaction.
        let attendu = min(14_000, max(5_000, 3_500 + Double(j.transcription().count) * 0.12))
        let suivi = SuiviRapport(attendu: attendu, avancement: avancement, fini: fini)
        let vers = Pipe(), depuis = Pipe()
        p.standardInput = vers
        p.standardOutput = depuis
        p.standardError = Pipe()
        depuis.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if !d.isEmpty { suivi.recevoir(d) }
        }
        p.terminationHandler = { pr in
            depuis.fileHandleForReading.readabilityHandler = nil
            let reste = depuis.fileHandleForReading.readDataToEndOfFile()
            suivi.terminer(code: pr.terminationStatus, reste: reste)
        }
        var lance = false
        do {
            try p.run()
            lance = true
            suivi.demarrerChrono(p)
            try vers.fileHandleForWriting.write(contentsOf: Data(message.utf8))
            try vers.fileHandleForWriting.close()
        } catch {
            if lance { p.terminate() }
            suivi.terminer(code: 1, reste: Data())
        }
    }

    /// Le compte rendu va dans le dossier de la mission, les propositions de noeuds attendent une validation.
    public static func enregistrer(texte: String, dossier d: URL, nom: String) -> URL? {
        let morceaux = texte.components(separatedBy: "=== NOEUDS ===")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        let url = d.appendingPathComponent(nom)
        do { try morceaux[0].trimmingCharacters(in: .whitespacesAndNewlines).appending("\n").write(to: url, atomically: true, encoding: .utf8) } catch { return nil }
        if morceaux.count > 1 {
            let n = morceaux[1].trimmingCharacters(in: .whitespacesAndNewlines)
            if !n.isEmpty { ajouter("\n" + n + "\n", a: aValider) }
        }
        return url
    }
}
