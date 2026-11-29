import Foundation

public enum EvenementIA: Sendable {
    case pret
    case afficher(String)
    case dire(String, fini: Bool)
    case prete(String)
    case conseil(String)
    /// Ce qu'il ne faut surtout pas dire sur la question qui vient d'être posée.
    case evite(String)
    case stop(String)
    case rien
    case silence
    case indisponible(String)
    case ferme(String)
    case conso(Conso)
}

/// Ce que coûte la session de l'IA. Souffleur passe par `ia -p`, donc par ton abonnement à l'IA :
/// rien n'est facturé à l'appel, chaque tour consomme la fenêtre de 5 heures et la limite de la semaine.
public struct Conso: Sendable, Codable {
    public var cinqHeures: Double?
    public var finCinqHeures: Date?
    public var semaine: Double?
    public var finSemaine: Date?
    public var statut = "allowed"
    public var tours = 0
    public var entree = 0
    public var cacheLu = 0
    public var cacheEcrit = 0
    public var sortie = 0
    /// Taille du dernier tour : la base, l'historique de la session et le message.
    public var contexte = 0
    /// Prix public équivalent en dollars, que l'abonnement ne facture pas.
    public var equivalentUSD = 0.0
    public init() {}

    public var tokens: Int { entree + cacheLu + cacheEcrit + sortie }

