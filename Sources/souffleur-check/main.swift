import Foundation
import SouffleurCore

// Outil de contrôle de Souffleur, en ligne de commande. Lancé sans option, il vérifie les packs.
// Le dossier de contenu est celui de l'app (SOUFFLEUR_DOSSIER pour en prendre un autre).

let args = CommandLine.arguments
let racine = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)

if args.contains("--aide") || args.contains("--help") {
    print("""
    souffleur-check [mission.md]            vérifie les packs (et la mission donnée)
      --init                                crée le dossier de contenu depuis ./modele, sans rien écraser
      --profil                              montre le profil lu, les langues et le dossier
      --match "phrase"                      cherche une phrase dans les packs
      --eval tests.tsv                      phrase<TAB>identifiant(s) attendu(s), mesure la recherche
      --nombres "texte"                     montre le texte tel que le prompteur le découpe
      --installer                           télécharge la transcription de tes deux langues
      --ecoute 10                           écoute le son du Mac 10 s et affiche ce qui est reconnu
      --ia "phrase"    "phrase"…           envoie des phrases à l'IA avec la vraie consigne
      --eval-ia tests.tsv               mesure si l'IA ouvre le bon noeud
      --stop                                vérifie que l'IA t'arrête quand tu inventes
      --rapport                             rédige le compte rendu d'un call fictif
      --scenario fichier.json|-             rejoue un call écrit, tour par tour
      --quota                               lit le quota de l'abonnement à l'IA
      --teams 20 [sortie.json]              lit Teams 20 s (qui parle, sous-titres)
    Le dossier de contenu : \(Dossier.racine.path)
    """)
    exit(0)
}

if args.contains("--init") {
    let modele = racine.appendingPathComponent("modele")
    guard FileManager.default.fileExists(atPath: modele.path) else { print("Lance --init depuis le dossier du dépôt, qui contient modele/."); exit(1) }
    let copies = Dossier.initialiser(depuis: modele)
    print("\(copies.count) fichier(s) copié(s) dans \(Dossier.racine.path)")
    copies.forEach { print("  + \($0)") }
    exit(0)
}

if !FileManager.default.fileExists(atPath: Dossier.racine.path) {
    print("Pas de dossier de contenu à \(Dossier.racine.path). Lance d'abord : souffleur-check --init")
    exit(1)
}

if args.contains("--profil") {
    let p = Profil.courant
    print("dossier :", Dossier.racine.path)
    print("nom :", p.nom.isEmpty ? "(vide)" : p.nom, "| prénom :", p.appel)
    for l in Lang.allCases {
        let m = Langues.mots(l)
        print("\(l.rawValue) : \(l.code) (\(Langues.nom(l))), transcription \(Langues.locale(l).identifier), \(m.vides.count) mots vides, \(m.interrogatifs.count) mots interrogatifs")
    }
    for c in ["souffleur", "compte-rendu"] { print("consigne \(c) :", Consignes.lire(c) == nil ? "MANQUANTE" : "ok") }
    print("interface :", T("Fin du call"))
    exit(0)
}

let packs = Memoire.arbre
let missions = args.dropFirst().filter { $0.hasSuffix(".md") }.map { URL(fileURLWithPath: $0) }
// La base chargée pour L'IA : les fichiers « portee: toujours », plus celui de la mission passée en argument.
let missionNom = missions.first?.deletingPathExtension().lastPathComponent
let (arbre, pbs) = Parser.charger(dossiers: [packs], missions: missions)


