"""L'état du Souffleur pendant un call, sans interface : la fenêtre (app.py) ne fait qu'afficher ce qui est ici.

Même logique que la version Mac : réponses numérotées (trois au plus), hints gardés jusqu'à la fin,
phrases sans question mises en réserve, session de l'IA relevée quand elle devient lourde.
Toutes les méthodes s'appellent depuis le fil de l'interface ; les fils d'écoute et de l'IA passent par `boite`.
"""
from __future__ import annotations

import queue
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path

from . import arbre as A
from . import lien_ia as L
from . import profil as P
from . import rapport as R
from . import texte as X
from .moteur import Moteur
from .prompteur import chiffres_inconnus, en_lettres, lignes, nombres

SEUIL_RELEVE = 110_000


@dataclass
class Reponse:
    sujet: str
    texte: str
    fini: bool = True
    noeud: str | None = None
    accroche: str = ""
    lue: bool = False
    id: str = field(default_factory=lambda: uuid.uuid4().hex)


@dataclass
class Hint:
    sujet: str
    texte: str
    id: str = field(default_factory=lambda: uuid.uuid4().hex)

    @property
    def question(self) -> bool:
        return self.sujet.startswith("Question")


class Etat:
    def __init__(self):
        d = P.dossier()
        self.dossier_packs = d / "arbre"
        self.missions = sorted((d / "missions").glob("*.md")) if (d / "missions").exists() else []
        self.mission: Path | None = None
        self.langue = P.ETRANGERE
        self.boite: queue.Queue = queue.Queue()
        self.definitions = A.Definitions(self.dossier_packs / "definitions.txt")
        self.prononciation = A.Prononciation(self.dossier_packs / "prononciation.txt")
        self.recharger()
        # Ce que la fenêtre affiche
        self.ecoute = False
        self.ia = False
        self.ia_reflechit = False
        self.entendu = ""
        self.orateur: str | None = None
        self.presents: list[str] = []
        self.reponses: list[Reponse] = []
        self.active: str | None = None
        self.hints: list[Hint] = []
        self.propositions: list[L.Noeud] = []
        self.alerte_stop: str | None = None
        self.conseil: str | None = None
        self.conseil_piege = False
        self.message: str | None = None
        self.mots_entendus: list[tuple[str, str]] = []
        self.chiffres_douteux: list[str] = []
        self.quota: L.Conso | None = None
        self.rapport: str | None = None
        self.rapport_fichier: Path | None = None
        self.debut_ecoute = 0.0
        self.version = 0
        # Interne
        self.lien: L.LienIA | None = None
        self.journal = R.Journal()
        self.connus: set[str] = set()
        self.eux = self.moi = ""
        self.reserve = ""
        self.debut_reserve = time.time()
        self.deja_traite = ""
        self.derniere_reponse = 0.0
        self.debut_phrase = 0.0
        self.phrase_neuve = True
        self.dernier_envoi = 0.0
        self.dernier_envoi_moi = 0.0
        self.derniere_voix_moi = 0.0
        self.dernier_affichage = 0.0
        self.derniere_question: tuple[str, float] | None = None
        self.carte_flux: str | None = None
        self.presents_envoyes = ""
        self.sous_titres_recents: list[tuple[str, str]] = []
        self.relances = 0
        self.derniere_releve = 0.0
        self.horloges: dict[str, float] = {}

    # MARK: Packs

    def recharger(self):
        self.arbre = A.charger([self.dossier_packs], [self.mission] if self.mission else [])
        self.moteur = Moteur(self.arbre)

    def choisir_mission(self, m: Path | None):
        self.mission = m
        self.recharger()
        self.changer()

    def changer(self):
        self.version += 1

    def noeud(self, nid: str | None) -> A.Noeud | None:
        return self.arbre.noeuds.get(nid) if nid else None

    def texte_noeud(self, n: A.Noeud, lang: str | None = None) -> str:
        return self.arbre.texte(n.reponse(lang or self.langue))

    def lignes(self, texte: str) -> list[str]:
        lg = X.langue_de(texte, self.langue)
        return lignes(en_lettres(texte, lg), lg, maxi=9)

    def chercher(self, q: str) -> list[A.Noeud]:
        return [self.arbre.noeuds[r.id] for r in self.moteur.chercher(q, saisie=True, limite=7)]

    def basculer_langue(self):
        if P.bilingue():
            self.langue = P.autre(self.langue)
            self.changer()

    # MARK: Réponses

    def ajouter_reponse(self, r: Reponse) -> str:
        self.reponses.append(r)
        if len(self.reponses) > 3:
            for i, x in enumerate(self.reponses):
                if x.id != self.active:
                    del self.reponses[i]
                    break
        self.propositions = []
        if self.je_me_tais() and (time.time() - self.dernier_affichage > 4 or self.active is None):
            self.activer(r.id)
        self.changer()
        return r.id

    def activer(self, rid: str):
        r = next((x for x in self.reponses if x.id == rid), None)
        if not r:
            return
        self.active = rid
        r.lue = True
        self.dernier_affichage = time.time()
        self.chiffres_douteux = chiffres_inconnus(r.texte, self.connus) if r.noeud is None and r.fini else []
        if r.noeud:
            self.journal.vus.append(r.noeud)
        self.changer()

    def fermer_reponse(self, rid: str):
        i = next((k for k, x in enumerate(self.reponses) if x.id == rid), None)
        if i is None:
            return
        del self.reponses[i]
        if rid == self.active:
            self.active = None
            if self.reponses:
                self.activer(self.reponses[min(i, len(self.reponses) - 1)].id)
        self.changer()

    def reponse_active(self) -> Reponse | None:
        return next((x for x in self.reponses if x.id == self.active), None)

    def ouvrir(self, nid: str, par_ia: bool = False, accroche: str = ""):
        n = self.noeud(nid)
        if not n:
            return
        if not par_ia and self.derniere_question and self.ecoute and time.time() - self.derniere_question[1] < 25:
            R.retenir(self.derniere_question[0], nid)
            self.derniere_question = None
        existante = next((x for x in self.reponses if x.noeud == nid), None)
        if existante:
            self.activer(existante.id)
            return
        rid = self.ajouter_reponse(Reponse(sujet=n.q.get(self.langue, nid), texte=self.texte_noeud(n), noeud=nid, accroche=accroche))
        if not par_ia:
            self.activer(rid)

    def prendre_hint(self, h: Hint):
        r = next((x for x in self.reponses if x.sujet == h.sujet), None)
        self.activer(r.id if r else self.ajouter_reponse(Reponse(sujet=h.sujet, texte=h.texte)))

    def fermer_hint(self, h: Hint):
        self.hints = [x for x in self.hints if x.id != h.id]
        self.changer()

    def je_me_tais(self) -> bool:
        return time.time() - self.derniere_voix_moi > 1.5

    def surveiller_lecture(self):
        """La réponse suivante arrive toute seule quand tu as fini la précédente. Appelé chaque demi-seconde."""
        if not self.ecoute or not self.je_me_tais():
            return
        r = next((x for x in self.reponses if not x.lue), None)
        if r and (self.derniere_voix_moi > self.dernier_affichage + 0.4 or time.time() - self.dernier_affichage > 12):
            self.activer(r.id)

    def alerter(self, t: str):
        self.alerte_stop = t
        self.horloges["stop"] = time.time() + 8
        self.changer()

    def dire_message(self, t: str):
        self.message = t
        self.horloges["message"] = time.time() + 8
        self.changer()

    def tic(self):
        """Efface ce qui a fait son temps. Appelé par la fenêtre."""
        now = time.time()
        for cle, attr in (("stop", "alerte_stop"), ("message", "message"), ("conseil", "conseil"), ("mots", "mots_entendus"), ("propositions", "propositions")):
            if cle in self.horloges and now > self.horloges[cle]:
                del self.horloges[cle]
                setattr(self, attr, [] if attr in ("mots_entendus", "propositions") else None)
                self.changer()
        self.surveiller_lecture()

    def secours(self):
        if self.ia:
            self.eux = self.entendu
            self.envoyer_tour(action=f"{P.profil().appel} is stuck. Give a short, safe answer to say right now, or a sentence to buy time. "
                                     "If nobody has asked a question, give instead, in a DIRE whose subject is Question, the next useful "
                                     "question to ask, preferably from the questions to ask in the BASE.")

    # MARK: Écoute

    def recevoir_segment(self, canal: str, texte: str, final: bool, lg: str | None = None):
        if canal == "moi":
            if X.echo(texte, self.entendu):
                return
            if time.time() - self.derniere_voix_moi > 2.5:
                self.horloges["parole"] = time.time()
                self.horloges["long"] = 0
            self.derniere_voix_moi = time.time()
            if time.time() - self.horloges.get("parole", time.time()) > 50 and not self.horloges.get("long"):
                self.horloges["long"] = 1
                self.alerter(P.T("Conclus, ça fait 50 secondes"))
            if final:
                self.moi += " " + texte
                self.journal.prises.append(R.Prise(time.time(), "moi", texte))
                if self.ia and len(self.moi.split()) >= 12 and time.time() - self.dernier_envoi_moi > 20:
                    self.dernier_envoi_moi = time.time()
                    self.envoyer_tour(sur_moi=True)
            return
        self.entendu = texte
        self.definir(texte)
        if self.phrase_neuve:
            self.phrase_neuve = False
            self.debut_phrase = time.time()
        if final:
            self.journal.prises.append(R.Prise(time.time(), "eux", texte, self.orateur))
            self.traiter_eux(texte)
            self.deja_traite = ""
            self.phrase_neuve = True
        else:
            self.anticiper(texte)
        self.changer()

    def reponse_pour_phrase(self) -> bool:
        return self.derniere_reponse > self.debut_phrase

    def anticiper(self, t: str):
        if (self.ia and self.lien and t != self.deja_traite and len(t.split()) >= 7 and X.question(t) and X.utile(t)
                and not self.reponse_pour_phrase() and time.time() - self.dernier_envoi > 3):
            self.deja_traite = t
            self.eux = self.vider_reserve() + t
            self.envoyer_tour(en_cours=True)

    def traiter_eux(self, texte: str):
        suite = texte[len(self.deja_traite):] if self.deja_traite and texte.startswith(self.deja_traite) else texte
        self.derniere_question = (texte, time.time())
        self.analyser(texte)
        nouveau = X.utile(suite) if self.reponse_pour_phrase() else X.utile(texte)
        self.deja_traite = texte
        if not (self.ia and nouveau):
            return
        if not X.appel(texte):
            if not self.reserve:
                self.debut_reserve = time.time()
            self.reserve += " " + texte
            if len(X.mots(self.reserve)) < 70 and time.time() - self.debut_reserve < 60:
                return
            self.eux = self.vider_reserve()
        else:
            self.eux = self.vider_reserve() + texte
        self.envoyer_tour()

    def vider_reserve(self) -> str:
        r = " ".join(self.reserve.split()[-120:])
        self.reserve = ""
        self.debut_reserve = time.time()
        return r + " " if r else ""

    def definir(self, texte: str):
        for mot, sens in self.definitions.dans(texte):
            if time.time() - self.horloges.get("def:" + mot, 0) < 180:
                continue
            self.horloges["def:" + mot] = time.time()
            self.mots_entendus = ([(mot, sens)] + self.mots_entendus)[:2]
            self.horloges["mots"] = time.time() + 25

    def analyser(self, phrase: str):
        """Sans IA, l'app propose trois réponses et tu choisis : elle n'ouvre rien seule."""
        if len(phrase.split()) < 2:
            return
        res = [r for i, r in enumerate(self.moteur.chercher(phrase, limite=3)) if r.score >= (0.45 if i == 0 else 0.6)]
        if not self.ia and res:
            self.propositions = [self.arbre.noeuds[r.id] for r in res]
            self.horloges["propositions"] = time.time() + 25
        if not res and "?" in phrase:
            self.journal.sans_reponse.append(phrase)

    def recevoir_teams(self, l: dict):
        noms = list(self.presents)
        from .teams import cest_moi
        for n in l["noms"] + [s[0] for s in l["sous_titres"]]:
            if not cest_moi(n) and n not in noms:
                noms.append(n)
        self.presents = noms
        for nom, t in l["sous_titres"][-3:]:
            if not cest_moi(nom):
                self.orateur = nom
                if not self.sous_titres_recents or self.sous_titres_recents[-1] != (nom, t):
                    self.sous_titres_recents.append((nom, t))
        self.changer()

    # MARK: IA

    def activer_ia(self):
        self.relances = 0
        if self.lancer_lien():
            self.ia = True
        self.changer()

    def couper_ia(self):
        self.ia = False
        if self.lien:
            self.lien.arreter()
        self.lien = None
        self.changer()

    def lancer_lien(self, premier: str = "The call is about to start. Answer RIEN.") -> bool:
        b = A.base(P.dossier() / "verbatims", self.mission.stem if self.mission else None)
        self.connus = nombres(b)
        l = L.LienIA(L.systeme(b, self.arbre.participants), lambda t, v=None: self.boite.put(("ia", t, v)))
        try:
            l.demarrer(premier)
        except (OSError, RuntimeError):
            self.dire_message(P.T("IA indisponible, le script continue sans elle."))
            return False
        self.lien = l
        return True

    def envoyer_tour(self, action: str | None = None, en_cours: bool = False, sur_moi: bool = False):
        if not self.lien:
            return
        source = self.eux or self.entendu
        cands = [] if sur_moi else [self.arbre.noeuds[r.id] for r in self.moteur.chercher(source, limite=3)]
        cands = [n for n in cands if (self.arbre.branche(n.branche) or A.Branche("", {})).ia]
        ouvertes = "\n".join(f"{i + 1}) {r.sujet} : {' '.join(r.texte.split()[:15])}" for i, r in enumerate(self.reponses))
        if self.hints:
            ouvertes += "\nHints already given: " + ", ".join(h.sujet for h in self.hints)
        presents = ", ".join(self.presents)
        changes = presents if presents != self.presents_envoyes else ""
        self.presents_envoyes = presents
        titres = "\n".join(f"{n}: {t}" for n, t in self.sous_titres_recents[-3:])
        self.sous_titres_recents = []
        msg = L.tour(eux=self.eux.strip(), moi=self.moi.strip(), ecran=ouvertes, candidats=cands, langue=self.langue,
                     action=action, qui=self.orateur, sous_titres=titres, presents=changes, en_cours=en_cours)
        self.connus |= nombres(msg)
        if not sur_moi:
            self.dernier_envoi = time.time()
            self.ia_reflechit = True
        self.lien.envoyer(msg)
        self.eux = self.moi = ""
        self.changer()

    def relever(self):
        if not self.ia or not self.lien or time.time() - self.derniere_releve < 30:
            return
        self.derniere_releve = time.time()
        fin = "\n".join(f"{P.profil().appel if p.canal == 'moi' else (p.qui or 'Others')}: {' '.join(p.texte.split()[:40])}"
                        for p in self.journal.prises[-14:])
        hints = ", ".join(h.sujet for h in self.hints)
        c = self.lien.conso
        self.lien.arreter()
        self.lien = None
        premier = ("The call goes on; the previous session was too long. End of what was said:\n" + fin + "\n"
                   + (f"Hints already given: {hints}\n" if hints else "") + "Answer RIEN.")
        if self.lancer_lien(premier):
            c.contexte = 0
            self.lien.conso = c

    def recevoir_ia(self, t: str, v):
        if t == "conso":
            if v.contexte > SEUIL_RELEVE and not self.ia_reflechit:
                self.relever()
            if self.journal.quota_debut is None:
                self.journal.quota_debut = v.cinq_heures
            self.journal.conso = v
            self.quota = v
            cinq = v.cinq_heures or 0
            if (v.statut != "allowed" or cinq >= 0.9) and not self.horloges.get("quota"):
                self.horloges["quota"] = 1
                self.dire_message(P.T("Quota de l'IA épuisé jusqu'à %@.", "?") if v.statut == "rejected" else P.T("Quota de l'IA à %@ %%, rechargé à %@.", int(cinq * 100), "?"))
        elif t == "rien":
            self.ia_reflechit = False
        elif t == "afficher":
            self.ia_reflechit = False
            parts = v.split("|")
            nid = parts[0].strip(" []")
            if nid in self.arbre.noeuds:
                self.derniere_reponse = time.time()
                self.ouvrir(nid, par_ia=True, accroche=" ".join(parts[1:]).strip())
        elif t in ("dire", "dire_partiel"):
            self.ia_reflechit = False
            fini = t == "dire"
            m = L.decouper(v)
            if not fini and not m:
                return
            sujet = m[0] if m else " ".join(v.split()[:3])
            texte = m[1] if m else v
            acc = ""
            if "|" in texte:
                acc, texte = (x.strip() for x in texte.split("|", 1))
            if not texte:
                return
            self.derniere_reponse = time.time()
            r = next((x for x in self.reponses if x.id == self.carte_flux), None)
            if r:
                r.texte, r.fini, r.accroche = texte, fini, acc
            else:
                self.carte_flux = self.ajouter_reponse(Reponse(sujet=sujet, texte=texte, fini=fini, accroche=acc))
            if fini:
                if self.carte_flux == self.active:
                    self.chiffres_douteux = chiffres_inconnus(texte, self.connus)
                self.carte_flux = None
        elif t == "pret":
            self.ia_reflechit = False
            self.derniere_reponse = time.time()
            m = L.decouper(v)
            sujet = m[0] if m else P.T("À dire")
            self.hints = [h for h in self.hints if P.plier(h.sujet) != P.plier(sujet)] + [Hint(sujet, m[1] if m else v)]
        elif t == "stop":
            self.alerter(v)
        elif t in ("conseil", "evite"):
            self.conseil, self.conseil_piege = v, t == "evite"
            self.horloges["conseil"] = time.time() + 12
        elif t == "silence":
            self.dire_message(P.T("L'IA met du temps à répondre."))
        elif t == "indisponible":
            self.ia_reflechit = False
            self.couper_ia()
            self.dire_message(P.T("L'IA ne répond plus, quota ou réseau. Sous-titres et propositions locales restent actifs."))
        elif t == "ferme":
            self.ia_reflechit = False
            self.lien = None
            if self.ia:
                if self.relances < 2:
                    self.relances += 1
                    self.lancer_lien()
                    self.dire_message(P.T("IA relancée."))
                else:
                    self.ia = False
                    self.dire_message(P.T("IA coupée. Le script local reste actif."))
        self.changer()

    def ajuster(self, action: str):
        if self.lien:
            self.envoyer_tour(action=action)

    # MARK: Début et fin

    def debut_call(self):
        self.journal = R.Journal()
        self.ecoute = True
        self.debut_ecoute = time.time()
        self.changer()

    def fin_du_call(self):
        """Arrête tout, puis écrit le compte rendu, avec l'IA si elle était active."""
        self.ecoute = False
        j = self.journal
        j.hints = [f"{h.sujet} : {h.texte}" for h in self.hints]
        j.participants = list(self.presents)
        self.reponses, self.hints, self.active, self.propositions = [], [], None, []
        self.journal = R.Journal()
        avec_ia = self.ia and bool(j.prises)
        self.couper_ia()
        dossier = R.dossier_rapports(self.mission)
        nom = R.nom_rapport(j.debut)
        local = R.rapport_local(j, self.arbre)
        if not avec_ia:
            self.rapport_fichier = R.enregistrer(local, dossier, nom)
            self.rapport = local
            self.changer()
            return
        self.rapport = P.T("Compte rendu en cours.")
        self.changer()

        def fini(texte):
            t = texte or local
            if texte and (j.hints or j.section_conso()):
                annexe = ("## " + P.T("Annexe, suggestions du Souffleur") + "\n\n" + "\n".join(f"- {h}" for h in j.hints) + "\n\n" if j.hints else "") + j.section_conso()
                t = t.replace("=== NOEUDS ===", annexe + "=== NOEUDS ===", 1) if "=== NOEUDS ===" in t else t + "\n\n" + annexe
            self.boite.put(("rapport_fini", t, (dossier, nom)))

        R.rediger(j, R.contexte_rapport(self.mission, self.arbre.participants),
                  lambda partiel: self.boite.put(("rapport_partiel", partiel, None)), fini)

    def pomper(self):
        """Traite ce que les fils d'écoute, de Teams et de l'IA ont déposé. Appelé par la fenêtre."""
        while True:
            try:
                genre, a, b = self.boite.get_nowait()
            except queue.Empty:
                break
            if genre == "ia":
                self.recevoir_ia(a, b)
            elif genre == "segment":
                self.recevoir_segment(*a)
            elif genre == "teams":
                self.recevoir_teams(a)
            elif genre == "rapport_partiel":
                self.rapport = a
                self.changer()
            elif genre == "rapport_fini":
                self.rapport_fichier = R.enregistrer(a, *b)
                self.rapport = a.split("=== NOEUDS ===")[0]
                self.changer()
            elif genre == "message":
                self.dire_message(a)
        self.tic()
