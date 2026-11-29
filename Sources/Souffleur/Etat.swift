import AVFAudio
import AppKit
import CoreAudio
import Foundation
import NaturalLanguage
import SouffleurCore
import SwiftUI
import Translation

enum EtatIle: Equatable {
    case repos
    case direct
    case prompteur
    case menu
}

/// Une réponse ouverte dans l'île. Plusieurs questions donnent plusieurs réponses numérotées.
/// Un petit pop-up : ce que tu pourrais dire si on t'interroge.
struct Pop: Identifiable, Equatable {
    let id = UUID()
    var sujet: String
    var texte: String
}

struct Reponse: Identifiable, Equatable {
    var accroche = ""
    var lue = false
    let id = UUID()
    var sujet: String
    var texte: String
    var fini: Bool
    var noeud: String?
    var prete: Bool
}

enum Ecran: Equatable {
    case accueil
    case noeud(String)
    case libre
    case branche(String)
    case secours
    case rapport
}

@MainActor
final class Etat: ObservableObject {
    @Published var arbre: Arbre
    @Published var moteur: Moteur
    let prononciation: Prononciation
    let lexique: Lexique
    /// Définitions des mots techniques entendus dans le call, en bas de l'île.
    @Published var definitions: [Definition] = []
    private var definitionsVues: [String: Date] = [:]
    let dossierPacks: URL
    var missions: [URL] = []

    @Published var mission: URL? { didSet { recharger(); UserDefaults.standard.set(mission?.path, forKey: "mission") } }
    @Published var langue: Lang {
        didSet {
            UserDefaults.standard.set(langue.rawValue, forKey: "langue")
            miseEnLignes()
            if ecoute { Task { await changerLangueEcoute() } }
        }
    }
    @Published var taille: Double { didSet { UserDefaults.standard.set(taille, forKey: "taille") } }
    @Published var ecran: Ecran = .accueil
    @Published var ile: EtatIle = .repos
    @Published var encoche = CGSize(width: 180, height: 37)
    var surTaille: ((CGSize) -> Void)?
    private var replisPrevu: Task<Void, Never>?
    var pile: [Ecran] = []

    @Published var texteLibre = ""
    @Published var libreFini = true
    @Published var chiffresDouteux: [String] = []
    @Published var version = 0
    @Published var plus = false
    @Published var lignes: [String] = [] { didSet { lignesStylees = Etat.styler(lignes, langue: Etat.langueDe(lignes.joined(separator: " "), sinon: langue)) } }
    /// Les mots porteurs (noms, nombres) en gras : ils guident la voix et l'œil.
    @Published var lignesStylees: [AttributedString] = []
    /// Phrase d'accroche facultative, lue avant la réponse pour gagner deux secondes.
    @Published var accroche = ""

    /// Mots de liaison : en gris sur le prompteur, ce qui compte (noms, chiffres) reste en gras.
    static let liaisons: Set<String> = Langues.tous(\.grises)
    static let tournures: [String] = Langues.mots(.etrangere).tournures + Langues.mots(.maison).tournures

    static func styler(_ lignes: [String], langue: Lang) -> [AttributedString] {
        let tagger = NLTagger(tagSchemes: [.lexicalClass])
        return lignes.map { l in
            var a = AttributedString(l)
            tagger.string = l
            tagger.setLanguage(Langues.nl(langue), range: l.startIndex..<l.endIndex)
            tagger.enumerateTags(in: l.startIndex..<l.endIndex, unit: .word, scheme: .lexicalClass, options: [.omitWhitespace, .omitPunctuation]) { tag, r in
                guard let ar = Range(r, in: a) else { return true }
                if tag == .noun || tag == .number { a[ar].inlinePresentationIntent = .stronglyEmphasized }
                else if liaisons.contains(Texte.plier(String(l[r]))) { a[ar].foregroundColor = .gray }
                return true
            }
            // Les tournures de liaison en plusieurs mots, grisées elles aussi : on peut les dire ou les sauter.
            for t in tournures {
                var debut = l.startIndex
                while let r = l.range(of: t, options: [.caseInsensitive], range: debut..<l.endIndex) {
                    if let ar = Range(r, in: a) { a[ar].foregroundColor = .gray; a[ar].inlinePresentationIntent = nil }
                    debut = r.upperBound
                }
            }
            return a
        }
    }
    @Published var ligne = 0
    @Published var recherche = "" { didSet { chercher() } }
    @Published var resultats: [Resultat] = []
    @Published var focusRecherche = 0