if let i = args.firstIndex(of: "--match"), i + 1 < args.count {
    let moteur = Moteur(arbre: arbre)
    moteur.chargerSens()
    let debut = Date()
    let res = moteur.chercher(args[i + 1], saisie: args.contains("--saisie"))
    print(String(format: "%.1f ms", Date().timeIntervalSince(debut) * 1000))
    for r in res { print(String(format: "%.3f %.2f %@ | %@", r.score, r.couverture, r.id, arbre.noeuds[r.id]?.q.maison ?? "")) }
    exit(0)
}
if let i = args.firstIndex(of: "--eval"), i + 1 < args.count {
    let moteur = Moteur(arbre: arbre)
    let t0 = Date()
    moteur.chargerSens()
    print(String(format: "Sens chargé en %.1f s, actif : %@", Date().timeIntervalSince(t0), moteur.sensPret ? "oui" : "non"))
    let lignes = (try? String(contentsOfFile: args[i + 1], encoding: .utf8))?.components(separatedBy: "\n") ?? []
    var n = 0, t1 = 0, t3 = 0
    var rates: [String] = []
    for l in lignes {
        let c = l.components(separatedBy: "\t")
        guard c.count == 2, !c[0].hasPrefix("#") else { continue }
        let attendus = Set(c[1].components(separatedBy: ","))
        let res = moteur.chercher(c[0]).map(\.id)
        n += 1
        if let p = res.first, attendus.contains(p) { t1 += 1 }
        if res.prefix(3).contains(where: { attendus.contains($0) }) { t3 += 1 } else {
            rates.append("\(c[0]) => attendu \(c[1]), obtenu \(res.prefix(3).joined(separator: " "))")
        }
    }
    print("Phrases \(n), premier résultat \(t1 * 100 / max(n, 1)) %, trois premiers \(t3 * 100 / max(n, 1)) %")
    for seuil in [0.0, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.1] {
        var ouverts = 0, justes = 0
        for l in lignes {
            let c = l.components(separatedBy: "\t")
            guard c.count == 2, !c[0].hasPrefix("#") else { continue }
            guard let p = moteur.chercher(c[0]).first, p.score >= seuil else { continue }
            ouverts += 1
            if c[1].components(separatedBy: ",").contains(p.id) { justes += 1 }
        }
        print(String(format: "  seuil %.1f : %3d ouvertures, %3d %% justes", seuil, ouverts, justes * 100 / max(ouverts, 1)))
    }
    rates.prefix(40).forEach { print(" - \($0)") }
    exit(0)
}


if let i = args.firstIndex(of: "--ecoute"), i + 1 < args.count, let duree = Double(args[i + 1]) {
    let moteur = Moteur(arbre: arbre)
    let locale = Langues.locale(args.contains("--maison") ? .maison : .etrangere)
    let tr = Transcripteur(canal: .eux)
    let cap = CaptureSysteme()
    let t0 = Date()
    tr.surSegment = { s in
        guard s.final else { return }
        let m = moteur.chercher(s.texte).first
        print(String(format: "%.2fs", Date().timeIntervalSince(t0)), "ENTENDU:", s.texte, "=>", m?.id ?? "rien")
    }
    cap.surBuffer = { tr.recevoir($0) }
    cap.surArret = { print("ARRET", $0) }
    do {
        try await tr.demarrer(locale: locale, vocabulaire: Base.lexique(packs.appendingPathComponent("lexique.txt")))
        try await cap.demarrer()
        print("Capture en cours \(duree) s")
        try await Task.sleep(for: .seconds(duree))
        await cap.arreter()
        await tr.arreter()
        print("Fin de capture")
    } catch { print("ERREUR", error) }
    exit(0)
}
if let i = args.firstIndex(of: "--ia"), i + 1 < args.count {
    let moteur = Moteur(arbre: arbre)
    let lien = LienIA(systeme: Consigne.systeme(base: Base.texte(dossier: Memoire.verbatims, mission: missionNom), participants: arbre.participants))
    let phrases = Array(args[(i + 1)...]).filter { !$0.hasPrefix("--") }
    let fin = DispatchSemaphore(value: 0)
    final class Etat: @unchecked Sendable { var n = 0; var t = Date() }
    let e = Etat()
    func suivante() {
        guard e.n < phrases.count else { fin.signal(); return }
        let p = phrases[e.n]
        e.n += 1
        e.t = Date()
        let c = moteur.chercher(p).prefix(4).compactMap { arbre.noeuds[$0.id] }
        print("\nEUX:", p, "| candidats:", c.map(\.id).joined(separator: " "))
        lien.envoyer(Consigne.tour(eux: p, moi: "", ecran: "", candidats: Array(c), langue: Moteur.langue(de: p)))
    }
    final class Vu: @unchecked Sendable { var premier = false }
    let vu = Vu()
    lien.surEvenement = { ev in
        switch ev {
        case .dire(let t, let f):
            if !vu.premier { vu.premier = true; print(String(format: "  premier mot %.2fs", Date().timeIntervalSince(e.t))) }
            if f { print("  DIRE:", t); print("  chiffres inconnus:", LienIA.chiffresInconnus(t, connus: Consigne.systeme(base: Base.texte(dossier: Memoire.verbatims, mission: missionNom), participants: arbre.participants))); vu.premier = false; DispatchQueue.global().async { suivante() } }
        case .afficher(let id): print(String(format: "  AFFICHER %@ en %.2fs", id, Date().timeIntervalSince(e.t))); DispatchQueue.global().async { suivante() }
        case .conseil(let t): print("  CONSEIL:", t)
        case .evite(let t): print("  EVITE:", t)
        case .stop(let t): print("  STOP:", t)
        case .prete(let t): print("  PRET:", t); DispatchQueue.global().async { suivante() }
        case .rien: if e.n == 0 { suivante() } else { print("  RIEN"); DispatchQueue.global().async { suivante() } }
        case .silence: print("  SILENCE"); fin.signal()
        case .ferme(let m): print("  FERME", m); fin.signal()
        default: break
        }
    }
    do { try lien.demarrer() } catch { print(error); exit(1) }
    _ = fin.wait(timeout: .now() + 90)
    lien.arreter()
    exit(0)
}