    /// Lit un `rate_limit_event` de `ia -p`.
    public mutating func lireQuota(_ info: [String: Any]) {
        if let s = info["status"] as? String { statut = s }
        let fenetres = info["unifiedWindows"] as? [String: Any] ?? [:]
        if let c = fenetres["five_hour"] as? [String: Any] {
            cinqHeures = (c["utilization"] as? NSNumber)?.doubleValue
            finCinqHeures = (c["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        }
        if let c = fenetres["seven_day"] as? [String: Any] {
            semaine = (c["utilization"] as? NSNumber)?.doubleValue
            finSemaine = (c["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        }
    }
}

/// Garde une session de l'IA ouverte en arrière-plan, sans outils et sans accès aux fichiers.
/// Si elle tombe, l'app continue avec l'arbre local.
public final class LienIA: @unchecked Sendable {
    public var surEvenement: (@Sendable (EvenementIA) -> Void)?
    public let modele: String
    private let systeme: String
    private var process: Process?
    private var entree: FileHandle?
    private let file = DispatchQueue(label: "souffleur.ia")
    private var occupe = false
    private var enAttente: String?
    private var tampon = ""
    private var diseEnCours = false
    private var chrono: DispatchWorkItem?
    private var octets = Data()
    private var coutSession = 0.0
    public private(set) var conso = Conso()

    /// Une session relevée continue de compter là où l'ancienne s'est arrêtée.
    public func reprendre(_ c: Conso) {
        var c = c
        c.contexte = 0
        file.async { [weak self] in self?.conso = c }
    }

    public let secours: String

    /// Le modèle se change sans recompiler : variable SOUFFLEUR_MODELE, ou `modele:` dans le profil.
    /// Vide : l'outil d'IA prend son modèle par défaut.
    public static var modeleChoisi: String {
        ProcessInfo.processInfo.environment["SOUFFLEUR_MODELE"] ?? Profil.courant["modele"] ?? ""
    }

    /// Le modèle de repli si le premier est saturé : `modele_secours:` dans le profil, facultatif.
    public static var secoursChoisi: String { Profil.courant["modele_secours"] ?? "" }

    public init(systeme: String, modele: String = LienIA.modeleChoisi, secours: String = LienIA.secoursChoisi) {
        self.systeme = systeme
        self.modele = modele
        self.secours = secours
    }

    /// L'outil d'IA en ligne de commande : `commande_ia:` dans le profil, un nom ou un chemin complet.
    /// Il doit accepter `-p` avec des entrées et sorties en stream-json.
    public static func trouverCommande() -> String? {
        let fm = FileManager.default
        guard let nom = Profil.courant["commande_ia"], !nom.isEmpty else { return nil }
        if nom.contains("/") { return fm.isExecutableFile(atPath: (nom as NSString).expandingTildeInPath) ? (nom as NSString).expandingTildeInPath : nil }
        let home = fm.homeDirectoryForCurrentUser.path
        var chemins = ["\(home)/.npm-global/bin/\(nom)", "/opt/homebrew/bin/\(nom)", "/usr/local/bin/\(nom)", "\(home)/.local/bin/\(nom)"]
        if let nvm = try? fm.contentsOfDirectory(atPath: "\(home)/.nvm/versions/node") {
            for v in nvm.sorted().reversed() { chemins.insert("\(home)/.nvm/versions/node/\(v)/bin/\(nom)", at: 0) }
        }
        return chemins.first { fm.isExecutableFile(atPath: $0) }
    }

    /// Les options du modèle, seulement quand le profil en donne un.
    static func optionsModele(_ modele: String, secours: String = "") -> [String] {
        var o: [String] = []
        if !modele.isEmpty { o += ["--model", modele] }
        if !secours.isEmpty, secours != modele { o += ["--fallback-model", secours] }
        return o
    }

    public func demarrer(premier: String = "The call is about to start. Answer RIEN.") throws {
        guard let cmd = LienIA.trouverCommande() else { throw NSError(domain: "souffleur", code: 1, userInfo: [NSLocalizedDescriptionKey: T("Commande de l'IA introuvable")]) }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cmd)
        p.arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json",
                       "--include-partial-messages", "--verbose"] + LienIA.optionsModele(modele, secours: secours) + ["--effort", "low",
                       "--tools", "", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "",
                       "--system-prompt", systeme]
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        var env = ProcessInfo.processInfo.environment
        let dossier = URL(fileURLWithPath: cmd).deletingLastPathComponent().path
        env["PATH"] = "\(dossier):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        env["DISABLE_ERROR_REPORTING"] = "1"
        p.environment = env
        let vers = Pipe(), depuis = Pipe()
        p.standardInput = vers
        p.standardOutput = depuis
        p.standardError = Pipe()
        depuis.fileHandleForReading.readabilityHandler = { [weak self] h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            self?.file.async { self?.recevoir(d) }
        }
        p.terminationHandler = { [weak self] pr in
            self?.file.async {
                self?.occupe = false
                self?.surEvenement?(.ferme("code \(pr.terminationStatus)"))
            }
        }
        try p.run()
        process = p
        entree = vers.fileHandleForWriting
        envoyer(premier)
    }

    public func arreter() {
        surEvenement = nil
        file.async { [weak self] in
            self?.chrono?.cancel()
            self?.entree = nil
            self?.process?.terminate()
            self?.process = nil
        }
    }

    public var actif: Bool { process?.isRunning == true }

    /// Si une réponse est en cours, seul le dernier message attend.
    public func envoyer(_ message: String) {
        file.async { [weak self] in
            guard let self else { return }
            if self.occupe {
                self.enAttente = (self.enAttente.map { $0 + "\n" } ?? "") + message
                return
            }
            self.ecrire(message)
        }
    }

    private func ecrire(_ message: String) {
        let obj: [String: Any] = ["type": "user", "message": ["role": "user", "content": message]]
        guard let d = try? JSONSerialization.data(withJSONObject: obj), let h = entree else { return }
        occupe = true
        tampon = ""
        diseEnCours = false
        do {
            try h.write(contentsOf: d + Data([0x0A]))
        } catch {
            occupe = false
            surEvenement?(.ferme("écriture impossible"))
            return
        }
        chrono?.cancel()
        let c = DispatchWorkItem { [weak self] in self?.surEvenement?(.silence) }
        chrono = c
        file.asyncAfter(deadline: .now() + 6, execute: c)
    }

    private func recevoir(_ d: Data) {
        octets.append(d)
        while let i = octets.firstIndex(of: 0x0A) {
            let ligne = octets.subdata(in: octets.startIndex..<i)
            octets.removeSubrange(octets.startIndex...i)
            traiter(ligne)
        }
    }

    private func traiter(_ d: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let type = o["type"] as? String else { return }
        if type == "stream_event", let ev = o["event"] as? [String: Any], ev["type"] as? String == "content_block_delta",
           let delta = ev["delta"] as? [String: Any], delta["type"] as? String == "text_delta", let t = delta["text"] as? String {
            chrono?.cancel()
            tampon += t
            analyser(fini: false)
        } else if type == "rate_limit_event", let info = o["rate_limit_info"] as? [String: Any] {
            conso.lireQuota(info)
            surEvenement?(.conso(conso))
        } else if type == "result" {
            chrono?.cancel()
            analyser(fini: true)
            // Après les commandes : le compte marque la fin du tour.
            compter(o)
            occupe = false
            // Quota atteint ou refus : la session reste ouverte mais ne répondra plus.
            if o["is_error"] as? Bool == true {
                surEvenement?(.indisponible((o["result"] as? String) ?? "erreur"))
                enAttente = nil
                return
            }
            if let m = enAttente {
                enAttente = nil
                ecrire(m)
            }
        }
    }

    private func compter(_ o: [String: Any]) {
        let u = o["usage"] as? [String: Any] ?? [:]
        func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
        conso.tours += 1
        conso.entree += n("input_tokens")
        conso.cacheLu += n("cache_read_input_tokens")
        conso.cacheEcrit += n("cache_creation_input_tokens")
        conso.sortie += n("output_tokens")
        conso.contexte = n("input_tokens") + n("cache_read_input_tokens") + n("cache_creation_input_tokens")
        // Le coût du résultat est celui de la session entière : seule la différence revient à ce tour.
        if let c = (o["total_cost_usd"] as? NSNumber)?.doubleValue {
            conso.equivalentUSD += c >= coutSession ? c - coutSession : c
            coutSession = c
        }
        surEvenement?(.conso(conso))
    }

    /// Protocole : une ligne par commande, RIEN, AFFICHER, DIRE, PRET, STOP, CONSEIL ou EVITE.
    /// Ces mots-clés sont fixes, quelle que soit la langue : la consigne les impose à l'IA.
    private func analyser(fini: Bool) {
        var lignes = tampon.components(separatedBy: "\n")
        let partielle = fini ? "" : (lignes.popLast() ?? "")
        for l in lignes {
            commande(l, fini: true)
        }
        tampon = partielle
        if !fini, LienIA.motDeTete(partielle) == "DIRE", partielle.count > 5 {
            diseEnCours = true
            surEvenement?(.dire(LienIA.reste(partielle), fini: false))
        }
    }

    private func commande(_ brut: String, fini: Bool) {
        let l = brut.trimmingCharacters(in: .whitespaces)
        guard !l.isEmpty else { return }
        switch LienIA.motDeTete(l) {
        case "AFFICHER": surEvenement?(.afficher(LienIA.reste(l)))
        case "DIRE": surEvenement?(.dire(LienIA.reste(l), fini: true))
        case "CONSEIL": surEvenement?(.conseil(LienIA.reste(l)))
        case "EVITE": surEvenement?(.evite(LienIA.reste(l)))
        case "PRET": surEvenement?(.prete(LienIA.reste(l)))
        case "STOP": surEvenement?(.stop(LienIA.reste(l)))
        case "RIEN": surEvenement?(.rien)
        default: break
        }
    }

    static func motDeTete(_ l: String) -> String {
        String(l.prefix { $0.isLetter }).uppercased()
    }

    static func reste(_ l: String) -> String {
        var s = l.drop { $0.isLetter }
        s = s.drop { $0 == ":" || $0 == " " }
        return String(s).trimmingCharacters(in: .whitespaces)
    }

    /// Les nombres d'un texte de l'IA qui n'existent ni dans la base ni dans ce qui vient d'être dit.
    private static let reNombre = try? NSRegularExpression(pattern: "\\d[\\d\\s.,]*\\d(?:\\s?%)?|\\d(?:\\s?%)?")

    /// Les nombres d'un texte. Sur la base entière, à calculer une fois : l'appel coûte cher.
    public static func nombres(_ s: String) -> Set<String> {
        let ns = s as NSString
        let r = reNombre?.matches(in: s, range: NSRange(location: 0, length: ns.length)) ?? []
        return Set(r.map { ns.substring(with: $0.range).filter { !$0.isWhitespace && $0 != "," } })
    }

    public static func chiffresInconnus(_ texte: String, connus: Set<String>) -> [String] {
        Array(nombres(texte).subtracting(connus)).sorted()
    }

    public static func chiffresInconnus(_ texte: String, connus: String) -> [String] {
        chiffresInconnus(texte, connus: nombres(connus))
    }
}

public enum Consigne {
    /// « Project length | Six months » donne le sujet et le texte.
    public static func decouper(_ brut: String) -> (sujet: String, texte: String)? {
        guard let r = brut.range(of: "|") else { return nil }
        return (brut[..<r.lowerBound].trimmingCharacters(in: .whitespaces), brut[r.upperBound...].trimmingCharacters(in: .whitespaces))
    }

    /// La consigne du direct : `consignes/souffleur.md` du dossier de contenu, variables remplies depuis le profil.
    /// La base est ajoutée à la fin, après « BASE: ».
    public static func systeme(base: String, participants: String?) -> String {
        let v = Profil.courant.variables(participants: participants)
        let modele = Consignes.lire("souffleur") ?? """
        You prompt {{prenom}} live during a professional call. Answer RIEN unless a question targets {{prenom}}. \
        Then write DIRE subject | opener | text, in the language of the person speaking, two short spoken sentences, using only the BASE.
        """
        return remplir(modele, v) + "\n\nBASE:\n" + base
    }

    /// Un tour du direct. Les étiquettes (PRESENT, CALL, VARIANT, CAPTIONS, ONGOING, ME, SCREEN, CANDIDATES, ACTION)
    /// sont celles que décrit `consignes/souffleur.md` : changer l'une impose de changer l'autre.
    public static func tour(eux: String, variante: String = "", enCours: Bool = false, moi: String, ecran: String, candidats: [Node], langue: Lang, action: String? = nil, qui: String? = nil, sousTitres: String = "", presents: String = "") -> String {
        var s = ""
        if !presents.isEmpty { s += "PRESENT: \(presents)\n" }
        if !eux.isEmpty { s += "CALL\(qui.map { " (\($0))" } ?? ""): \(eux)\n" }
        if !variante.isEmpty { s += "VARIANT: \(variante)\n" }
        if !sousTitres.isEmpty { s += "CAPTIONS:\n\(sousTitres)\n" }
        if enCours { s += "ONGOING\n" }
        if !moi.isEmpty { s += "ME: \(moi)\n" }
        if !ecran.isEmpty { s += "SCREEN: \(ecran)\n" }
        if !candidats.isEmpty {
            s += "CANDIDATES:\n"
            for n in candidats {
                // Trente mots suffisent pour juger si le candidat répond : chaque mot envoyé est payé à chaque tour.
                let r = n.r.map { $0[langue] }.joined(separator: " ").split(separator: " ").prefix(30).joined(separator: " ")
                s += "[\(n.id)] \(n.q[langue]) => \(r)\n"
            }
        }
        if let action { s += "ACTION: \(action)\n" }
        return s
    }
}