    @Published var ecoute = false
    @Published var entendu = ""
    @Published var propositions: [Resultat] = []
    @Published var conseil: String?
    /// Vrai quand le conseil dit ce qu'il ne faut surtout pas dire : il s'affiche en rouge.
    @Published var conseilPiege = false
    @Published var ia = false
    @Published var confirmerIA = false
    @Published var reponses: [Reponse] = []
    @Published var active: UUID?
    @Published var iaReflechit = false
    /// Dernier état connu du quota de l'abonnement à l'IA, gardé entre deux lancements.
    @Published var quota: Conso? = Etat.quotaGarde()
    private var quotaPrevenu = false
    @Published var pops: [Pop] = []
    @Published var tousHints = false
    @Published var rapportFichier: URL?
    @Published var presents: [String] = []
    @Published var nombreCall: Int?
    @Published var orateur: String?
    @Published var reunionTeams = false
    @Published var sousTitresTeams = false
    @Published var accesTeamsManquant = false
    private var presentsEnvoyes = ""
    private var sousTitresRecents: [SousTitre] = []
    private var derniersTitres: [String: String] = [:]
    private var orateurVu = Date.distantPast
    private let lecteurTeams = LecteurTeams()
    @Published var alerteStop: String?
    @Published var essaiActif = false
    private var debutParole = Date.distantPast
    private var dernierEnvoiMoi = Date.distantPast
    private var longAlerte = false
    @Published var reperes: Bool { didSet { UserDefaults.standard.set(reperes, forKey: "reperes"); miseEnLignes() } }
    @Published var signal = false
    @Published var noteSignal = ""
    @Published var focusSignal = 0
    /// Un message s'efface seul après huit secondes : un avertissement périmé ressemble à un bug.
    @Published var message: String? {
        didSet {
            guard let m = message else { return }
            noter("message", ["texte": m])
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(8))
                if self?.message == m { self?.message = nil }
            }
        }
    }
    @Published var callDetecte = false
    @Published var langueAInstaller = false
    @Published var rapport = ""
    /// L'avancement du compte rendu pendant que l'IA le rédige, de 0 à 1 ; nil quand rien n'est en cours.
    @Published var rapportAvancement: Double?
    @Published var rapportEtape = ""
    @Published var memoire = true
    @Published var niveauEux: [CGFloat] = Array(repeating: 0, count: 5)
    @Published var parle: Canal = .eux
    @Published var traduit = ""
    @Published var traductionPrete = false
    @Published var demanderTraduction = false
    @Published var debutEcoute = Date()
    private var traduction2: Task<Void, Never>?
    private var compteurTraduction = 0
    private let traducteur = Traducteur()
    private var essai: FileHandle?
    private var battement: Task<Void, Never>?
    private var dossierEssais: URL { Memoire.essais }
    private var enEssai: Bool { UserDefaults.standard.bool(forKey: "essai") }

    private let trEux = Transcripteur(canal: .eux)
    private let trVariante = Transcripteur(canal: .eux, moteur: .dictee)
    private var variante = ""
    private var phraseEux = ""
    /// Vrai si l'IA a répondu depuis le début de la phrase en cours. Un « rien » ne compte pas.
    private var reponsePourPhrase: Bool {
        get { derniereReponse > debutPhrase }
        set { if newValue { derniereReponse = Date() } }
    }
    private var derniereReponse = Date.distantPast
    private var debutPhrase = Date.distantPast
    private var phraseNeuve = true
    private var derniereVoixEux = Date.distantPast
    private var dernierEnvoi = Date.distantPast
    private var dernierAffichage = Date.distantPast
    private var carteFlux: UUID?
    private let trMoi = Transcripteur(canal: .moi)
    private let capture = CaptureSysteme()
    private let micro = CaptureMicro()
    private var lien: LienIA?
    private var journal = Journal()
    private var suivi = SuiviVoix(lignes: [])
    private var eux = ""
    private var moi = ""
    private var derniereVoixMoi = Date.distantPast
    private var derniereQuestion: (texte: String, quand: Date)?
    private var envoiPrevu: Task<Void, Never>?
    private var analysePrevue: Task<Void, Never>?
    private var dejaTraite = ""
    /// Ce que les autres disent sans rien demander : envoyé avec la prochaine question, ou toutes les minutes.
    private var enReserve = ""
    private var derniereReserve = Date()
    /// Au-delà, la session de l'IA est relevée par une neuve : chaque tour relit tout l'historique.
    // 110 k depuis le 2026-11-09 : la base seule pèse 63 k, à 75 k la session était relevée tous les vingt tours.
    private let seuilReleve = 110_000
    private var derniereReleve = Date.distantPast
    private var dernieresPropositions = Date.distantPast
    private var derniereAnalyse = ""
    private var effacement: Task<Void, Never>?
    private var surveillance: Task<Void, Never>?
    private var connus = Set<String>()
    private var vocabulaire: [String] = []
    private var relances = 0
    private var ignorerDetectionJusque = Date.distantPast

    init() {
        let fm = FileManager.default
        let packs = fm.fileExists(atPath: Memoire.arbre.path) ? Memoire.arbre : (Bundle.main.resourceURL?.appendingPathComponent("modele/arbre") ?? Memoire.arbre)
        dossierPacks = packs
        prononciation = Prononciation(url: packs.appendingPathComponent("prononciation.txt"))
        lexique = Lexique(url: packs.appendingPathComponent("definitions.txt"))
        let d = UserDefaults.standard
        langue = Lang(rawValue: d.string(forKey: "langue") ?? "etrangere") ?? .etrangere
        taille = d.object(forKey: "taille") as? Double ?? 25
        reperes = d.bool(forKey: "reperes")
        let m = Etat.trouverMissions()
        missions = m
        let choisie = d.string(forKey: "mission").flatMap { p in m.first { $0.path == p } }
        var a = Parser.charger(dossiers: [packs], missions: choisie.map { [$0] } ?? []).0
        Memoire.charger(dans: &a)
        arbre = a
        moteur = Moteur(arbre: a)
        mission = choisie
        connus = []
        chargerSens()
        surveillerAppels()
        sonderQuota()
        // La traduction installée une fois l'est pour de bon : le bouton ne doit apparaître que si elle manque.
        Task { [weak self] in
            guard let self else { return }
            self.traductionPrete = await self.traducteur.prete()
        }
    }

    private func chargerSens() {
        let m = moteur
        Task.detached(priority: .utility) { m.chargerSens() }
    }

    static func trouverMissions() -> [URL] {
        let fichiers = (try? FileManager.default.contentsOfDirectory(at: Memoire.missions, includingPropertiesForKeys: nil)) ?? []
        return fichiers.filter { $0.pathExtension == "md" }.sorted { $0.path < $1.path }
    }

    func recharger() {
        var a = Parser.charger(dossiers: [dossierPacks], missions: mission.map { [$0] } ?? []).0
        Memoire.charger(dans: &a)
        arbre = a
        moteur = Moteur(arbre: a)
        connus = []
        chargerSens()
    }

    // MARK: Navigation

    func aller(_ e: Ecran) {
        if ecran != e { pile.append(ecran); ecran = e }
        recherche = ""
        plus = false
        miseEnLignes()
        replisPrevu?.cancel()
        switch e {
        case .noeud, .libre: ile = .prompteur
        default: ile = .menu
        }
    }

    func ouvrirRecherche() {
        ouvrirMenu()
        focusRecherche += 1
    }

    func ouvrirMenu() {
        replisPrevu?.cancel()
        ile = .menu
    }

    /// L'île se referme sur l'encoche. Les propositions en cours restent comptées.
    func replier() {
        replisPrevu?.cancel()
        recherche = ""
        ile = ecoute ? .direct : .repos
    }

    func basculerIle() {
        if ecoute {
            // Pendant un call, l'île reste ouverte : un clic passe de la vue directe à la réponse.
            ile = ile == .direct && active != nil ? .prompteur : .direct
        } else if ile == .repos {
            if !propositions.isEmpty { ile = .direct }
            else if case .noeud = ecran { ile = .prompteur }
            else if ecran == .libre { ile = .prompteur }
            else { ile = .menu }
        } else {
            replier()
        }
    }

    private func montrerPropositions() {
        guard ile == .repos || ile == .direct else { return }
        ile = .direct
        replisPrevu?.cancel()
        replisPrevu = Task { [weak self] in
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled, let self, self.ile == .direct else { return }
            self.propositions = []
            if !self.ecoute, self.reponses.isEmpty { self.ile = .repos }
        }
    }

    func ouvrir(_ id: String, parIA: Bool = false) {
        guard arbre.noeuds[id] != nil else { return }
        if let d = derniereQuestion, !parIA, memoire, ecoute, !enEssai, Date().timeIntervalSince(d.quand) < 25 {
            Memoire.retenir(phrase: d.texte, noeud: id)
            derniereQuestion = nil
        }
        noter("ouvrir", ["id": id, "ia": parIA])
        journal.vus.append(id)
        propositions = []
        aller(.noeud(id))
    }

    func retour() {
        guard let e = pile.popLast() else {
            replier()
            return
        }
        ecran = e
        plus = false
        miseEnLignes()
        switch e {
        case .noeud, .libre: ile = .prompteur
        default: ile = .menu
        }
    }

    /// Toujours deux aides : les phrases de secours tout de suite, et l'IA qui propose quoi dire maintenant.
    func secours() {
        aller(.secours)
        if ia {
            eux = phraseEux
            envoyerTour(action: "\(Profil.courant.appel) is stuck. Give a short, safe answer to say right now, or a sentence to buy time. If nobody has asked a question, give instead, in a DIRE whose subject is Question, the next useful question to ask, preferably from the questions to ask in the BASE.")
        }
    }

    /// Après la dernière ligne, l'île revient à la vue directe.
    func ligneSuivante() {
        if ligne + 1 < lignes.count { ligne += 1 }
        else if let a = active, let i = reponses.firstIndex(where: { $0.id == a }), i + 1 < reponses.count { activer(reponses[i + 1].id) }
        else if ecoute { ile = .direct }
        else { replier() }
    }
    func lignePrecedente() { if ligne > 0 { ligne -= 1 } }

    func basculerLangue() { if Langues.bilingue { langue = langue.other } }

    var noeudCourant: Node? {
        if case .noeud(let id) = ecran { return arbre.noeuds[id] }
        return nil
    }

    var texteCourant: String {
        switch ecran {
        case .noeud:
            guard let n = noeudCourant else { return "" }
            if plus, let p = n.p { return arbre.texte(p[langue]) }
            return n.r.map { arbre.texte($0[langue]) }.joined(separator: " ")
        case .libre: return texteLibre
        default: return ""
        }
    }

    /// La réponse dans ta langue, sous le prompteur, quand le call est dans l'autre.
    var traduction: String {
        guard langue == .etrangere, Langues.bilingue, let n = noeudCourant else { return "" }
        if plus, let p = n.p { return arbre.texte(p.maison) }
        return n.r.map { arbre.texte($0.maison) }.joined(separator: " ")
    }

    var suites: [Node] {
        (noeudCourant?.suites ?? []).compactMap { arbre.noeuds[$0] }
    }

    /// Langue d'une réponse : un collègue peut te parler dans ta langue pendant un call dans l'autre,
    /// et l'IA répond alors dans ta langue.
    static func langueDe(_ t: String, sinon defaut: Lang) -> Lang {
        let m = Texte.mots(t)
        guard m.count >= 4 else { return defaut }
        let a = Langues.mots(.maison).reperes, b = Langues.mots(.etrangere).reperes
        let na = m.filter { a.contains($0) }.count, nb = m.filter { b.contains($0) }.count
        if na > nb + 1 { return .maison }
        if nb > na + 1 { return .etrangere }
        return defaut
    }

    private func lignesPour(_ t: String) -> [String] {
        let l = Etat.langueDe(t, sinon: langue)
        let dit = Nombres.enLettres(t, langue: l)
        // Autant de mots par ligne que la largeur le permet, sans retour à la ligne forcé.
        let mots = max(6, Int(780 / (taille * 0.55) / 5.6))
        return reperes ? Prompteur.reperes(dit, langue: l) : Prompteur.lignes(dit, langue: l, mots: mots)
    }

    func miseEnLignes() {
        lignes = lignesPour(texteCourant)
        ligne = 0
        suivi = SuiviVoix(lignes: lignes)
    }

    func choisir(_ i: Int) {
        if !reponses.isEmpty {
            if i < reponses.count { activer(reponses[i].id) }
            return
        }
        if i < propositions.count { ouvrir(propositions[i].id) }
        else if i - propositions.count < suites.count { ouvrir(suites[i - propositions.count].id) }
    }

    func chercher() {
        let q = recherche.trimmingCharacters(in: .whitespaces)
        resultats = q.isEmpty ? [] : moteur.chercher(q, courant: noeudCourant?.id, saisie: true, limite: 7)
    }

    func validerRecherche() {
        if let r = resultats.first { ouvrir(r.id) }
    }

    // MARK: Écoute

    var locale: Locale { Langues.locale(langue) }
    /// Le second moteur écoute l'autre langue : un collègue peut te parler dans ta langue pendant le call.
    var localeVariante: Locale { Langues.locale(langue.other) }

    func basculerEcoute() {
        if ecoute { arreterEcoute() } else { demarrerCall(avecIA: true) }
    }

    func demarrerEcoute() async {
        callDetecte = false
        if ile == .direct, propositions.isEmpty { ile = .repos }
        guard await Transcripteur.langueInstallee(locale) else {
            langueAInstaller = true
            return
        }
        journal = Journal()
        vocabulaire = Base.lexique(dossierPacks.appendingPathComponent("lexique.txt"))
        trEux.surSegment = { s in Task { @MainActor [weak self] in self?.recevoir(s) } }
        trMoi.surSegment = { s in Task { @MainActor [weak self] in self?.recevoir(s) } }
        let limite = Limiteur()
        trVariante.surSegment = { s in Task { @MainActor [weak self] in self?.variante = s.texte } }
        capture.surBuffer = { [trEux, trVariante] b in
            trEux.recevoir(b)
            trVariante.recevoir(b)
            if limite.passe(), let n = Niveau.rms(b) { Task { @MainActor [weak self] in self?.niveau(n) } }
        }
        micro.surBuffer = { [trMoi] b in trMoi.recevoir(b) }
        capture.surArret = { m in Task { @MainActor [weak self] in self?.relancerCapture(m) } }
        do {
            try await trEux.demarrer(locale: locale, vocabulaire: vocabulaire)
            if Langues.bilingue { try? await trVariante.demarrer(locale: localeVariante, vocabulaire: vocabulaire) }
            try await capture.demarrer()
        } catch {
            message = T("Écoute impossible. Le script reste utilisable.") + " " + error.localizedDescription
            return
        }
        ouvrirEssai()
        let microOK = await AVAudioApplication.requestRecordPermission()
        noter("micro", ["autorise": microOK])
        do {
            guard microOK else { throw ErreurEcoute.pasDeFormat }
            try await trMoi.demarrer(locale: locale, vocabulaire: [])
            try micro.demarrer()
            noter("micro_choisi", ["nom": micro.micro])
        } catch {
            message = T("Micro non autorisé : Réglages Système, Confidentialité, Micro, puis coche Souffleur.")
        }
        ecoute = true
        debutEcoute = Date()
        message = nil
        traductionPrete = await traducteur.prete()
        if ile == .repos { ile = .direct }
        surveillerEcoute()
    }

    private func changerLangueEcoute() async {
        guard await Transcripteur.langueInstallee(locale) else {
            langueAInstaller = true
            return
        }
        await trEux.arreter()
        await trVariante.arreter()
        await trMoi.arreter()
        try? await trEux.demarrer(locale: locale, vocabulaire: vocabulaire)
        if Langues.bilingue { try? await trVariante.demarrer(locale: localeVariante, vocabulaire: vocabulaire) }
        try? await trMoi.demarrer(locale: locale, vocabulaire: [])
    }

    func arreterEcoute() {
        noter("arret")
        ecoute = false
        surveillance?.cancel()
        envoiPrevu?.cancel()
        micro.arreter()
        Task {
            await capture.arreter()
            await trEux.arreter()
            await trVariante.arreter()
            await trMoi.arreter()
        }
        entendu = ""
        traduit = ""
        niveauEux = Array(repeating: 0, count: 5)
        propositions = []
        if ile == .direct { ile = .repos }
    }

    private func niveau(_ n: Float) {
        var h = niveauEux
        h.removeFirst()
        h.append(CGFloat(min(1, n * 9)))
        niveauEux = h
    }

    nonisolated static func duree(depuis d: Date, a: Date) -> String {
        let s = max(0, Int(a.timeIntervalSince(d)))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// La traduction suit la voix sans la ralentir : seule la dernière phrase compte.
    private func traduire(_ texte: String) {
        guard langue == .etrangere, Langues.bilingue else {
            traduit = ""
            return
        }
        traduction2?.cancel()
        compteurTraduction += 1
        let n = compteurTraduction
        traduction2 = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled, let self else { return }
            guard let t = await self.traducteur.traduire(texte) else { return }
            if n == self.compteurTraduction { self.traduit = t }
        }
    }

    private func relancerCapture(_ raison: String) {
        guard ecoute else { return }
        message = T("Son coupé, je relance l'écoute.")
        Task {
            try? await Task.sleep(for: .seconds(1))
            try? await capture.demarrer()
            message = nil
        }
    }

    /// Si la transcription se tait alors que l'écoute est active, on repart sans rien perdre du script.
    private func surveillerEcoute() {
        surveillance?.cancel()
        surveillance = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(45))
                guard let self, self.ecoute else { return }
                if Date().timeIntervalSince(self.trEux.dernierResultat) > 120 {
                    await self.trEux.arreter()
                    try? await self.trEux.demarrer(locale: self.locale, vocabulaire: self.vocabulaire)
                }
            }
        }
    }

    private func recevoir(_ s: Segment) {
        switch s.canal {
        case .moi:
            if Tour.echo(s.texte, de: phraseEux) { return }
            // Pendant que les autres parlent, le micro entend surtout le haut-parleur.
            if !s.final, Date().timeIntervalSince(derniereVoixEux) < 0.8 { return }
            if Date().timeIntervalSince(derniereVoixMoi) > 2.5 {
                debutParole = Date()
                longAlerte = false
            }
            derniereVoixMoi = Date()
            parle = .moi
            if !longAlerte, Date().timeIntervalSince(debutParole) > 50 {
                longAlerte = true
                alerter(T("Conclus, ça fait 50 secondes"))
            }
            // Le texte ne suit plus la voix : il allait trop vite. Tu fais défiler toi-même.
            if s.final {
                noter("moi", ["texte": s.texte])
                moi += " " + s.texte
                journal.prises.append(.init(quand: Date(), canal: .moi, texte: s.texte))
                // L'IA t'écoute aussi, pour t'arrêter si tu dérapes.
                // Un tour coûte du quota : seulement les vraies tirades, au plus une fois toutes les 20 secondes.
                if ia, moi.split(separator: " ").count >= 12, Date().timeIntervalSince(dernierEnvoiMoi) > 20 {
                    dernierEnvoiMoi = Date()
                    envoyerTour(action: nil, surMoi: true)
                }
            }
        case .eux:
            entendu = s.texte
            phraseEux = s.texte
            definir(s.texte)
            parle = .eux
            derniereVoixEux = Date()
            if phraseNeuve {
                phraseNeuve = false
                debutPhrase = Date()
            }
            traduire(s.texte)
            analysePrevue?.cancel()
            if s.final {
                noter("eux", ["texte": s.texte, "variante": variante])
                journal.prises.append(.init(quand: Date(), canal: .eux, texte: s.texte, qui: orateur))
                traiterEux(s.texte, fini: true)
                dejaTraite = ""
                phraseNeuve = true
            } else {
                anticiper(s.texte)
                // Une phrase sans pause n'est finalisée que tard. On réagit dès qu'ils respirent.
                let t = s.texte
                analysePrevue = Task { [weak self] in
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled else { return }
                    self?.anticiper(t)
                }
            }
        }
    }

    /// Dès que la question se comprend, L'IA prépare la réponse sans attendre la fin de la phrase.
    private func anticiper(_ t: String) {
        // Chaque envoi partiel occupe L'IA près d'une seconde : un seul, quand la question se comprend.
        guard ia, lien != nil, t != dejaTraite, t.split(separator: " ").count >= 7,
              Tour.question(t), Tour.utile(t), !reponsePourPhrase, Date().timeIntervalSince(dernierEnvoi) > 3 else { return }
        dejaTraite = t
        eux = viderReserve() + t
        envoyerTour(action: nil, enCours: true)
    }

    /// Un mot de plus ne relance rien. Seul un vrai complément repart vers l'IA.
    private func traiterEux(_ texte: String, fini: Bool) {
        let suite = !dejaTraite.isEmpty && texte.hasPrefix(dejaTraite) ? String(texte.dropFirst(dejaTraite.count)) : texte
        guard fini || texte != dejaTraite else { return }
        derniereQuestion = (texte, Date())
        analyser(texte)
        let nouveau = reponsePourPhrase ? Tour.utile(suite) : Tour.utile(texte)
        dejaTraite = texte
        guard ia, nouveau else { return }
        // Bavardage et exposé d'un collègue attendent en réserve : ils partent avec la prochaine question,
        // ou au bout d'une minute pour que l'IA puisse préparer un hint.
        if !Tour.appel(texte), !Tour.appel(variante) {
            if enReserve.isEmpty { derniereReserve = Date() }
            enReserve += " " + texte
            if Texte.mots(enReserve).count < 70, Date().timeIntervalSince(derniereReserve) < 60 { return }
            eux = viderReserve()
        } else {
            eux = viderReserve() + texte
        }
        envoyerTour(action: nil, enCours: !fini)
    }

    /// Un mot technique entendu s'affiche 25 secondes avec sa définition, puis ne revient pas avant 3 minutes.
    private func definir(_ texte: String) {
        let maintenant = Date()
        for (mot, sens) in lexique.dans(texte, limite: 2).reversed() {
            if let v = definitionsVues[mot], maintenant.timeIntervalSince(v) < 180 { continue }
            definitionsVues[mot] = maintenant
            let d = Definition(mot: mot, sens: sens)
            definitions.insert(d, at: 0)
            if definitions.count > 2 { definitions.removeLast() }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(25))
                self?.definitions.removeAll { $0.id == d.id }
            }
        }
    }

    private func viderReserve() -> String {
        let r = enReserve.split(separator: " ").suffix(120).joined(separator: " ")
        enReserve = ""
        derniereReserve = Date()
        return r.isEmpty ? "" : r + " "
    }

    /// « …, and how… » : la seconde question repart en phrase neuve. Les mots viennent des deux langues du profil.
    static let doubleQuestion: String = {
        func alt(_ s: Set<String>) -> String { s.sorted().map(NSRegularExpression.escapedPattern).joined(separator: "|") }
        let et = alt(Langues.tous(\.et)), q = alt(Langues.tous(\.interrogatifs))
        return "(?i),? (\(et)) (\(q))\\b"
    }()

    private func analyser(_ phrase: String) {
        guard phrase.split(separator: " ").count >= 2 else { return }
        // Deux questions d'affilée donnent deux propositions, la plus récente d'abord.
        let coupee = phrase.replacingOccurrences(of: Etat.doubleQuestion, with: ". $2", options: .regularExpression)
        let morceaux = coupee.split(whereSeparator: { ".?!".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.split(separator: " ").count >= 3 }
        var vus = Set<String>()
        var bons: [Resultat] = []
        for m in (morceaux.count > 1 ? morceaux.reversed() : [phrase]) {
            for (i, r) in moteur.chercher(m, courant: noeudCourant?.id, limite: morceaux.count > 1 ? 2 : 3).enumerated() where r.score >= (i == 0 ? 0.45 : 0.6) {
                if vus.insert(r.id).inserted { bons.append(r) }
            }
        }
        // Sans l'IA, l'app propose et tu valides d'une touche : elle n'ouvre rien seule.
        // Les propositions récentes restent, car une double question arrive parfois en deux morceaux.
        // Une même phrase qui s'allonge remplace ses propositions au lieu de les empiler.
        let memePhrase = !derniereAnalyse.isEmpty && phrase.hasPrefix(String(derniereAnalyse.prefix(24)))
        if !memePhrase, Date().timeIntervalSince(dernieresPropositions) < 30 {
            for r in propositions where !bons.contains(where: { $0.id == r.id }) { bons.append(r) }
        }
        derniereAnalyse = phrase
        if !bons.isEmpty { dernieresPropositions = Date() }
        noter("propositions", ["phrase": phrase, "ids": bons.map(\.id), "scores": bons.map(\.score)])
        // Avec l'IA, c'est lui qui répond : les propositions locales ne servent que de candidats.
        // Une phrase sans résultat n'efface jamais ce qui est affiché : il faut avoir le temps de le lire.
        if !bons.isEmpty, !ia {
            propositions = Array(bons.prefix(3))
            montrerPropositions()
            prevoirEffacement()
        }
        if bons.isEmpty, phrase.contains("?") { journal.sansReponse.append(phrase) }
    }

    private func prevoirEffacement() {
        effacement?.cancel()
        effacement = Task { [weak self] in
            try? await Task.sleep(for: .seconds(25))
            guard !Task.isCancelled else { return }
            self?.propositions = []
        }
    }

    /// Tu as commencé à lire ce qui est affiché : plus rien ne doit bouger sous tes yeux.
    var lectureCommencee: Bool {
        active != nil && (ligne > 0 || derniereVoixMoi > dernierAffichage.addingTimeInterval(0.4))
    }

    private var jeMeTais: Bool { Date().timeIntervalSince(derniereVoixMoi) > 1.5 }

    /// La réponse suivante arrive toute seule quand tu as fini la précédente.
    private func surveillerLecture() {
        Task { [weak self] in
            while let self, self.ecoute {
                try? await Task.sleep(for: .milliseconds(500))
                guard self.jeMeTais, let r = self.reponses.first(where: { !$0.lue && !$0.prete }) else { continue }
                let aParle = self.derniereVoixMoi > self.dernierAffichage.addingTimeInterval(0.4)
                if aParle || Date().timeIntervalSince(self.dernierAffichage) > 12 { self.activer(r.id) }
            }
        }
    }

    // MARK: Réponses numérotées

    private func ajouterReponse(sujet: String, texte: String, fini: Bool, noeud: String? = nil, prete: Bool = false, accroche: String = "") -> UUID {
        var r = Reponse(sujet: sujet, texte: texte, fini: fini, noeud: noeud, prete: prete)
        r.accroche = accroche
        reponses.append(r)
        // Trois réponses au plus : les anciennes partent seules, tu n'as rien à fermer.
        if reponses.count > 3, let i = reponses.firstIndex(where: { $0.id != active }) { reponses.remove(at: i) }
        propositions = []
        // Une nouvelle question prend l'écran, sauf si tu parles ou viens de recevoir une réponse.
        // Dans ces cas elle attend son tour, et surveillerLecture la montre dès qu'il a fini.
        if !prete, jeMeTais, Date().timeIntervalSince(dernierAffichage) > 4 || active == nil {
            activer(r.id)
        } else if ile == .repos {
            ile = .direct
        }
        return r.id
    }

    func activer(_ id: UUID) {
        guard let r = reponses.first(where: { $0.id == id }) else { return }
        replisPrevu?.cancel()
        active = id
        dernierAffichage = Date()
        if let i = reponses.firstIndex(where: { $0.id == id }) { reponses[i].lue = true }
        plus = false
        recherche = ""
        accroche = r.accroche
        if let n = r.noeud {
            ecran = .noeud(n)
            journal.vus.append(n)
        } else {
            texteLibre = r.texte
            libreFini = r.fini
            ecran = .libre
        }
        chiffresDouteux = r.noeud == nil && r.fini ? LienIA.chiffresInconnus(r.texte, connus: connus) : []
        miseEnLignes()
        ile = .prompteur
    }

    func fermerReponse(_ id: UUID) {
        guard let i = reponses.firstIndex(where: { $0.id == id }) else { return }
        reponses.remove(at: i)
        noter("fermer", ["reste": reponses.count])
        guard id == active else { return }
        active = nil
        if let s = reponses.indices.contains(i) ? reponses[i] : reponses.last {
            activer(s.id)
        } else {
            ecran = .accueil
            lignes = []
            ile = ecoute ? .direct : .repos
        }
    }

    func fermerActive() { if let a = active { fermerReponse(a) } }

    func prendrePop(_ p: Pop) {
        if let r = reponses.first(where: { $0.sujet == p.sujet }) {
            activer(r.id)
        } else {
            activer(ajouterReponse(sujet: p.sujet, texte: p.texte, fini: true))
        }
    }

    func fermerPop(_ p: Pop) { pops.removeAll { $0.id == p.id } }

    func alerter(_ t: String) {
        alerteStop = t
        noter("stop", ["texte": t])
        if ile == .repos { ile = .direct }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.alerteStop == t { self?.alerteStop = nil }
        }
    }

    /// Le bouton de départ : écoute et l'IA en un seul clic.
    // MARK: Qui parle

    /// Teams donne le nombre de personnes, les noms et le nom de celui qui parle.
    private func demarrerTeams() {
        presents = []
        nombreCall = nil
        orateur = nil
        presentsEnvoyes = ""
        derniersTitres = [:]
        guard LecteurTeams.teamsOuvert else { return }
        guard LecteurTeams.autorise else {
            accesTeamsManquant = true
            return
        }
        accesTeamsManquant = false
        lecteurTeams.surLecture = { [weak self] l in
            Task { @MainActor [weak self] in self?.recevoirTeams(l) }
        }
        lecteurTeams.demarrer()
    }

    private func arreterTeams() {
        lecteurTeams.arreter()
        reunionTeams = false
        sousTitresTeams = false
        accesTeamsManquant = false
        orateur = nil
    }

    func autoriserTeams() {
        LecteurTeams.demanderAcces()
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
        Task { [weak self] in
            for _ in 0..<120 {
                try? await Task.sleep(for: .seconds(1))
                if LecteurTeams.autorise {
                    await MainActor.run { self?.demarrerTeams() }
                    return
                }
            }
        }
    }

    private func recevoirTeams(_ l: LectureTeams) {
        guard ecoute else { return }
        reunionTeams = l.enReunion
        nombreCall = l.nombre
        sousTitresTeams = !l.sousTitres.isEmpty || sousTitresTeams
        var noms = presents
        for n in l.noms + l.sousTitres.map(\.nom) where !AnalyseTeams.cestMoi(n) && !noms.contains(n) { noms.append(n) }
        if noms != presents { presents = noms }
        for s in l.sousTitres where derniersTitres[s.nom] != s.texte {
            derniersTitres[s.nom] = s.texte
            guard !AnalyseTeams.cestMoi(s.nom) else { continue }
            orateur = s.nom
            orateurVu = Date()
            if let i = sousTitresRecents.lastIndex(where: { $0.nom == s.nom }), i == sousTitresRecents.count - 1 {
                sousTitresRecents[i] = s
            } else {
                sousTitresRecents.append(s)
            }
        }
        if orateur != nil, Date().timeIntervalSince(orateurVu) > 6 { orateur = nil }
    }

    func demarrerCall(avecIA: Bool) {
        Task {
            await demarrerEcoute()
            if ecoute {
                demarrerTeams()
                surveillerLecture()
            }
            if avecIA, ecoute, !ia { activerIA() }
            if ecoute { ile = .direct }
        }
    }

    // MARK: Signal pendant un essai

    /// Tu notes d'une touche que quelque chose ne va pas. Le contexte part dans le journal.
    func signaler() {
        guard essai != nil else {
            message = T("Le signal ne marche que pendant un essai.")
            return
        }
        noter("signal", ["entendu": entendu, "ecran": texteCourant, "reponses": reponses.map(\.sujet), "ile": String(describing: ile)])
        signal = true
        noteSignal = ""
        focusSignal += 1
        if ile == .repos { ile = .direct }
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            guard let self, self.signal, self.noteSignal.isEmpty else { return }
            self.signal = false
        }
    }

    func validerSignal() {
        if !noteSignal.isEmpty { noter("signal_note", ["texte": noteSignal]) }
        signal = false
        noteSignal = ""
    }

    // MARK: Journal d'essai

    /// Seulement si le réglage « essai » est actif. En usage normal, rien de tout ça n'est écrit.
    private func ouvrirEssai() {
        guard enEssai, essai == nil else { return }
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HH'h'mm'm'ss"
        let u = dossierEssais.appendingPathComponent(f.string(from: Date()) + ".jsonl")
        try? FileManager.default.createDirectory(at: dossierEssais, withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: u.path, contents: nil)
        essai = try? FileHandle(forWritingTo: u)
        essaiActif = essai != nil
        noter("debut", ["langue": langue.code, "mission": mission?.lastPathComponent ?? ""])
        // Pendant un essai, tout blocage du fil principal laisse une trace.
        Task.detached { [weak self] in
            while !Task.isCancelled {
                let t = Date()
                let vivant = await MainActor.run { () -> Bool in
                    guard let self, self.essai != nil else { return false }
                    let d = Date().timeIntervalSince(t)
                    if d > 0.7 { self.noter("gel", ["duree": d]) }
                    return true
                }
                if !vivant { return }
                try? await Task.sleep(for: .milliseconds(300))
            }
        }
        battement = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                guard let self else { return }
                self.noter("battement", ["mo": Etat.memoireMo(), "niveau": Double(self.niveauEux.max() ?? 0),
                                         "silence": Date().timeIntervalSince(self.trEux.dernierResultat),
                                         "ia": self.ia, "langue": self.langue.code])
            }
        }
    }

    private func fermerEssai() {
        battement?.cancel()
        try? essai?.close()
        essai = nil
        essaiActif = false
    }

    private func noter(_ type: String, _ champs: [String: Any] = [:]) {
        guard let h = essai else { return }
        var o = champs
        o["t"] = Date().timeIntervalSince1970
        o["type"] = type
        if let d = try? JSONSerialization.data(withJSONObject: o) { try? h.write(contentsOf: d + Data([0x0A])) }
    }

    nonisolated static func memoireMo() -> Int {
        var info = mach_task_basic_info()
        var n = mach_msg_type_number_t(MemoryLayout<mach_task_basic_info>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(MACH_TASK_BASIC_INFO), $0, &n) }
        }
        return r == KERN_SUCCESS ? Int(info.resident_size / 1_048_576) : 0
    }

    // MARK: IA

    func demanderIA() {
        if ia { couperIA() } else { confirmerIA = true }
    }

    func activerIA() {
        confirmerIA = false
        quotaPrevenu = false
        relances = 0
        lancerLien()
        ia = true
    }

    func couperIA() {
        ia = false
        lien?.arreter()
        lien = nil
    }

    private func lancerLien(premier: String = "The call is about to start. Answer RIEN.") {
        let mission = mission?.deletingPathExtension().lastPathComponent
        let base = Base.texte(dossier: Memoire.verbatims, mission: mission)
        connus = LienIA.nombres(base)
        let l = LienIA(systeme: Consigne.systeme(base: base, participants: arbre.participants))
        l.surEvenement = { ev in Task { @MainActor [weak self] in self?.recevoirIA(ev) } }
        do {
            try l.demarrer(premier: premier)
            lien = l
        } catch {
            message = T("IA indisponible, le script continue sans elle.")
            ia = false
        }
    }

    private func envoyerTour(action: String?, enCours: Bool = false, surMoi: Bool = false) {
        guard let lien else { return }
        let source = eux.isEmpty ? phraseEux : eux
        let cands = surMoi ? [] : moteur.chercher(source, courant: noeudCourant?.id, limite: 3)
            .compactMap { arbre.noeuds[$0.id] }
            .filter { arbre.branche($0.branche)?.ia != false }
        // Le début de chaque réponse suffit pour éviter les doublons. ME porte ce que tu as vraiment dit.
        var ouvertes = reponses.enumerated().map { "\($0.offset + 1)) \($0.element.sujet) : \($0.element.texte.split(separator: " ").prefix(15).joined(separator: " "))" }.joined(separator: "\n")
        if !pops.isEmpty { ouvertes += "\nHints already given: " + pops.map(\.sujet).joined(separator: ", ") }
        let nouveauxPresents = presents.joined(separator: ", ")
        let presentsChanges = nouveauxPresents != presentsEnvoyes ? nouveauxPresents : ""
        presentsEnvoyes = nouveauxPresents
        let titres = sousTitresRecents.suffix(3).map { "\($0.nom): \($0.texte)" }.joined(separator: "\n")
        sousTitresRecents = []
        let msg = Consigne.tour(eux: eux.trimmingCharacters(in: .whitespaces), variante: variante, enCours: enCours, moi: moi.trimmingCharacters(in: .whitespaces), ecran: ouvertes, candidats: cands, langue: langue, action: action, qui: orateur, sousTitres: titres, presents: presentsChanges)
        connus.formUnion(LienIA.nombres(msg))
        noter("ia_envoi", ["action": action ?? "", "eux": eux, "encours": enCours])
        if !surMoi {
            dernierEnvoi = Date()
            iaReflechit = true
        }
        lien.envoyer(msg)
        eux = ""
        moi = ""
        if !enCours { variante = "" }
    }

    /// Au lancement, un tour minuscule sans rien du call donne l'état du quota avant de démarrer.
    private var sonde: LienIA?
    func sonderQuota() {
        let l = LienIA(systeme: "Answer RIEN.")
        l.surEvenement = { ev in
            Task { @MainActor [weak self] in
                guard let self else { return }
                switch ev {
                case .conso(let c) where c.cinqHeures != nil:
                    if self.lien == nil { self.quota = c }
                    if let d = try? JSONEncoder().encode(c) { UserDefaults.standard.set(d, forKey: "quota") }
                case .rien, .ferme, .indisponible, .silence:
                    self.sonde?.arreter()
                    self.sonde = nil
                default: break
                }
            }
        }
        sonde = l
        try? l.demarrer(premier: "Answer RIEN.")
    }

    static func quotaGarde() -> Conso? {
        UserDefaults.standard.data(forKey: "quota").flatMap { try? JSONDecoder().decode(Conso.self, from: $0) }
    }

    /// Relève la session quand l'historique devient lourd. La nouvelle reçoit la fin du call en résumé ;
    /// les tours envoyés pendant son démarrage attendent leur tour dans sa file.
    private func relever() {
        guard ia, let ancien = lien, Date().timeIntervalSince(derniereReleve) > 30 else { return }
        derniereReleve = Date()
        let fin = journal.prises.suffix(14).map { p -> String in
            let qui = p.canal == .moi ? Profil.courant.appel : (p.qui ?? "Others")
            return "\(qui): \(p.texte.split(separator: " ").prefix(40).joined(separator: " "))"
        }.joined(separator: "\n")
        let hints = pops.map(\.sujet).joined(separator: ", ")
        let c = ancien.conso
        ancien.arreter()
        lien = nil
        lancerLien(premier: "The call goes on; the previous session was too long. End of what was said:\n\(fin)\n" + (hints.isEmpty ? "" : "Hints already given: \(hints)\n") + "Answer RIEN.")
        lien?.reprendre(c)
        noter("ia_releve", ["contexte": c.contexte])
    }

    private func recevoirConso(_ c: Conso) {
        if c.contexte > seuilReleve, !iaReflechit { relever() }
        if journal.quotaDebut == nil { journal.quotaDebut = c.cinqHeures }
        journal.conso = c
        quota = c
        if let d = try? JSONEncoder().encode(c) { UserDefaults.standard.set(d, forKey: "quota") }
        let cinq = c.cinqHeures ?? 0
        if c.statut != "allowed" || cinq >= 0.9, !quotaPrevenu {
            quotaPrevenu = true
            let h = c.finCinqHeures.map { $0.formatted(date: .omitted, time: .shortened) } ?? T("plus tard")
            message = c.statut == "rejected" ? T("Quota de l'IA épuisé jusqu'à %@.", h) : T("Quota de l'IA à %@ %%, rechargé à %@.", "\(Int(cinq * 100))", h)
        }
    }

    func ajuster(_ action: String) {
        if lien != nil { envoyerTour(action: action) }
    }

    private func recevoirIA(_ ev: EvenementIA) {
        switch ev {
        case .afficher(let id): noter("ia_afficher", ["id": id])
        case .dire(let t, let f): if f { noter("ia_dire", ["texte": t]) }
        case .prete(let t): noter("ia_prete", ["texte": t])
        case .conseil(let t): noter("ia_conseil", ["texte": t])
        case .evite(let t): noter("ia_evite", ["texte": t])
        case .stop(let t): noter("ia_stop", ["texte": t])
        case .rien: noter("ia_rien")
        case .silence: noter("ia_silence")
        case .indisponible(let m): noter("ia_indisponible", ["raison": m])
        case .ferme(let m): noter("ia_ferme", ["raison": m])
        case .conso(let c): noter("ia_conso", ["cinq": c.cinqHeures ?? -1, "contexte": c.contexte, "tours": c.tours, "lus": c.cacheLu, "ecrits": c.cacheEcrit, "usd": c.equivalentUSD])
        case .pret: break
        }
        switch ev {
        case .pret: break
        case .conso(let c):
            recevoirConso(c)
        case .rien: iaReflechit = false
        case .afficher(let brut):
            iaReflechit = false
            let parts = brut.components(separatedBy: "|")
            let id = parts[0].trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
            let accrocheIA = parts.count > 1 ? parts[1...].joined(separator: " ").trimmingCharacters(in: .whitespaces) : ""
            guard let n = arbre.noeuds[id] else { return }
            reponsePourPhrase = true
            if reponses.contains(where: { $0.noeud == id }) { return }
            noter("ouvrir", ["id": id, "ia": true])
            _ = ajouterReponse(sujet: n.q[langue], texte: n.r.map { arbre.texte($0[langue]) }.joined(separator: " "), fini: true, noeud: id, accroche: accrocheIA)
        case .dire(let brut, let fini):
            iaReflechit = false
            let morceaux = Consigne.decouper(brut)
            guard fini || morceaux != nil else { return }
            if carteFlux == nil { noter("ia_affiche") }
            let sujet = morceaux?.sujet ?? brut.split(separator: " ").prefix(3).joined(separator: " ")
            // « sujet | accroche | texte » : tant que le second trait manque, tout est du texte.
            var texte = morceaux?.texte ?? brut
            var acc = ""
            if let r = texte.range(of: "|") {
                acc = texte[..<r.lowerBound].trimmingCharacters(in: .whitespaces)
                texte = texte[r.upperBound...].trimmingCharacters(in: .whitespaces)
            }
            guard !texte.isEmpty else { return }
            reponsePourPhrase = true
            if let id = carteFlux, let i = reponses.firstIndex(where: { $0.id == id }) {
                reponses[i].texte = texte
                reponses[i].fini = fini
                reponses[i].accroche = acc
                if id == active {
                    accroche = acc
                    texteLibre = texte
                    libreFini = fini
                    lignes = lignesPour(texte)
                }
            } else {
                carteFlux = ajouterReponse(sujet: sujet, texte: texte, fini: fini, accroche: acc)
            }
            if fini {
                if carteFlux == active {
                    chiffresDouteux = LienIA.chiffresInconnus(texte, connus: connus)
                    suivi = SuiviVoix(lignes: lignes)
                }
                carteFlux = nil
            }
            version += 1
        case .prete(let brut):
            iaReflechit = false
            reponsePourPhrase = true
            let m = Consigne.decouper(brut)
            let sujet = m?.sujet ?? T("À dire")
            // Les hints s'accumulent pendant tout le call, un seul par sujet, le plus récent gagne.
            pops.removeAll { Texte.plier($0.sujet) == Texte.plier(sujet) }
            pops.append(Pop(sujet: sujet, texte: m?.texte ?? brut))
            if ile == .repos { ile = .direct }
        case .stop(let t):
            alerter(t)
        case .conseil(let t), .evite(let t):
            conseil = t
            if case .evite = ev { conseilPiege = true } else { conseilPiege = false }
            if ile == .repos { ile = .direct }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(12))
                if self?.conseil == t { self?.conseil = nil }
            }
        case .silence:
            message = T("L'IA met du temps à répondre.")
        case .indisponible:
            iaReflechit = false
            couperIA()
            message = T("L'IA ne répond plus, quota ou réseau. Sous-titres et propositions locales restent actifs.")
            if ile == .repos { ile = .direct }
        case .ferme:
            iaReflechit = false
            lien = nil
            guard ia else { return }
            if relances < 2 {
                relances += 1
                lancerLien()
                message = T("IA relancée.")
            } else {
                ia = false
                message = T("IA coupée. Le script local reste actif.")
            }
        }
    }

    // MARK: Fin du call

    func finDuCall() {
        arreterEcoute()
        noter("fin")
        let hints = pops
        reponses = []
        pops = []
        active = nil
        // Après le call, plus rien de l'ancien prompteur : Retour ne doit pas y ramener.
        pile = []
        texteLibre = ""
        lignes = []
        accroche = ""
        rapportFichier = nil
        var j = journal
        j.hints = hints.map { "\($0.sujet) : \($0.texte)" }
        j.participants = presents
        arreterTeams()
        journal = Journal()
        let a = arbre
        let dossier = enEssai ? dossierEssais : Memoire.dossierRapports(mission: mission)
        fermerEssai()
        let nom = Memoire.nomRapport(j.debut)
        rapport = T("Compte rendu en cours.")
        aller(.rapport)
        if !memoire {
            rapport = T("Mémoire coupée. Rien n'a été conservé.")
            return
        }
        let local = Memoire.rapportLocal(j, arbre: a)
        guard ia, !j.prises.isEmpty else {
            let u = Memoire.enregistrer(texte: local, dossier: dossier, nom: nom)
            rapportFichier = u
            rapport = local + (u.map { "\n" + T("Enregistré dans %@", $0.path) } ?? "")
            couperIA()
            return
        }
        couperIA()
        rapportAvancement = 0.03
        rapportEtape = T("Préparation")
        let contexte = Memoire.contexteRapport(mission: mission, participants: a.participants)
        Memoire.redigerAvecIA(j, contexte: contexte, avancement: { v, etape, partiel in
            Task { @MainActor [weak self] in
                guard let self, self.rapportAvancement != nil else { return }
                self.rapportAvancement = v
                self.rapportEtape = etape
                // Le texte s'affiche au fur et à mesure qu'il s'écrit.
                if !partiel.isEmpty { self.rapport = partiel }
            }
        }) { texte in
            Task { @MainActor [weak self] in
                var t = texte ?? local
                if texte != nil, !j.hints.isEmpty || !j.sectionConso.isEmpty {
                    let hints = (j.hints.isEmpty ? "" : "## " + T("Annexe, suggestions du Souffleur") + "\n\n" + j.hints.map { "- \($0)" }.joined(separator: "\n") + "\n\n") + j.sectionConso
                    if let r = t.range(of: "=== NOEUDS ===") { t.insert(contentsOf: hints, at: r.lowerBound) } else { t += "\n\n" + hints }
                }
                let u = Memoire.enregistrer(texte: t, dossier: dossier, nom: nom)
                self?.rapportAvancement = nil
                self?.rapportEtape = ""
                self?.rapportFichier = u
                self?.rapport = (t.components(separatedBy: "=== NOEUDS ===").first ?? t) + (u.map { "\n" + T("Enregistré dans %@", $0.path) } ?? "")
            }
        }
    }

    // MARK: Détection d'un call

    /// Quand une autre application prend le micro, l'app propose d'écouter. Elle ne démarre jamais seule.
    private func surveillerAppels() {
        Task { [weak self] in
            var avant = false
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self else { return }
                let maintenant = Etat.microOccupe()
                if maintenant, !avant, !self.ecoute, Date() > self.ignorerDetectionJusque {
                    self.callDetecte = true
                    if self.ile == .repos { self.ile = .direct }
                    NotificationCenter.default.post(name: .montrerPanneau, object: nil)
                }
                if !maintenant, self.callDetecte {
                    self.callDetecte = false
                    if self.ile == .direct, self.propositions.isEmpty { self.ile = .repos }
                }
                avant = maintenant
            }
        }
    }

    func ignorerCall() {
        callDetecte = false
        if ile == .direct, propositions.isEmpty { ile = .repos }
        ignorerDetectionJusque = Date().addingTimeInterval(3600)
    }

    nonisolated static func microOccupe() -> Bool {
        var dev = AudioDeviceID(0)
        var taille = UInt32(MemoryLayout<AudioDeviceID>.size)
        var adr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &adr, 0, nil, &taille, &dev) == noErr else { return false }
        var actif: UInt32 = 0
        taille = UInt32(MemoryLayout<UInt32>.size)
        adr.mSelector = kAudioDevicePropertyDeviceIsRunningSomewhere
        guard AudioObjectGetPropertyData(dev, &adr, 0, nil, &taille, &actif) == noErr else { return false }
        return actif != 0
    }

    func installerLangue() {
        langueAInstaller = false
        message = T("Téléchargement de la langue, cela prend quelques minutes.")
        Task {
            do {
                try await Transcripteur.installerLangue(locale)
                message = T("Langue installée.")
            } catch {
                message = T("Installation impossible.") + " " + error.localizedDescription
            }
        }
    }
}

