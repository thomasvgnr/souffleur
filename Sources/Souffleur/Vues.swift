import SouffleurCore
import SwiftUI
import Translation

// Règles reprises de la grille d'Apple pour la Dynamic Island :
// fond noir opaque, contenu serré contre la caméra, marges concentriques,
// texte en graisse medium ou plus, une couleur par sens, peu de contrôles.

private let marge: CGFloat = 14
private let rayonOuvert: CGFloat = 26
private let carteFond = Color(white: 0.115)
/// Ouvrir rebondit à peine, comme l'île de l'iPhone. Fermer ne rebondit pas :
/// un dépassement ferait passer l'île sous l'encoche et laisserait voir un trou.
private let ouvrir = Animation.spring(response: 0.38, dampingFraction: 0.78)
private let fermer = Animation.spring(response: 0.32, dampingFraction: 1)
/// Le contenu qui change pendant la lecture glisse sans rebond, pour ne pas faire danser le texte.
private let ressort = Animation.smooth(duration: 0.28)
/// Le contenu arrive quand la forme a déjà pris de l'avance, et part avant qu'elle se referme.
private let apparition = AnyTransition.asymmetric(
    insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .top)).animation(.easeOut(duration: 0.22).delay(0.07)),
    removal: .opacity.animation(.easeIn(duration: 0.09)))

/// La forme de l'île : collée au haut de l'écran, avec des angles qui prolongent l'encoche.
struct Encoche: Shape {
    var haut: CGFloat
    var bas: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(haut, bas) }
        set {
            haut = newValue.first
            bas = newValue.second
        }
    }

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + haut, y: r.minY + haut), control: CGPoint(x: r.minX + haut, y: r.minY))
        // Angles du bas en courbe continue, comme les coins d'écran d'Apple : la courbure monte sans cassure.
        let k: CGFloat = 0.45
        p.addLine(to: CGPoint(x: r.minX + haut, y: r.maxY - bas))
        p.addCurve(to: CGPoint(x: r.minX + haut + bas, y: r.maxY),
                   control1: CGPoint(x: r.minX + haut, y: r.maxY - bas * k), control2: CGPoint(x: r.minX + haut + bas * k, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - haut - bas, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX - haut, y: r.maxY - bas),
                   control1: CGPoint(x: r.maxX - haut - bas * k, y: r.maxY), control2: CGPoint(x: r.maxX - haut, y: r.maxY - bas * k))
        p.addLine(to: CGPoint(x: r.maxX - haut, y: r.minY + haut))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - haut, y: r.minY))
        p.closeSubpath()
        return p
    }
}

/// Barres de niveau, comme l'appel en cours sur iPhone. Elles montrent qui parle.
/// Le code couleur de l'île. Une couleur par sens, jamais deux.
enum Couleurs {
    /// Blanc : ce que tu dis. Une phrase sur deux en bleu très pâle pour séparer les phrases.
    static let phraseAlternee = Color(red: 0.78, green: 0.88, blue: 1.0)
    // Gris : facultatif ou à ne pas lire (accroche, traduction, prononciation, fin).
    // Jaune : note pour toi, à ne pas dire. Vert : les autres, qui parle, l'écoute.
    // Bleu : l'IA. Rouge : stop et secours.
}

struct Barres: View {
    let niveaux: [CGFloat]
    let couleur: Color
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(Array(niveaux.enumerated()), id: \.offset) { _, n in
                Capsule().fill(couleur).frame(width: 2.5, height: 4 + n * 14)
            }
        }
        .frame(height: 18)
    }
}

struct Outil: View {
    let symbole: String
    var texte: String?
    var aide: String
    var teinte: Color = .white
    var plein: Color?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbole).font(.system(size: 12.5, weight: .semibold))
                if let texte { Text(texte).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).fixedSize() }
            }
            .foregroundStyle(plein == nil ? teinte : .white)
            .padding(.horizontal, texte == nil ? 10 : 11)
            .frame(height: 32)
            .background(Capsule().fill(plein ?? carteFond))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(aide)
    }
}