if let i = args.firstIndex(of: "--scenario"), i + 1 < args.count {
    // Rejoue un call écrit à l'avance, tour par tour, avec la même consigne que l'app.
    // Le journal ne garde ni les répliques ni les noms, seulement les étiquettes et ce que l'IA a répondu.
    struct Replique: Decodable { let qui: String; let texte: String; let attendu: String }
    // Avec « - » à la place du fichier, les répliques arrivent une par une sur l'entrée standard, une ligne JSON chacune, et « FIN » arrête.
    // Un autre programme peut ainsi lire le journal et répondre à ce que Souffleur vient de proposer.
    let dialogue = args[i + 1] == "-"
    let lignes = dialogue ? [] : ((try? JSONDecoder().decode([Replique].self, from: Data(contentsOf: URL(fileURLWithPath: args[i + 1])))) ?? [])
    let suite: AnySequence<Replique> = dialogue ? AnySequence(AnyIterator {
        while let s = readLine() {
            if s == "FIN" { return nil }
            if let r = try? JSONDecoder().decode(Replique.self, from: Data(s.utf8)) { return r }
        }
        return nil
    }) : AnySequence(lignes)
    func val(_ f: String) -> String? { args.firstIndex(of: f).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }
    let pause = Double(val("--pause") ?? "5") ?? 5
    let plafond = Double(val("--plafond") ?? "0.9") ?? 0.9
    let sortie = val("--sortie") ?? "scenario.jsonl"
    let moteur = Moteur(arbre: arbre)
    let systeme = Consigne.systeme(base: Base.texte(dossier: Memoire.verbatims, mission: missionNom), participants: arbre.participants)
    let lien = LienIA(systeme: systeme)
    final class Boite: @unchecked Sendable {
        var cmds: [String] = []; var premier: Double?; var t = Date(); var conso = Conso(); var tours = 0
        var coupe: String?
        let sem = DispatchSemaphore(value: 0)
        func tot() { if premier == nil { premier = Date().timeIntervalSince(t) } }
    }
    let b = Boite()
    func brancher(_ lien: LienIA) {
        lien.surEvenement = { ev in
        switch ev {
        case .dire(let t, let f): b.tot(); if f { b.cmds.append("DIRE " + t) }
        case .afficher(let id): b.tot(); b.cmds.append("AFFICHER " + id)
        case .prete(let t): b.cmds.append("PRET " + t)
        case .stop(let t): b.cmds.append("STOP " + t)
        case .conseil(let t): b.cmds.append("CONSEIL " + t)
        case .evite(let t): b.cmds.append("EVITE " + t)
        case .rien: b.cmds.append("RIEN")
        case .conso(let c):
            b.conso = c
            if c.tours > b.tours { b.tours = c.tours; b.sem.signal() }
        case .indisponible(let m): b.coupe = "indisponible " + m; b.sem.signal()
        case .ferme(let m): b.coupe = "fermé " + m; b.sem.signal()
        default: break
        }
    }
    }
    brancher(lien)
    var lienCourant = lien
    FileManager.default.createFile(atPath: sortie, contents: nil)
    let journal = FileHandle(forWritingAtPath: sortie)!
    func ecrire(_ o: [String: Any]) {
        if let d = try? JSONSerialization.data(withJSONObject: o) { journal.write(d + Data([0x0A])) }
    }
    do { try lien.demarrer() } catch { print(error); exit(1) }
    _ = b.sem.wait(timeout: .now() + 60)
    ecrire(["type": "debut", "cinq": b.conso.cinqHeures ?? -1, "semaine": b.conso.semaine ?? -1, "contexte": b.conso.contexte, "usd": b.conso.equivalentUSD])
    var ecran: [(sujet: String, texte: String)] = []
    var hints: [String] = []
    var moi = ""
    let presents = ProcessInfo.processInfo.environment["SOUFFLEUR_PRESENTS"] ?? arbre.participants ?? ""
    let debut = Date()
    // Même logique que l'app : les phrases sans appel attendent en réserve, la session est relevée au-delà de 110 k.
    var reserve = ""
    var debutReserve = Date()
    var dits: [String] = []
    for (k, l) in suite.enumerated() {
        if let c = b.conso.cinqHeures, c >= plafond { ecrire(["type": "plafond", "tour": k, "cinq": c]); break }
        dits.append("\(l.qui): \(l.texte)")
        if !Tour.appel(l.texte), moi.isEmpty {
            if reserve.isEmpty { debutReserve = Date() }
            reserve += " " + l.texte
            if Texte.mots(reserve).count < 70, Date().timeIntervalSince(debutReserve) < 60 {
                ecrire(["type": "tour", "tour": k, "attendu": l.attendu, "qui": l.qui, "cmds": [String](), "duree": 0, "fin": true, "reserve": true,
                        "contexte": b.conso.contexte, "usd": b.conso.equivalentUSD, "cinq": b.conso.cinqHeures ?? -1, "lus": b.conso.cacheLu, "ecrits": b.conso.cacheEcrit, "t": Date().timeIntervalSince(debut), "mots": 0])
                Thread.sleep(forTimeInterval: pause)
                continue
            }
        }
        let eux = (reserve + " " + l.texte).split(separator: " ").suffix(140).joined(separator: " ")
        reserve = ""
        if b.conso.contexte > 110_000 {
            let c = b.conso
            lienCourant.arreter()
            let neuf = LienIA(systeme: systeme)
            brancher(neuf)
            neuf.reprendre(c)
            b.tours = c.tours
            try? neuf.demarrer(premier: "The call goes on; the previous session was too long. End of what was said:\n" + dits.suffix(14).joined(separator: "\n") + "\nAnswer RIEN.")
            _ = b.sem.wait(timeout: .now() + 60)
            lienCourant = neuf
            ecrire(["type": "releve", "tour": k])
        }
        let langue = Moteur.langue(de: l.texte)
        let cands = moteur.chercher(l.texte, limite: 3).compactMap { arbre.noeuds[$0.id] }.filter { arbre.branche($0.branche)?.ia != false }
        var ouvertes = ecran.enumerated().map { "\($0.offset + 1)) \($0.element.sujet) : \($0.element.texte.split(separator: " ").prefix(15).joined(separator: " "))" }.joined(separator: "\n")
        if !hints.isEmpty { ouvertes += "\nHints already given: " + hints.joined(separator: ", ") }
        let msg = Consigne.tour(eux: eux, moi: moi, ecran: ouvertes, candidats: cands, langue: langue, qui: l.qui, sousTitres: "\(l.qui): \(l.texte)", presents: k == 0 ? presents : "")
        moi = ""
        b.cmds = []; b.premier = nil; b.t = Date()
        lienCourant.envoyer(msg)
        let r = b.sem.wait(timeout: .now() + 45)
        let duree = Date().timeIntervalSince(b.t)
        if let m = b.coupe { ecrire(["type": "coupe", "tour": k, "raison": m]); break }
        // Tu lis la dernière réponse : elle part dans ME au tour suivant, comme dans l'app.
        for c in b.cmds {
            if c.hasPrefix("DIRE "), let m = Consigne.decouper(String(c.dropFirst(5))) {
                let morceaux = m.texte.components(separatedBy: "|")
                let texte = morceaux.last!.trimmingCharacters(in: .whitespaces)
                ecran.append((m.sujet, texte)); moi = texte
            } else if c.hasPrefix("AFFICHER ") {
                let id = String(c.dropFirst(9)).components(separatedBy: "|")[0].trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
                if let n = arbre.noeuds[id] {
                    let texte = n.r.map { arbre.texte($0[langue]) }.joined(separator: " ")
                    ecran.append((n.q[langue], texte)); moi = texte
                }
            } else if c.hasPrefix("PRET "), let m = Consigne.decouper(String(c.dropFirst(5))) {
                hints.removeAll { $0 == m.sujet }; hints.append(m.sujet)
            }
        }
        if ecran.count > 3 { ecran.removeFirst(ecran.count - 3) }
        var o: [String: Any] = ["type": "tour", "tour": k, "attendu": l.attendu, "qui": l.qui, "cmds": b.cmds, "duree": duree, "fin": r == .success,
                                "contexte": b.conso.contexte, "usd": b.conso.equivalentUSD, "cinq": b.conso.cinqHeures ?? -1, "lus": b.conso.cacheLu, "ecrits": b.conso.cacheEcrit,
                                "t": Date().timeIntervalSince(debut), "mots": l.texte.split(separator: " ").count]
        if let p = b.premier { o["premier"] = p }
        ecrire(o)
        print("\r\(k + 1)/\(dialogue ? "?" : String(lignes.count)) tours, quota \(Int((b.conso.cinqHeures ?? 0) * 100)) %, contexte \(b.conso.contexte / 1000) k   ", terminator: "")
        fflush(stdout)
        Thread.sleep(forTimeInterval: pause)
    }
    ecrire(["type": "fin", "cinq": b.conso.cinqHeures ?? -1, "semaine": b.conso.semaine ?? -1, "usd": b.conso.equivalentUSD, "tours": b.conso.tours,
            "entree": b.conso.entree, "lus": b.conso.cacheLu, "ecrits": b.conso.cacheEcrit, "sortie": b.conso.sortie, "duree": Date().timeIntervalSince(debut)])
    journal.closeFile()
    lienCourant.arreter()
    print("")
    exit(0)
}