extension Notification.Name {
    static let montrerPanneau = Notification.Name("souffleur.montrer")
}

/// Traduction locale d'Apple, de la langue du call vers la tienne. Si la langue manque, les sous-titres restent sans traduction.
actor Traducteur {
    private var session: TranslationSession?
    static var source: Locale.Language { Locale.Language(identifier: Langues.code(.etrangere)) }
    static var cible: Locale.Language { Locale.Language(identifier: Langues.code(.maison)) }

    private func ouvrir() -> TranslationSession? {
        if let session { return session }
        let s = TranslationSession(installedSource: Traducteur.source, target: Traducteur.cible)
        session = s
        return s
    }

    func prete() async -> Bool {
        await LanguageAvailability().status(from: Traducteur.source, to: Traducteur.cible) == .installed
    }

    func traduire(_ texte: String) async -> String? {
        guard let s = ouvrir() else { return nil }
        return try? await s.translate(texte).targetText
    }
}

final class Limiteur: @unchecked Sendable {
    private var dernier = Date.distantPast
    func passe() -> Bool {
        let d = Date()
        if d.timeIntervalSince(dernier) < 0.07 { return false }
        dernier = d
        return true
    }
}

struct Definition: Identifiable, Equatable {
    let id = UUID()
    let mot: String
    let sens: String
}
