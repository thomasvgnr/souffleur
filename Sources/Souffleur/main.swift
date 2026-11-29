import AppKit
import Carbon.HIToolbox
import Combine
import ServiceManagement
import SouffleurCore
import SwiftUI

/// Le premier clic doit agir tout de suite, même quand l'app de visio est au premier plan.
final class Hote<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Porte la vue de l'île à taille fixe, collée en haut et centrée. La fenêtre peut grandir ou rétrécir
/// autour sans que SwiftUI refasse la mise en page : l'île ne décroche jamais du haut de l'écran.
final class Ancre: NSView {
    var taille = CGSize(width: 1200, height: 900) { didSet { placer() } }
    override func resizeSubviews(withOldSize _: NSSize) { placer() }
    func placer() {
        for v in subviews {
            v.frame = NSRect(x: (bounds.midX - taille.width / 2).rounded(), y: bounds.maxY - taille.height, width: taille.width, height: taille.height)
        }
    }
}

final class Panneau: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // La fenêtre doit pouvoir monter jusqu'au bord de l'écran, sur la barre des menus.
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { r }
}

@MainActor
final class Delegue: NSObject, NSApplicationDelegate {
    var panneau: Panneau!
    var etat: Etat!
    var item: NSStatusItem!
    static weak var courant: Delegue?
    var refs: [EventHotKeyRef?] = []
    var derniereTaille: CGSize?
    var abonnements = Set<AnyCancellable>()
    var fenetreLangues: NSWindow?
    var reduction: DispatchWorkItem?
    let ancre = Ancre()

    func applicationDidFinishLaunching(_ n: Notification) {
        Delegue.courant = self
        // Au premier lancement, le dossier de contenu naît du modèle livré dans l'app. Rien n'est écrasé ensuite.
        if !FileManager.default.fileExists(atPath: Dossier.racine.appendingPathComponent("profil.txt").path),
           let modele = Bundle.main.resourceURL?.appendingPathComponent("modele") {
            Dossier.initialiser(depuis: modele)
        }
        etat = Etat()
        let ecran = ecranIle()
        etat.encoche = Delegue.tailleEncoche(ecran)
        panneau = Panneau(contentRect: NSRect(x: ecran.frame.midX - 200, y: ecran.frame.maxY - 80, width: 400, height: 80),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panneau.backgroundColor = .clear
        panneau.isOpaque = false
        panneau.hasShadow = false
        panneau.level = .statusBar
        panneau.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panneau.hidesOnDeactivate = false
        panneau.isReleasedWhenClosed = false
        // Le clavier reste à l'app de visio, sauf quand un champ de saisie en a besoin.
        panneau.becomesKeyOnlyIfNeeded = true
        let vue = Hote(rootView: Ile(e: etat))
        vue.sizingOptions = []
        ancre.addSubview(vue)
        ancre.taille = ecran.frame.size
        panneau.contentView = ancre
        etat.surTaille = { [weak self] t in self?.ajuster(t) }
        panneau.orderFrontRegardless()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.etat.encoche = Delegue.tailleEncoche(self.ecranIle())
                self.ancre.taille = self.ecranIle().frame.size
                if let t = self.derniereTaille { self.ajuster(t) }
            }
        }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "S"
        let menu = NSMenu()
        menu.addItem(withTitle: T("Afficher ou masquer"), action: #selector(basculer), keyEquivalent: "").target = self
        let auto = menu.addItem(withTitle: T("Ouvrir à l'allumage du Mac"), action: #selector(basculerDemarrage(_:)), keyEquivalent: "")
        auto.target = self
        auto.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.addItem(withTitle: T("Quitter Souffleur"), action: #selector(quitter), keyEquivalent: "").target = self
        item.menu = menu

        NotificationCenter.default.addObserver(forName: .montrerPanneau, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.panneau.orderFrontRegardless() }
        }
        etat.$demanderTraduction.filter { $0 }.sink { [weak self] _ in self?.fenetreTraduction() }.store(in: &abonnements)
        raccourcis()
    }

    private func fenetreTraduction() {
        etat.demanderTraduction = false
        let f = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 90), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        f.title = T("Traduction")
        f.isReleasedWhenClosed = false
        f.contentView = NSHostingView(rootView: VueTraduction { [weak self] in
            self?.etat.traductionPrete = true
        })
        f.center()
        f.level = .floating
        NSApp.activate()
        f.makeKeyAndOrderFront(nil)
        fenetreLangues = f
    }