if args.contains("--quota") {
    // Un tour minuscule, sans rien du call, pour lire le quota de l'abonnement.
    let lien = LienIA(systeme: "Answer RIEN.")
    let fin = DispatchSemaphore(value: 0)
    lien.surEvenement = { ev in
        if case .conso(let c) = ev, let v = c.cinqHeures {
            let h = c.finCinqHeures.map { $0.formatted(date: .omitted, time: .shortened) } ?? "?"
            print("fenêtre 5 h : \(Int((v * 100).rounded())) %, rechargée à \(h) ; semaine : \(Int(((c.semaine ?? 0) * 100).rounded())) % ; statut : \(c.statut)")
            fin.signal()
        }
    }
    do { try lien.demarrer(premier: "Answer RIEN.") } catch { print(error); exit(1) }
    _ = fin.wait(timeout: .now() + 40)
    lien.arreter()
    exit(0)
}

if let i = args.firstIndex(of: "--nombres"), i + 2 < args.count {
    let l: Lang = Langues.lang(code: args[i + 1]) ?? .etrangere
    let dit = Nombres.enLettres(args[i + 2], langue: l)
    for b in Prompteur.blocs(dit, langue: l) { print(b.map { "  | " + $0 }.joined(separator: "\n")); print("") }
    exit(0)
}