struct Carte: View {
    let titre: String
    var detail: String?
    var numero: Int?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 10) {
                if let numero {
                    Text("\(numero)")
                        .font(.system(size: 12, weight: .bold).monospacedDigit())
                        .foregroundStyle(.black)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(.white))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(titre).font(.system(size: 15, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.leading).lineLimit(2)
                    if let detail {
                        Text(detail).font(.system(size: 13, weight: .regular)).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8)
            .padding(.horizontal, 11)
            .background(RoundedRectangle(cornerRadius: rayonOuvert - marge, style: .continuous).fill(carteFond))
            .contentShape(RoundedRectangle(cornerRadius: rayonOuvert - marge, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// Une relance en une ligne, pour garder l'île basse pendant la lecture.
struct Puce: View {
    let titre: String
    let numero: Int
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text("\(numero)")
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(.black)
                    .frame(width: 17, height: 17)
                    .background(Circle().fill(.white))
                Text(titre).font(.system(size: 13, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 30)
            .background(Capsule().fill(carteFond))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

struct Ile: View {
    @ObservedObject var e: Etat
    @FocusState private var champ: Bool
    @FocusState private var champSignal: Bool
    @State private var survol = false

    private var ouvert: Bool { e.ile != .repos }
    // Fermée, l'île prolonge l'encoche : petits angles. Ouverte, les angles suivent ceux de l'écran.
    private var hautAngle: CGFloat { ouvert ? 14 : 7 }
    private var basAngle: CGFloat { ouvert ? rayonOuvert : (survol ? 13 : 11) }
    private let aile: CGFloat = 50

    private var largeur: CGFloat {
        // Au survol, l'île fermée s'élargit un peu pour dire qu'on peut cliquer, sans quitter le haut de l'écran.
        let repos = e.encoche.width + 2 * (aile + (survol ? 7 : 0)) + 2 * hautAngle
        switch e.ile {
        case .repos: return repos
        case .direct: return 640
        case .prompteur: return 860
        case .menu: return 800
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ile.onGeometryChange(for: CGSize.self) { $0.size } action: { e.surTaille?($0) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
        .animation(e.ile == .repos ? fermer : ouvrir, value: e.ile)
        .animation(ouvrir, value: survol)
        .animation(ressort, value: e.propositions.map(\.id))
        .onChange(of: e.focusRecherche) { champ = true }
        .onChange(of: e.focusSignal) { champSignal = true }
        .animation(ressort, value: e.reponses.map(\.id))
        .animation(ressort, value: e.pops.map(\.id))
        .animation(ressort, value: e.alerteStop)
    }

    private var ile: some View {
        VStack(spacing: 0) {
            entete
            if ouvert {
                VStack(alignment: .leading, spacing: 10) {
                    if e.ile == .menu { recherche }
                    bandeaux
                    contenu
                    barreOutils
                }
                .padding(.horizontal, marge)
                .padding(.top, 8)
                .padding(.bottom, marge)
                .transition(apparition)
            }
        }
        .padding(.horizontal, hautAngle)
        .frame(width: largeur)
        .background(Encoche(haut: hautAngle, bas: basAngle).fill(Color.black))
        .overlay(Encoche(haut: hautAngle, bas: basAngle).stroke(Color.white.opacity(ouvert ? 0.1 : 0), lineWidth: 1))
        .clipShape(Encoche(haut: hautAngle, bas: basAngle))
        .contentShape(Encoche(haut: hautAngle, bas: basAngle))
        .onHover { dedans in survol = dedans && !ouvert }
        .onChange(of: e.ile) { survol = false }
    }

    /// Les deux ailes gardent leur place de l'état replié à l'état ouvert, serrées contre la caméra.
    private var entete: some View {
        HStack(spacing: 0) {
            HStack(spacing: 7) {
                Spacer(minLength: 0)
                if ouvert, e.ecoute {
                    Text(e.parle == .moi ? T("Toi") : e.orateur.map { AnalyseTeams.court($0, parmi: e.presents) } ?? "Call").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
                }
                aileGauche
            }
            .frame(maxWidth: .infinity)

            Color.clear.frame(width: e.encoche.width + 12)

            HStack(spacing: 7) {
                aileDroite
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity)
        }
        .frame(height: e.encoche.height)
        .contentShape(Rectangle())
        .onTapGesture {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            e.basculerIle()
        }
    }

    @ViewBuilder private var aileGauche: some View {
        if e.ecoute {
            Barres(niveaux: e.niveauEux, couleur: .green)
        } else {
            Image(systemName: "waveform").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var aileDroite: some View {
        if e.iaReflechit {
            Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(.blue)
        } else if !e.reponses.isEmpty, !ouvert {
            Text("\(e.reponses.count)").font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                .frame(width: 20, height: 20).background(Circle().fill(Color.blue))
        } else if !e.propositions.isEmpty, !ouvert {
            Text("\(e.propositions.count)").font(.system(size: 13, weight: .bold).monospacedDigit()).foregroundStyle(.white)
                .frame(width: 20, height: 20).background(Circle().fill(Color.blue))
        } else if e.ecoute {
            TimelineView(.periodic(from: e.debutEcoute, by: 1)) { c in
                Text(Etat.duree(depuis: e.debutEcoute, a: c.date))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.green)
            }
        } else {
            Text(e.langue.code.uppercased()).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
        }
    }

    private var recherche: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            TextField("", text: $e.recherche, prompt: Text(T("Rechercher, dans tes deux langues")).foregroundStyle(.secondary))
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium))
                .focused($champ)
                .onSubmit { e.validerRecherche() }
                .onExitCommand { if e.recherche.isEmpty { e.replier() } else { e.recherche = "" } }
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(RoundedRectangle(cornerRadius: rayonOuvert - marge, style: .continuous).fill(carteFond))
    }

    @ViewBuilder private var bandeaux: some View {
        if let s = e.alerteStop {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill").font(.system(size: 17, weight: .bold))
                Text(s).font(.system(size: 18, weight: .bold))
                Spacer()
                Button { e.alerteStop = nil } label: { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).frame(width: 26, height: 26).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(minHeight: 42)
            .background(RoundedRectangle(cornerRadius: rayonOuvert - marge, style: .continuous).fill(Color.red))
            .transition(.opacity)
        }
        if e.ile == .menu, !e.ecoute { demarrage }
        if e.callDetecte {
            HStack(spacing: 8) {
                Image(systemName: "phone.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.green)
                Text(T("Call détecté")).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                Spacer()
                Outil(symbole: "xmark", aide: T("Pas ce call")) { e.ignorerCall() }
                Outil(symbole: "waveform", texte: T("Sans l'IA"), aide: T("Écoute et sous-titres seulement")) { e.demarrerCall(avecIA: false) }
                Outil(symbole: "sparkles", texte: T("Avec l'IA"), aide: T("Écoute et réponses en direct"), plein: .blue) { e.demarrerCall(avecIA: true) }
            }
        }
        if e.confirmerIA {
            VStack(alignment: .leading, spacing: 8) {
                Text(T("Les mots du call partiront chez le fournisseur de l'IA. Les participants sont-ils prévenus, et l'entraînement est-il coupé sur ton compte ?"))
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6) {
                    Spacer()
                    Outil(symbole: "xmark", texte: T("Annuler"), aide: T("Ne pas activer")) { e.confirmerIA = false }
                    Outil(symbole: "checkmark", texte: T("Activer l'IA"), aide: T("Activer l'IA"), plein: .blue) { e.activerIA() }
                }
            }
        }
        if e.langueAInstaller {
            HStack(spacing: 8) {
                Text(T("Cette langue n'est pas installée")).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                Spacer()
                Outil(symbole: "xmark", aide: T("Plus tard")) { e.langueAInstaller = false }
                Outil(symbole: "arrow.down", texte: T("Télécharger"), aide: T("Télécharger la langue"), plein: .blue) { e.installerLangue() }
            }
        }
        if let m = e.message {
            Text(m).font(.system(size: 13, weight: .medium)).foregroundStyle(.yellow).fixedSize(horizontal: false, vertical: true)
        }
        if e.ile == .direct, e.ecoute, e.langue == .etrangere, Langues.bilingue, !e.traductionPrete {
            HStack {
                Spacer()
                Outil(symbole: "translate", texte: T("Installer la traduction en direct"), aide: T("Une seule fois, pour voir la traduction en direct")) { e.demanderTraduction = true }
                Spacer()
            }
        }
        if let c = e.conseil {
            // EVITE signale ce qu'il ne faut pas dire : en rouge, distinct des conseils ordinaires.
            let piege = e.conseilPiege
            HStack(spacing: 6) {
                Image(systemName: piege ? "xmark.octagon.fill" : "sparkles").foregroundStyle(piege ? .red : .blue)
                Text(c).foregroundStyle(piege ? Color(red: 1, green: 0.55, blue: 0.5) : .white)
            }
            .font(.system(size: 15, weight: .semibold))
        }
        if e.signal {
            HStack(spacing: 8) {
                Image(systemName: "flag.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.yellow)
                TextField("", text: $e.noteSignal, prompt: Text(T("Signal noté. Ajoute un mot si tu veux, puis Entrée")).foregroundStyle(.secondary))
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .medium))
                    .focused($champSignal)
                    .onSubmit { e.validerSignal() }
                    .onExitCommand { e.validerSignal() }
            }
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(RoundedRectangle(cornerRadius: rayonOuvert - marge, style: .continuous).fill(carteFond))
        }
    }

    @ViewBuilder private var contenu: some View {
        if !e.recherche.isEmpty {
            resultats
        } else {
            switch e.ile {
            case .direct:
                presence
                sousTitres
                definitionsEntendues
                onglets
                propositions
                popups
            case .prompteur:
                presence
                if e.ecoute, !e.entendu.isEmpty { ligneEntendue }
                onglets
                propositions
                prompteur
                definitionsEntendues
                popups
            case .menu:
                switch e.ecran {
                case .branche(let id): branche(id)
                case .secours: secours
                case .rapport: rapport
                default: accueil
                }
            case .repos:
                EmptyView()
            }
        }
    }

    /// Combien ils sont, qui ils sont, et qui parle. Ou ce qu'il manque pour le savoir.
    @ViewBuilder private var presence: some View {
        if e.ecoute {
            if e.accesTeamsManquant {
                HStack(spacing: 8) {
                    Text(T("Pour voir qui parle, autorise Souffleur à lire Teams.")).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary)
                    Spacer()
                    Button(T("Autoriser")) { e.autoriserTeams() }.buttonStyle(.plain).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(.blue)
                }
            } else if e.reunionTeams, !e.sousTitresTeams {
                Text(T("Pour voir qui parle : Teams, Plus, Langue et voix, Afficher les sous-titres en direct."))
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
            } else if !e.presents.isEmpty {
                HStack(spacing: 10) {
                    Text(T("%@ dans le call", "\(e.nombreCall ?? e.presents.count + 1)")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary).fixedSize()
                    ForEach(e.presents.prefix(6), id: \.self) { n in
                        let parle = n == e.orateur
                        HStack(spacing: 4) {
                            Circle().fill(parle ? Color.green : Color.clear).frame(width: 6, height: 6)
                            Text(AnalyseTeams.court(n, parmi: e.presents)).font(.system(size: 12.5, weight: parle ? .bold : .medium)).foregroundStyle(parle ? .white : .secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
        }
    }

    /// Le départ se fait en un clic. L'information sur l'IA reste visible à chaque call.
    private var demarrage: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Outil(symbole: "sparkles", texte: T("Démarrer le call avec l'IA"), aide: T("Écoute et réponses en direct"), plein: .blue) { e.demarrerCall(avecIA: true) }
                Outil(symbole: "waveform", texte: T("Sans l'IA"), aide: T("Écoute et sous-titres seulement, rien ne quitte le Mac")) { e.demarrerCall(avecIA: false) }
                Spacer()
                if let q = e.quota { JaugeQuota(c: q) }
            }
            Text(T("Avec l'IA, les mots du call partent chez le fournisseur de l'IA. Préviens les participants et coupe l'entraînement sur ton compte."))
                .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        }
    }

    /// Les hints : ce que tu pourrais dire. Ils s'accumulent pendant le call, un clic en ouvre un.
    @ViewBuilder private var popups: some View {
        if !e.pops.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(T("Hints du call")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                    Text("\(e.pops.count)").font(.system(size: 12, weight: .bold).monospacedDigit()).foregroundStyle(.secondary)
                    Spacer()
                    if e.pops.count > 1 {
                        Button(e.tousHints ? T("Réduire") : T("Voir tout")) { e.tousHints.toggle() }
                            .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(.blue)
                    }
                }
                if e.tousHints {
                    ScrollView {
                        VStack(spacing: 5) { ForEach(e.pops.reversed()) { carteHint($0) } }
                    }
                    .frame(height: min(240, CGFloat(e.pops.count) * 58))
                    .scrollIndicators(.never)
                } else {
                    // La dernière question à poser reste visible, même si un autre hint arrive après.
                    if let q = e.pops.last(where: { $0.sujet.hasPrefix("Question") }) { carteHint(q) }
                    if let h = e.pops.last(where: { !$0.sujet.hasPrefix("Question") }) { carteHint(h) }
                }
            }
        }
    }

    private func carteHint(_ p: Pop) -> some View {
        let question = p.sujet.hasPrefix("Question")
        return HStack(alignment: .top, spacing: 8) {
            Button { e.prendrePop(p) } label: {
                Group {
                    if question {
                        // Question à poser : gros texte, lisible d'un coup d'œil pendant le call.
                        VStack(alignment: .leading, spacing: 3) {
                            Text(T("Question à poser")).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(red: 0.55, green: 0.82, blue: 1.0))
                            Text(Nombres.enLettres(p.texte, langue: e.langue)).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                                .lineLimit(3)
                        }
                    } else {
                        (Text(p.sujet + "  ").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                            + Text(Nombres.enLettres(p.texte, langue: e.langue)).font(.system(size: 13.5, weight: .medium)).foregroundStyle(.white))
                            .lineLimit(2)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(T("Ouvrir ce hint dans le prompteur"))
            Button { e.fermerPop(p) } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary).frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(T("Retirer ce hint"))
        }
        .padding(.vertical, question ? 9 : 6)
        .padding(.leading, 11)
        .padding(.trailing, 5)
        .background(RoundedRectangle(cornerRadius: rayonOuvert - marge, style: .continuous).fill(question ? Color(red: 0.10, green: 0.30, blue: 0.55) : carteFond))
        .transition(.opacity)
    }

    /// Une réponse par question : 1, 2, 3. Un clic ouvre, la croix ferme.
    @ViewBuilder private var onglets: some View {
        if !e.reponses.isEmpty {
            HStack(spacing: 6) {
                ForEach(Array(e.reponses.enumerated()), id: \.element.id) { i, r in
                    let choisi = r.id == e.active
                    HStack(spacing: 6) {
                        Text("\(i + 1)").font(.system(size: 11, weight: .bold).monospacedDigit())
                            .foregroundStyle(choisi ? .white : .black)
                            .frame(width: 17, height: 17)
                            .background(Circle().fill(choisi ? Color.black : Color.white))
                        Text(r.sujet).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                            .foregroundStyle(choisi ? .black : .white)
                        Button { e.fermerReponse(r.id) } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(choisi ? Color.black.opacity(0.6) : .secondary)
                                .frame(width: 24, height: 28).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(T("Fermer (⌥W)"))
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 4)
                    .frame(height: 32)
                    .background(Capsule().fill(choisi ? Color.white : carteFond))
                    .contentShape(Capsule())
                    .onTapGesture { e.activer(r.id) }
                    .transition(.opacity)
                }
                Spacer(minLength: 0)
            }
        }
    }

    /// Ce que disent les gens, en gros, avec la traduction juste dessous.
    @ViewBuilder private var sousTitres: some View {
        if e.ecoute {
            VStack(alignment: .center, spacing: 5) {
                if e.entendu.isEmpty {
                    Text(T("En attente de la conversation")).font(.system(size: 17, weight: .medium)).foregroundStyle(.secondary)
                } else {
                    if let o = e.orateur {
                        Text(AnalyseTeams.court(o, parmi: e.presents)).font(.system(size: 13, weight: .bold)).foregroundStyle(.green)
                    }
                    Text(e.entendu)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .truncationMode(.head)
                        .multilineTextAlignment(.center)
                        
                    if !e.traduit.isEmpty {
                        Text(e.traduit)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.head)
                            .multilineTextAlignment(.center)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
    }

    /// Les mots techniques que les autres viennent de dire, avec leur définition.
    @ViewBuilder private var definitionsEntendues: some View {
        if e.ecoute, !e.definitions.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(e.definitions) { d in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "book.closed").font(.system(size: 12, weight: .semibold)).foregroundStyle(.teal)
                        (Text(d.mot).font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                         + Text("  " + d.sens).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary))
                            .lineLimit(2)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var ligneEntendue: some View {
        VStack(spacing: 1) {
            Text(e.entendu).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            if !e.traduit.isEmpty {
                Text(e.traduit).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var propositions: some View {
        if !e.propositions.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(e.propositions.enumerated()), id: \.element.id) { i, r in
                    if let n = e.arbre.noeuds[r.id] {
                        Carte(titre: n.q[e.langue], numero: i + 1) { e.ouvrir(n.id) }
                            .transition(.opacity)
                    }
                }
            }
        }
    }

    private var resultats: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(e.resultats, id: \.id) { r in
                    if let n = e.arbre.noeuds[r.id] {
                        Carte(titre: n.q[e.langue], detail: n.r.first.map { e.arbre.texte($0[e.langue]) } ?? n.note) { e.ouvrir(r.id) }
                    }
                }
                if e.resultats.isEmpty {
                    Text(e.arbre.noeuds["so-trou"]?.r.first.map { e.arbre.texte($0[e.langue]) } ?? "…")
                        .font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                }
            }
        }
        .frame(height: 330)
        .scrollIndicators(.never)
    }

    private var accueil: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !e.missions.isEmpty {
                    HStack(spacing: 6) {
                        Text(T("Mission")).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
                        Outil(symbole: "circle.dashed", texte: T("Aucune"), aide: T("Aucune mission"), plein: e.mission == nil ? .blue : nil) { e.mission = nil }
                        ForEach(e.missions, id: \.path) { m in
                            Outil(symbole: "briefcase.fill", texte: m.deletingPathExtension().lastPathComponent.capitalized, aide: T("Charger cette mission"), plein: e.mission == m ? .blue : nil) { e.mission = m }
                        }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 138), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(e.arbre.branches.filter { $0.id != "secours" }) { b in
                        Button { e.aller(.branche(b.id)) } label: {
                            Text(b.titre[.maison]).font(.system(size: 14, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8).padding(.horizontal, 11)
                                .background(RoundedRectangle(cornerRadius: rayonOuvert - marge, style: .continuous).fill(b.mission ? Color.blue.opacity(0.75) : carteFond))
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .frame(height: 300)
        .scrollIndicators(.never)
    }

    private func branche(_ id: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 5) {
                if let b = e.arbre.branche(id) {
                    Text(b.titre[.maison]).font(.system(size: 17, weight: .semibold)).foregroundStyle(.white).padding(.bottom, 2)
                    ForEach(e.arbre.entrees(b)) { n in
                        Carte(titre: n.q[e.langue]) { e.ouvrir(n.id) }
                    }
                }
            }
        }
        .frame(height: 330)
        .scrollIndicators(.never)
    }

    private var secours: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                Text(T("Respire. Trois secondes de silence, c'est normal.")).font(.system(size: 14, weight: .medium)).foregroundStyle(.secondary)
                if let b = e.arbre.branche("secours") {
                    ForEach(b.ids, id: \.self) { id in
                        if let n = e.arbre.noeuds[id] {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(n.q[.maison]).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
                                Text(n.r.first.map { e.arbre.texte($0[e.langue]) } ?? (n.note ?? ""))
                                    .font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(height: 330)
        .scrollIndicators(.never)
    }

    private var rapport: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if let u = e.rapportFichier {
                    Outil(symbole: "doc.text", texte: T("Ouvrir le compte rendu"), aide: u.path, plein: .blue) { NSWorkspace.shared.open(u) }
                    Outil(symbole: "folder", texte: T("Voir le dossier"), aide: u.deletingLastPathComponent().path) { NSWorkspace.shared.activateFileViewerSelecting([u]) }
                }
                Spacer()
                Outil(symbole: "xmark", texte: T("Fermer"), aide: T("Replier l'île")) { e.replier() }
            }
            // Pendant la rédaction : l'étape en cours, le pourcentage et la barre ; le texte s'écrit en dessous.
            if let a = e.rapportAvancement {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(e.rapportEtape).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                        Spacer()
                        Text("\(Int((a * 100).rounded())) %").font(.system(size: 13, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.75))
                    }
                    ProgressView(value: a).progressViewStyle(.linear).tint(.blue)
                        .animation(.easeOut(duration: 0.3), value: a)
                }
            }
            ScrollView {
                Text(e.rapport).font(.system(size: 14, weight: .regular)).foregroundStyle(.white).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: e.rapportAvancement == nil ? 330 : 296)
        }
    }

    /// Le texte est centré sous la caméra, pour garder le regard au plus près de l'objectif.
    private var prompteur: some View {
        VStack(alignment: .center, spacing: 6) {
            if let n = e.noeudCourant {
                Text(n.q[e.langue]).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            ScrollViewReader { lecteur in
                ScrollView {
                    VStack(alignment: .leading, spacing: e.taille * 0.12) {
                        if !e.accroche.isEmpty {
                            (Text(T("facultatif") + "  ").font(.system(size: 12, weight: .semibold)).foregroundStyle(.tertiary)
                                + Text(Nombres.enLettres(e.accroche, langue: e.langue)).font(.system(size: e.taille * 0.72, weight: .medium)).italic().foregroundStyle(.secondary))
                                .padding(.bottom, e.taille * 0.2)
                        }
                        // Une phrase par bloc, serrée ; un blanc net entre deux phrases.
                        // Une phrase sur deux en bleu très pâle : on voit où chaque phrase commence et finit.
                        ForEach(Array(groupes.enumerated()), id: \.offset) { k, g in
                            VStack(alignment: .leading, spacing: e.taille * 0.08) {
                                ForEach(g, id: \.self) { i in
                                    Text(i < e.lignesStylees.count ? e.lignesStylees[i] : AttributedString(e.lignes[i]))
                                        .font(.system(size: e.taille, weight: .regular))
                                        .foregroundStyle(k % 2 == 0 ? Color.white : Couleurs.phraseAlternee)
                                        .id(i)
                                }
                            }
                            .padding(.bottom, e.taille * 0.45)
                        }
                        // On s'attend toujours à une phrase de plus : la fin est dite clairement.
                        if !e.lignes.isEmpty {
                            if e.ecran == .libre, !e.libreFini {
                                Text(T("La suite arrive")).font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
                            } else {
                                Label(T("Fin. Baisse la voix et tais-toi."), systemImage: "arrow.down.right")
                                    .font(.system(size: 15, weight: .bold)).foregroundStyle(.white.opacity(0.75))
                                    .padding(.top, 2)
                            }
                        }
                        if e.lignes.isEmpty, let n = e.noeudCourant?.note {
                            Text(n).font(.system(size: e.taille * 0.75, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.center)
                        }
                    }
                    // Toute la largeur, alignée à gauche : l'œil retrouve le début de chaque ligne.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 14)
                }
                // Tu fais défiler toi-même, à la molette ou au trackpad. Rien ne bouge seul.
                // Chaque nouvelle réponse repart du haut.
                .id(e.active?.uuidString ?? e.texteCourant)
                .frame(height: hauteurTexte)
                .scrollIndicators(.visible)
                .onChange(of: e.ligne) { _, i in lecteur.scrollTo(i, anchor: .top) }
            }
            pied
        }
    }

    /// Les lignes regroupées par phrase, pour voir où chaque phrase commence et finit.
    private var groupes: [[Int]] {
        var res: [[Int]] = [[]]
        for (i, l) in e.lignes.enumerated() {
            res[res.count - 1].append(i)
            let t = l.trimmingCharacters(in: .whitespaces)
            if let c = t.last, ".?!".contains(c), i < e.lignes.count - 1 { res.append([]) }
        }
        return res.filter { !$0.isEmpty }
    }

    private var hauteurTexte: CGFloat {
        let n = CGFloat(min(max(e.lignes.count + (e.accroche.isEmpty ? 0 : 1), 1), 6))
        return n * (e.taille * 1.2 + e.taille * 0.16) + 2
    }

    @ViewBuilder private var pied: some View {
        if !e.chiffresDouteux.isEmpty {
            Label(T("Chiffre à vérifier : ") + e.chiffresDouteux.joined(separator: ", "), systemImage: "exclamationmark.circle.fill")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.yellow)
        }
        if let n = e.noeudCourant?.note, !e.lignes.isEmpty {
            Text(n).font(.system(size: 13, weight: .medium)).foregroundStyle(.yellow).lineLimit(2).multilineTextAlignment(.center)
        }
        if e.langue == .etrangere {
            let sons = e.prononciation.dans(e.texteCourant)
            if !sons.isEmpty {
                Text(sons.map { "\($0.mot)  \($0.son)" }.joined(separator: "   ·   "))
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(.secondary).lineLimit(1)
            }
            if !e.traduction.isEmpty {
                Text(e.traduction).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.tertiary).lineLimit(2)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
        }
        suites
    }

    private var suites: some View {
        let debut = e.propositions.count
        // Pendant un call avec l'IA, les réponses viennent seules : rien d'autre à cliquer.
        let tous = e.ecoute && e.ia ? [] : Array(e.suites.prefix(max(0, 2 - debut)))
        return HStack(spacing: 6) {
            ForEach(Array(tous.enumerated()), id: \.offset) { i, n in
                Puce(titre: n.q[e.langue], numero: debut + i + 1) { e.ouvrir(n.id) }
            }
        }
    }

    /// Tout se fait à la souris. « Je bloque » reste toujours au même endroit.
    private var barreOutils: some View {
        HStack(spacing: 5) {
            switch e.ile {
            case .prompteur:
                if e.active == nil {
                    Outil(symbole: "chevron.left", texte: T("Retour"), aide: T("Revenir en arrière")) { e.retour() }
                }
                Outil(symbole: e.reperes ? "text.alignleft" : "list.bullet", texte: e.reperes ? T("Texte") : T("Repères"), aide: T("Lire le texte, ou seulement des mots-clés pour parler avec tes mots")) { e.reperes.toggle() }
                if let n = e.noeudCourant, n.p != nil {
                    Outil(symbole: "graduationcap", texte: e.plus ? T("Simple") : T("Technique"), aide: T("Changer de niveau"), plein: e.plus ? .blue : nil) { e.plus.toggle(); e.miseEnLignes() }
                }
                if e.ia {
                    Outil(symbole: "scissors", texte: T("Plus court"), aide: T("Demander à l'IA une version plus courte")) { e.ajuster("Make the text shorter") }
                    Outil(symbole: "arrow.triangle.2.circlepath", texte: T("Autre"), aide: T("Demander à l'IA une autre réponse")) { e.ajuster("Suggest another answer") }
                }
            case .direct:
                Outil(symbole: "magnifyingglass", texte: T("Chercher"), aide: T("Chercher une réponse dans ta base")) { e.ouvrirRecherche() }
            default:
                Outil(symbole: "chevron.left", texte: T("Retour"), aide: T("Revenir en arrière")) { e.retour() }
                Outil(symbole: "square.grid.2x2", texte: T("Sujets"), aide: T("Parcourir les sujets")) { e.aller(.accueil) }
            }
            Spacer()
            if e.ile == .menu {
                if Langues.bilingue {
                    Outil(symbole: "character.bubble", texte: e.langue.code.uppercased(), aide: T("Changer la langue du call")) { e.basculerLangue() }
                }
                Outil(symbole: "textformat.size.smaller", aide: T("Texte plus petit")) { e.taille = max(18, e.taille - 2) }
                Outil(symbole: "textformat.size.larger", aide: T("Texte plus grand")) { e.taille = min(48, e.taille + 2) }
                if !e.traductionPrete, Langues.bilingue {
                    Outil(symbole: "translate", aide: T("Installer la traduction en direct")) { e.demanderTraduction = true }
                }
            }
            if e.ecoute {
                if let q = e.quota { JaugeQuota(c: q) }
                if e.essaiActif { Outil(symbole: "flag.fill", texte: e.ile == .direct ? T("Ça va pas") : nil, aide: T("Me signaler un problème pendant l'essai"), teinte: .yellow) { e.signaler() } }
                if !e.ia { Outil(symbole: "sparkles", texte: T("Activer l'IA"), aide: T("Sans l'IA, l'app ne propose presque rien"), plein: .blue) { e.demanderIA() } }
                Outil(symbole: "stop.fill", texte: T("Fin du call"), aide: T("Terminer et faire le compte rendu")) { e.finDuCall() }
            }
            Outil(symbole: "lifepreserver", texte: T("Je bloque"), aide: T("Phrases de secours, et l'IA te dit quoi répondre"), plein: .red) { e.secours() }
        }
    }
}

/// Le quota de l'abonnement à l'IA : la fenêtre de 5 heures, qui coupe L'IA à 100 %.
/// Bleu tant qu'il reste de la marge, jaune à 70 %, rouge à 90 %. Pas d'animation.
struct JaugeQuota: View {
    let c: Conso
    var body: some View {
        let fini = (c.finCinqHeures ?? .distantFuture) < Date()
        let v = fini ? 0 : min(1, max(0, c.cinqHeures ?? 0))
        let teinte: Color = c.statut == "rejected" || v >= 0.9 ? .red : v >= 0.7 ? .yellow : .blue
        let h = c.finCinqHeures.map { $0.formatted(date: .omitted, time: .shortened) } ?? "?"
        HStack(spacing: 6) {
            Text(T("Quota")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.15))
                Capsule().fill(teinte).frame(width: max(3, 56 * v))
            }
            .frame(width: 56, height: 6)
            Text(fini ? T("rechargé") : "\(Int((v * 100).rounded())) %").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(teinte == .blue ? .secondary : teinte)
        }
        .fixedSize()
        .help(T("Fenêtre de 5 heures de ton abonnement à l'IA, partagée avec tes autres usages. Rechargée à %@. Semaine : %@ %%.", h, "\(Int(((c.semaine ?? 0) * 100).rounded()))"))
    }
}

/// Fenêtre système pour télécharger la traduction d'Apple, une seule fois.
struct VueTraduction: View {
    let fini: () -> Void
    @State private var configuration: TranslationSession.Configuration? = TranslationSession.Configuration(
        source: Traducteur.source, target: Traducteur.cible)
    @State private var texte = T("Préparation de la traduction en direct.")

    var body: some View {
        Text(texte)
            .font(.system(size: 14, weight: .medium))
            .padding(24)
            .frame(width: 360)
            .translationTask(configuration) { session in
                do {
                    try await session.prepareTranslation()
                    texte = T("Traduction installée.")
                    fini()
                } catch {
                    texte = T("Installe tes deux langues dans Réglages Système, Général, Langue et région, Langues de traduction.")
                }
            }
    }
}