    /// L'écran qui a une encoche, sinon l'écran principal.
    func ecranIle() -> NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    static func tailleEncoche(_ s: NSScreen) -> CGSize {
        guard s.safeAreaInsets.top > 0, let g = s.auxiliaryTopLeftArea, let d = s.auxiliaryTopRightArea else {
            return CGSize(width: 150, height: 30)
        }
        return CGSize(width: s.frame.width - g.width - d.width, height: s.safeAreaInsets.top)
    }

    /// La fenêtre grandit tout de suite et rétrécit après l'animation. Autour de l'île, les clics passent.
    func ajuster(_ taille: CGSize) {
        derniereTaille = taille
        let marge = 26.0
        let ecran = ecranIle()
        let l = taille.width + 2 * marge, h = taille.height + marge
        let cadre = NSRect(x: ecran.frame.midX - l / 2, y: ecran.frame.maxY - h, width: l, height: h)
        reduction?.cancel()
        if l >= panneau.frame.width, h >= panneau.frame.height {
            panneau.setFrame(cadre, display: true)
            return
        }
        let union = NSRect(x: ecran.frame.midX - max(l, panneau.frame.width) / 2,
                           y: ecran.frame.maxY - max(h, panneau.frame.height),
                           width: max(l, panneau.frame.width), height: max(h, panneau.frame.height))
        panneau.setFrame(union, display: true)
        let travail = DispatchWorkItem { [weak self] in self?.panneau.setFrame(cadre, display: true) }
        reduction = travail
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: travail)
    }

    @objc func basculer() {
        if panneau.isVisible { panneau.orderOut(nil) } else { panneau.orderFrontRegardless() }
    }

    @objc func basculerDemarrage(_ item: NSMenuItem) {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
            item.state = SMAppService.mainApp.status == .enabled ? .on : .off
        } catch {
            etat.message = T("Réglage impossible. Ajoute Souffleur dans Réglages Système, Ouverture.")
        }
    }

    @objc func quitter() {
        etat.arreterEcoute()
        etat.couperIA()
        NSApp.terminate(nil)
    }

    private func raccourcis() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, ev, _ in
            var id = EventHotKeyID()
            GetEventParameter(ev, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let n = id.id
            DispatchQueue.main.async { MainActor.assumeIsolated { Delegue.courant?.touche(n) } }
            return noErr
        }, 1, &spec, nil, nil)
        let cles: [(UInt32, Int)] = [
            (1, kVK_Space), (2, kVK_DownArrow), (3, kVK_UpArrow), (4, kVK_LeftArrow),
            (5, kVK_ANSI_B), (6, kVK_ANSI_F), (7, kVK_ANSI_L), (8, kVK_ANSI_E), (9, kVK_ANSI_C),
            (10, kVK_ANSI_X), (15, kVK_ANSI_W), (16, kVK_ANSI_R),
            (11, kVK_ANSI_1), (12, kVK_ANSI_2), (13, kVK_ANSI_3), (14, kVK_ANSI_4),
        ]
        for (id, code) in cles {
            var ref: EventHotKeyRef?
            let hid = EventHotKeyID(signature: OSType(0x534F5546), id: id)
            RegisterEventHotKey(UInt32(code), UInt32(optionKey), hid, GetApplicationEventTarget(), 0, &ref)
            refs.append(ref)
        }
    }

    func touche(_ n: UInt32) {
        switch n {
        case 1:
            panneau.orderFrontRegardless()
            etat.basculerIle()
        case 2: etat.ligneSuivante()
        case 3: etat.lignePrecedente()
        case 4: etat.retour()
        case 5: panneau.orderFrontRegardless(); etat.secours()
        case 6:
            panneau.orderFrontRegardless()
            etat.ouvrirMenu()
            panneau.makeKey()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
                self?.panneau.makeKey()
                self?.etat.focusRecherche += 1
            }
        case 7: etat.basculerLangue()
        case 8: etat.basculerEcoute()
        case 9:
            panneau.orderFrontRegardless()
            etat.demanderIA()
            if etat.ile == .repos { etat.ile = .direct }
        case 10:
            panneau.orderFrontRegardless()
            etat.signaler()
            panneau.makeKey()
        case 15: etat.fermerActive()
        case 16: etat.reperes.toggle()
        case 11...14: etat.choisir(Int(n) - 11)
        default: break
        }
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegue = Delegue()
    app.delegate = delegue
    withExtendedLifetime(delegue) { app.run() }
}