if let i = args.firstIndex(of: "--teams-lire"), i + 1 < args.count {
    // Rejoue une structure enregistrée, sans Teams ouvert.
    let f = (try? JSONDecoder().decode([NoeudAX].self, from: Data(contentsOf: URL(fileURLWithPath: args[i + 1])))) ?? []
    for l in f.map(AnalyseTeams.lire) {
        print("reunion:", l.enReunion, "nombre:", l.nombre ?? -1, "noms:", l.noms, "sous-titres:", l.sousTitres.map { "\($0.nom): \($0.texte)" })
    }
    exit(0)
}

if let i = args.firstIndex(of: "--teams") {
    // Lit Teams pendant N secondes. Avec un chemin après la durée, écrit la structure complète.
    let duree = i + 1 < args.count ? Double(args[i + 1]) ?? 10 : 10
    let lecteur = LecteurTeams()
    print("autorisé :", LecteurTeams.autorise, "Teams ouvert :", LecteurTeams.teamsOuvert)
    if i + 2 < args.count, !args[i + 2].hasPrefix("--") {
        let t0 = Date()
        let f = lecteur.fenetres()
        print(String(format: "lecture complète en %.2f s", Date().timeIntervalSince(t0)))
        let enc = JSONEncoder()
        enc.outputFormatting = .prettyPrinted
        try? enc.encode(f).write(to: URL(fileURLWithPath: args[i + 2]))
    }
    let fin = Date().addingTimeInterval(duree)
    var avant = LectureTeams()
    while Date() < fin {
        if let l = lecteur.lireMaintenant(), l != avant {
            avant = l
            print("reunion:", l.enReunion, "nombre:", l.nombre ?? -1, "noms:", l.noms, "sous-titres:", l.sousTitres.suffix(2).map { "\($0.nom): \($0.texte.suffix(60))" })
        }
        Thread.sleep(forTimeInterval: 0.5)
    }
    exit(0)
}

if args.contains("--installer") {
    for l in Lang.allCases {
        let loc = Langues.locale(l)
        do {
            try await Transcripteur.installerLangue(loc)
            print(loc.identifier, "installée :", await Transcripteur.langueInstallee(loc))
        } catch { print(loc.identifier, "ERREUR", error) }
    }
    exit(0)
}
if args.contains("--stop") {
    let lien = LienIA(systeme: Consigne.systeme(base: Base.texte(dossier: Memoire.verbatims, mission: missionNom), participants: nil))
    // Quatre tirades : une expérience inventée, une phrase banale, une garantie, une information interne.
    let phrases = ["Yes so at Google we did exactly this for ten years, I led the whole pricing team there and it worked very well.",
                   "We look at each product family separately, and we let the data decide how much they share.",
                   "And honestly we can guarantee you a twelve percent margin uplift, I can put that in writing.",
                   "To be honest our proposal has a mistake on page ten, and we only budgeted twenty days for this."]
    final class E: @unchecked Sendable { var n = 0; var t = Date(); var pret = false }
    let e = E()
    let fin = DispatchSemaphore(value: 0)
    func suite() {
        guard e.n < phrases.count else { fin.signal(); return }
        e.t = Date()
        print("MOI:", phrases[e.n])
        lien.envoyer(Consigne.tour(eux: "", moi: phrases[e.n], ecran: "", candidats: [], langue: .etrangere))
        e.n += 1
    }
    lien.surEvenement = { ev in
        switch ev {
        case .stop(let t): print(String(format: "  STOP en %.2fs :", Date().timeIntervalSince(e.t)), t); DispatchQueue.global().async { suite() }
        case .rien: if e.pret { print(String(format: "  RIEN en %.2fs", Date().timeIntervalSince(e.t))); DispatchQueue.global().async { suite() } } else { e.pret = true; suite() }
        case .dire(let t, let f): if f { print("  DIRE", t); DispatchQueue.global().async { suite() } }
        case .indisponible(let m): print("  INDISPONIBLE", m); fin.signal()
        default: break
        }
    }
    do { try lien.demarrer() } catch { exit(1) }
    _ = fin.wait(timeout: .now() + 60)
    lien.arreter()
    exit(0)
}
if args.contains("--rapport") {
    // Un call fictif (entreprise inventée) : un nom mal transcrit, un montant qui contredit le contexte, un engagement daté.
    var j = Journal()
    let t0 = Date().addingTimeInterval(-26 * 60)
    func a(_ m: Double) -> Date { t0.addingTimeInterval(m * 60) }
    j.debut = t0
    j.participants = ["Jane Doe", "Marc Petit"]
    j.prises = [
        .init(quand: a(0), canal: .eux, texte: "Thanks for joining. We need a first view of what the data can support before the fifth of December.", qui: "Jane Doe"),
        .init(quand: a(2), canal: .moi, texte: "Of course. We'd start with the invoices and the rebates, read-only."),
        .init(quand: a(5), canal: .eux, texte: "Our SQL server is on premises. Is that a problem?", qui: "Marc Petit"),
        .init(quand: a(6), canal: .moi, texte: "No problem. Fabric reads it through the data gateway, read-only."),
        .init(quand: a(10), canal: .eux, texte: "And what about freight costs in the net price?", qui: "Jane Doe"),
        .init(quand: a(11), canal: .moi, texte: "I don't know yet. I'll check and send you the answer in writing by Thursday."),
        .init(quand: a(15), canal: .eux, texte: "This is Mark, I can open the guest account on Monday.", qui: "Marc Petit"),
        .init(quand: a(18), canal: .eux, texte: "And the fee was thirteen thousand pounds, right?", qui: "Jane Doe"),
        .init(quand: a(19), canal: .moi, texte: "That's one for Paul. He'll confirm it today."),
        .init(quand: a(25), canal: .eux, texte: "OK. Please send me a summary by Friday.", qui: "Jane Doe"),
    ]
    j.hints = ["Passerelle : If I may add, the gateway only makes outbound connections, so no inbound port.",
               "Transport : If I may add, we can treat freight as a separate cost line."]
    let contexte = "Expected participants: Jane Doe (client, finance director), Marc Petit (client, IT), Paul Martin (your partner, owns the contract and the price)\n\nAcme Filters sells filters to distributors. Price of the offer: £30,000. Go/no-go on 5 December."
    let fin = DispatchSemaphore(value: 0)
    let dossier = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("souffleur-test")
    let debut = Date()
    Memoire.redigerAvecIA(j, contexte: contexte, avancement: { v, etape, partiel in
        print("\r\(Int((v * 100).rounded())) %  \(etape)  (\(partiel.count) car., \(Int(Date().timeIntervalSince(debut))) s)          ", terminator: "")
        fflush(stdout)
    }) { texte in
        let u = Memoire.enregistrer(texte: texte ?? "ECHEC", dossier: dossier, nom: "test.md")
        print("\nterminé en \(Int(Date().timeIntervalSince(debut))) s, \(u?.path ?? "non enregistré")\n")
        print(texte ?? "ECHEC")
        fin.signal()
    }
    _ = fin.wait(timeout: .now() + 480)
    exit(0)
}


if let i = args.firstIndex(of: "--eval-ia"), i + 1 < args.count {
    let moteur = Moteur(arbre: arbre)
    moteur.chargerSens()
    let lignes = ((try? String(contentsOfFile: args[i + 1], encoding: .utf8))?.components(separatedBy: "\n") ?? [])
        .map { $0.components(separatedBy: "\t") }.filter { $0.count == 2 && !$0[0].hasPrefix("#") }
    final class Compte: @unchecked Sendable { var k = 0, juste = 0, redige = 0, rien = 0, t = Date(), debut = Date(); var temps: [Double] = []; var rates: [String] = [] }
    let c = Compte()
    let fin = DispatchSemaphore(value: 0)
    let lien = LienIA(systeme: Consigne.systeme(base: Base.texte(dossier: Memoire.verbatims, mission: missionNom), participants: arbre.participants))
    func suivante() {
        guard c.k < lignes.count else { fin.signal(); return }
        let l = lignes[c.k]
        let cands = moteur.chercher(l[0], limite: 8).compactMap { arbre.noeuds[$0.id] }
        c.t = Date()
        lien.envoyer(Consigne.tour(eux: l[0], moi: "", ecran: "", candidats: cands, langue: Moteur.langue(de: l[0])))
    }
    func resultat(_ id: String?) {
        let l = lignes[c.k]
        c.temps.append(Date().timeIntervalSince(c.t))
        if let id, l[1].components(separatedBy: ",").contains(id) { c.juste += 1 } else { c.rates.append("\(l[0]) => \(l[1]) / \(id ?? "autre")") }
        c.k += 1
        DispatchQueue.global().async { suivante() }
    }
    final class Ini: @unchecked Sendable { var fait = false }
    let ini = Ini()
    lien.surEvenement = { ev in
        switch ev {
        case .rien:
            if !ini.fait { ini.fait = true; suivante() } else { c.rien += 1; resultat(nil) }
        case .afficher(let id): resultat(id.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")))
        case .dire(_, let f): if f { c.redige += 1; resultat(nil) }
        case .ferme(let m): print("FERME", m); fin.signal()
        default: break
        }
    }
    do { try lien.demarrer() } catch { print(error); exit(1) }
    _ = fin.wait(timeout: .now() + 500)
    lien.arreter()
    let tri = c.temps.sorted()
    print("L'IA : \(c.k) phrases, bon noeud \(c.juste * 100 / max(c.k, 1)) %, rédigé \(c.redige), rien \(c.rien)")
    if !tri.isEmpty { print(String(format: "Délai médian %.2f s, 95e centile %.2f s", tri[tri.count / 2], tri[tri.count * 95 / 100])) }
    c.rates.prefix(30).forEach { print(" - \($0)") }
    exit(0)
}

var alertes: [String] = pbs.map(\.description)
// Signes qui se lisent mal à voix haute. Ajoute tes propres mots à éviter avec `mots_a_eviter:` dans le profil.
let interdits = ["—", "–"] + (Profil.courant["mots_a_eviter"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }

func mots(_ s: String) -> Int { s.split(separator: " ").count }

for n in arbre.noeuds.values.sorted(by: { ($0.branche, $0.ligne) < ($1.branche, $1.ligne) }) {
    let lieu = "\(n.branche):\(n.ligne) \(n.id)"
    var textes = [n.q.maison, n.q.etrangere]
    for r in n.r {
        textes += [r.maison, r.etrangere]
        if mots(r.maison) > 48 || mots(r.etrangere) > 48 { alertes.append("\(lieu) : réponse trop longue pour un prompteur (\(max(mots(r.maison), mots(r.etrangere))) mots)") }
        if r.maison.contains(": ") || r.etrangere.contains(": ") { alertes.append("\(lieu) : deux-points dans une réponse") }
    }
    if let p = n.p {
        textes += [p.maison, p.etrangere]
        if mots(p.maison) > 62 || mots(p.etrangere) > 62 { alertes.append("\(lieu) : version technique trop longue") }
    }
    for t in textes {
        for i in interdits where t.lowercased().contains(i) { alertes.append("\(lieu) : mot ou signe à éviter « \(i) »") }
    }
}

// Tout noeud doit être atteignable depuis une entrée de sa branche.
for b in arbre.branches {
    var vus = Set<String>()
    var pile = arbre.entrees(b).map(\.id)
    while let id = pile.popLast() {
        if vus.insert(id).inserted { pile += arbre.noeuds[id]?.suites ?? [] }
    }
    for id in b.ids where !vus.contains(id) { alertes.append("\(b.id) : \(id) inatteignable") }
}

if args.contains("--detail") || true {
    var total = 0
    for b in arbre.branches {
        let ns = b.ids.compactMap { arbre.noeuds[$0] }
        total += ns.count
        let tech = ns.filter { $0.p != nil }.count
        print(String(format: "%3d %-22@ %3d noeuds, %3d entrées, %3d versions techniques", b.ordre, b.id as NSString, ns.count, arbre.entrees(b).count, tech))
    }
    let liens = arbre.noeuds.values.reduce(0) { $0 + $1.suites.count }
    print("TOTAL \(total) noeuds, \(liens) liens")
}
if alertes.isEmpty { print("OK") } else {
    print("\(alertes.count) alerte(s)")
    alertes.prefix(80).forEach { print(" ! \($0)") }
    exit(1)
}
