"""La fenêtre du Souffleur sous Windows : un bandeau noir collé en haut de l'écran, au-dessus de Teams.

Tout se fait à la souris. Le bandeau se déplace en le tirant par sa barre du haut.
Lancement : python -m souffleur (depuis le dossier windows).
"""
from __future__ import annotations

import os
import subprocess
import sys
import threading
import time
import tkinter as tk
from tkinter import font as tkfont

from . import profil as P
from .etat import Etat
from .profil import T
from .teams import court

NOIR, CARTE, BLANC, GRIS, PALE = "#000000", "#1d1d1f", "#ffffff", "#9a9a9f", "#c7e0ff"
BLEU, ROUGE, JAUNE, VERT, BLEU_HINT = "#0a84ff", "#ff453a", "#ffd60a", "#30d158", "#1a4d8c"
LARGEUR = 860


class Fenetre:
    def __init__(self):
        if not (P.dossier() / "profil.txt").exists():
            P.initialiser()
        self.e = Etat()
        self.root = tk.Tk()
        self.root.title("Souffleur")
        self.root.overrideredirect(True)
        self.root.attributes("-topmost", True)
        self.root.configure(bg=NOIR)
        try:
            self.root.attributes("-alpha", 0.97)
        except tk.TclError:
            pass
        x = (self.root.winfo_screenwidth() - LARGEUR) // 2
        self.root.geometry(f"{LARGEUR}x10+{x}+0")
        self.taille = 24
        self.vue = 0
        self.reduit = False
        self.tous_hints = False
        self.confirmer_ia = False
        self.plus = False
        self.capture = self.transcripteur = self.teams = None
        self._signatures: dict[str, object] = {}
        self._construire()
        self.root.after(60, self._boucle)

    # MARK: Construction

    def _f(self, taille, gras=False, italique=False):
        return tkfont.Font(family="Segoe UI" if sys.platform == "win32" else "Helvetica", size=taille,
                           weight="bold" if gras else "normal", slant="italic" if italique else "roman")

    def _bouton(self, parent, texte, action, fond=CARTE, couleur=BLANC):
        b = tk.Label(parent, text=texte, bg=fond, fg=couleur, font=self._f(10, True), padx=10, pady=5, cursor="hand2")
        b.bind("<Button-1>", lambda _e: action())
        return b

    def _construire(self):
        r = self.root
        self.cadre = tk.Frame(r, bg=NOIR, padx=14, pady=8)
        self.cadre.pack(fill="both", expand=True)
        # Barre du haut : on la tire pour déplacer le bandeau.
        self.haut = tk.Frame(self.cadre, bg=NOIR)
        self.haut.pack(fill="x")
        self.etat_ecoute = tk.Label(self.haut, text="Souffleur", bg=NOIR, fg=GRIS, font=self._f(10, True))
        self.etat_ecoute.pack(side="left")
        self.quota = tk.Label(self.haut, text="", bg=NOIR, fg=GRIS, font=self._f(9))
        self.quota.pack(side="right")
        self.boutons_haut = tk.Frame(self.haut, bg=NOIR)
        self.boutons_haut.pack(side="right", padx=8)
        for w in (self.haut, self.etat_ecoute):
            w.bind("<ButtonPress-1>", self._prendre)
            w.bind("<B1-Motion>", self._tirer)
        self.corps = tk.Frame(self.cadre, bg=NOIR)
        self.corps.pack(fill="both", expand=True)
        self.bandeaux = tk.Frame(self.corps, bg=NOIR)
        self.bandeaux.pack(fill="x", pady=(6, 0))
        self.sous_titres = tk.Frame(self.corps, bg=NOIR)
        self.sous_titres.pack(fill="x")
        self.orateur = tk.Label(self.sous_titres, text="", bg=NOIR, fg=VERT, font=self._f(10, True))
        self.orateur.pack()
        self.entendu = tk.Label(self.sous_titres, text="", bg=NOIR, fg=BLANC, font=self._f(15, True), wraplength=LARGEUR - 40)
        self.entendu.pack()
        self.mots = tk.Label(self.corps, text="", bg=NOIR, fg="#64d2ff", font=self._f(10), anchor="w", justify="left", wraplength=LARGEUR - 40)
        self.mots.pack(fill="x")
        self.onglets = tk.Frame(self.corps, bg=NOIR)
        self.onglets.pack(fill="x", pady=(6, 0))
        self.prompteur = tk.Text(self.corps, bg=NOIR, fg=BLANC, height=6, wrap="word", bd=0, highlightthickness=0,
                                 padx=4, pady=4, cursor="arrow", font=self._f(self.taille))
        self.prompteur.tag_configure("pair", foreground=BLANC)
        self.prompteur.tag_configure("impair", foreground=PALE)
        self.prompteur.tag_configure("acc", foreground=GRIS, font=self._f(int(self.taille * 0.72), italique=True))
        self.prompteur.tag_configure("fin", foreground=GRIS, font=self._f(11, True))
        self.prompteur.tag_configure("note", foreground=JAUNE, font=self._f(int(self.taille * 0.75)))
        self.pied = tk.Label(self.corps, text="", bg=NOIR, fg=GRIS, font=self._f(10), justify="center", wraplength=LARGEUR - 40)
        self.listes = tk.Frame(self.corps, bg=NOIR)
        self.listes.pack(fill="x")
        self.hints = tk.Frame(self.corps, bg=NOIR)
        self.hints.pack(fill="x", pady=(4, 0))
        self.rapport = tk.Text(self.corps, bg=NOIR, fg=BLANC, height=16, wrap="word", bd=0, highlightthickness=0, font=self._f(10))
        self.outils = tk.Frame(self.cadre, bg=NOIR)
        self.outils.pack(fill="x", pady=(8, 0))
        self.recherche = tk.Entry(self.outils, bg=CARTE, fg=BLANC, insertbackground=BLANC, bd=0, font=self._f(11), width=30)
        self.recherche.bind("<KeyRelease>", lambda _e: self._signer("listes", None))
        self.recherche.bind("<Escape>", lambda _e: (self.recherche.delete(0, "end"), self._signer("listes", None)))

    def _prendre(self, ev):
        self._dx, self._dy = ev.x_root - self.root.winfo_x(), ev.y_root - self.root.winfo_y()

    def _tirer(self, ev):
        self.root.geometry(f"+{ev.x_root - self._dx}+{ev.y_root - self._dy}")

    def _vider(self, cadre):
        for w in cadre.winfo_children():
            w.destroy()

    def _signer(self, cle, sig) -> bool:
        """Vrai si le contenu a changé depuis le dernier affichage : rien ne bouge sous tes yeux sans raison."""
        if self._signatures.get(cle) == sig and sig is not None:
            return False
        self._signatures[cle] = sig
        return True

    # MARK: Boucle

    def _boucle(self):
        self.e.pomper()
        if self.e.version != self.vue:
            self.vue = self.e.version
            self._afficher()
        elif self.e.ecoute:
            self._entete()
        self.root.after(80, self._boucle)

    def _afficher(self):
        e = self.e
        self._entete()
        self._bandeaux()
        if self.reduit:
            for w in (self.corps,):
                w.pack_forget()
            self._outils()
            self._taille()
            return
        if not self.corps.winfo_ismapped():
            self.corps.pack(fill="both", expand=True, before=self.outils)
        self.orateur.config(text=court(e.orateur, e.presents) if e.orateur else "")
        self.entendu.config(text=(e.entendu[-160:] if e.entendu else (T("En attente de la conversation") if e.ecoute else "")))
        self.mots.config(text="\n".join(f"{m}  {s}" for m, s in e.mots_entendus))
        self._onglets()
        self._prompteur()
        self._listes()
        self._hints()
        self._rapport()
        self._outils()
        self._taille()

    def _taille(self):
        self.root.update_idletasks()
        h = self.cadre.winfo_reqheight()
        self.root.geometry(f"{LARGEUR}x{h}")

    def _entete(self):
        e = self.e
        if e.ecoute:
            s = int(time.time() - e.debut_ecoute)
            qui = T("Toi") if time.time() - e.derniere_voix_moi < 1.5 else "Call"
            self.etat_ecoute.config(text=f"● {s // 60}:{s % 60:02d}   {qui}" + ("   ✦" if e.ia_reflechit else ""), fg=VERT)
        else:
            self.etat_ecoute.config(text="Souffleur", fg=GRIS)
        q = e.quota
        self.quota.config(text=(T("Quota") + f" {round((q.cinq_heures or 0) * 100)} %") if q and q.cinq_heures is not None else "")
        sig = (e.ecoute, e.mission, e.langue, self.reduit, len(e.missions))
        if not self._signer("haut", sig):
            return
        self._vider(self.boutons_haut)
        if not e.ecoute and e.missions:
            noms = [T("Aucune")] + [m.stem.capitalize() for m in e.missions]
            var = tk.StringVar(value=e.mission.stem.capitalize() if e.mission else noms[0])

            def choisir(v):
                e.choisir_mission(next((m for m in e.missions if m.stem.capitalize() == v), None))
            menu = tk.OptionMenu(self.boutons_haut, var, *noms, command=choisir)
            menu.config(bg=CARTE, fg=BLANC, bd=0, highlightthickness=0, activebackground=CARTE, font=self._f(10))
            menu.pack(side="left", padx=3)
        if P.bilingue():
            self._bouton(self.boutons_haut, P.code(e.langue).upper(), e.basculer_langue).pack(side="left", padx=3)
        self._bouton(self.boutons_haut, "–" if not self.reduit else "+", self._reduire).pack(side="left", padx=3)
        self._bouton(self.boutons_haut, "×", self._quitter).pack(side="left", padx=3)

    def _reduire(self):
        self.reduit = not self.reduit
        self.e.changer()

    def _bandeaux(self):
        e = self.e
        sig = (e.alerte_stop, e.message, e.conseil, e.conseil_piege, e.ecoute, self.confirmer_ia, e.chiffres_douteux and tuple(e.chiffres_douteux))
        if not self._signer("bandeaux", sig):
            return
        self._vider(self.bandeaux)
        if e.alerte_stop:
            tk.Label(self.bandeaux, text="✋ " + e.alerte_stop, bg=ROUGE, fg=BLANC, font=self._f(15, True), anchor="w", padx=10, pady=6).pack(fill="x", pady=2)
        if not e.ecoute and e.rapport is None:
            l = tk.Frame(self.bandeaux, bg=NOIR)
            l.pack(fill="x", pady=2)
            self._bouton(l, T("Démarrer le call avec l'IA"), lambda: self._demarrer(True), fond=BLEU).pack(side="left", padx=(0, 6))
            self._bouton(l, T("Sans l'IA"), lambda: self._demarrer(False)).pack(side="left")
            tk.Label(self.bandeaux, text=T("Avec l'IA, les mots du call partent chez le fournisseur de l'IA. Préviens les participants et coupe l'entraînement sur ton compte."),
                     bg=NOIR, fg=GRIS, font=self._f(9), anchor="w", justify="left", wraplength=LARGEUR - 40).pack(fill="x")
        if self.confirmer_ia:
            c = tk.Frame(self.bandeaux, bg=NOIR)
            c.pack(fill="x", pady=2)
            tk.Label(c, text=T("Les mots du call partiront chez le fournisseur de l'IA. Les participants sont-ils prévenus, et l'entraînement est-il coupé sur ton compte ?"),
                     bg=NOIR, fg=BLANC, font=self._f(11), wraplength=LARGEUR - 260, justify="left").pack(side="left")
            self._bouton(c, T("Activer l'IA"), self._ia_confirmee, fond=BLEU).pack(side="right", padx=3)
            self._bouton(c, T("Annuler"), self._ia_annulee).pack(side="right", padx=3)
        if e.message:
            tk.Label(self.bandeaux, text=e.message, bg=NOIR, fg=JAUNE, font=self._f(10, True), anchor="w", wraplength=LARGEUR - 40).pack(fill="x")
        if e.conseil:
            tk.Label(self.bandeaux, text=("⛔ " if e.conseil_piege else "✦ ") + e.conseil, bg=NOIR,
                     fg="#ff8c80" if e.conseil_piege else BLANC, font=self._f(12, True), anchor="w").pack(fill="x")

    def _onglets(self):
        e = self.e
        sig = tuple((r.id, r.sujet, r.id == e.active) for r in e.reponses)
        if not self._signer("onglets", sig):
            return
        self._vider(self.onglets)
        for i, r in enumerate(e.reponses):
            choisi = r.id == e.active
            f = tk.Frame(self.onglets, bg=BLANC if choisi else CARTE, padx=6, pady=3, cursor="hand2")
            f.pack(side="left", padx=(0, 6))
            lab = tk.Label(f, text=f"{i + 1}  {r.sujet}", bg=f["bg"], fg=NOIR if choisi else BLANC, font=self._f(10, True))
            lab.pack(side="left")
            x = tk.Label(f, text="×", bg=f["bg"], fg=GRIS, font=self._f(10, True), padx=4)
            x.pack(side="left")
            for w in (f, lab):
                w.bind("<Button-1>", lambda _e, rid=r.id: e.activer(rid))
            x.bind("<Button-1>", lambda _e, rid=r.id: e.fermer_reponse(rid))

    def _prompteur(self):
        e = self.e
        r = e.reponse_active()
        sig = r and (r.id, r.texte, r.accroche, r.fini, self.plus, self.taille, e.langue)
        if not self._signer("prompteur", sig):
            return
        t = self.prompteur
        t.config(state="normal")
        t.delete("1.0", "end")
        if not r:
            t.pack_forget()
            self.pied.pack_forget()
            return
        n = e.noeud(r.noeud)
        texte = e.texte_noeud(n) if n and not self.plus else (e.arbre.texte(n.p[e.langue]) if n and self.plus and n.p else r.texte)
        if r.accroche:
            t.insert("end", T("facultatif") + "  " + r.accroche + "\n", "acc")
        k = 0
        for l in e.lignes(texte):
            t.insert("end", l + "\n", "pair" if k % 2 == 0 else "impair")
            if l.rstrip()[-1:] in ".?!":
                k += 1
        if texte:
            t.insert("end", (T("La suite arrive") if not r.fini else T("Fin. Baisse la voix et tais-toi.")) + "\n", "fin")
        elif n and n.note:
            t.insert("end", n.note + "\n", "note")
        t.config(state="disabled", height=min(8, max(3, int(t.index("end-1c").split(".")[0]))))
        t.pack(fill="x", pady=(6, 0), before=self.listes)
        pied = []
        if e.chiffres_douteux:
            pied.append(T("Chiffre à vérifier : ") + ", ".join(e.chiffres_douteux))
        if n and n.note and texte:
            pied.append(n.note)
        sons = e.prononciation.dans(texte) if e.langue == P.ETRANGERE else []
        if sons:
            pied.append("   ·   ".join(f"{a}  {b}" for a, b in sons))
        if n and e.langue == P.ETRANGERE and P.bilingue():
            pied.append(e.texte_noeud(n, P.MAISON))
        self.pied.config(text="\n".join(pied), fg=JAUNE if e.chiffres_douteux else GRIS)
        if pied:
            self.pied.pack(fill="x", before=self.listes)
        else:
            self.pied.pack_forget()

    def _listes(self):
        e = self.e
        q = self.recherche.get().strip()
        noeuds = e.chercher(q) if q else e.propositions
        sig = (q, tuple(n.id for n in noeuds), e.langue)
        if not self._signer("listes", sig):
            return
        self._vider(self.listes)
        for i, n in enumerate(noeuds):
            c = tk.Label(self.listes, text=f"{i + 1}  {n.q.get(e.langue, n.id)}", bg=CARTE, fg=BLANC, font=self._f(11),
                         anchor="w", padx=10, pady=5, cursor="hand2")
            c.pack(fill="x", pady=2)
            c.bind("<Button-1>", lambda _e, nid=n.id: (self.recherche.delete(0, "end"), e.ouvrir(nid)))
        if q and not noeuds:
            so = e.noeud("so-trou")
            tk.Label(self.listes, text=e.texte_noeud(so) if so else "…", bg=NOIR, fg=BLANC, font=self._f(16, True)).pack(fill="x")

    def _hints(self):
        e = self.e
        sig = (tuple(h.id for h in e.hints), self.tous_hints)
        if not self._signer("hints", sig):
            return
        self._vider(self.hints)
        if not e.hints:
            return
        tete = tk.Frame(self.hints, bg=NOIR)
        tete.pack(fill="x")
        tk.Label(tete, text=f"{T('Hints du call')}  {len(e.hints)}", bg=NOIR, fg=GRIS, font=self._f(9, True)).pack(side="left")
        if len(e.hints) > 1:
            b = tk.Label(tete, text=T("Réduire") if self.tous_hints else T("Voir tout"), bg=NOIR, fg=BLEU, font=self._f(9, True), cursor="hand2")
            b.pack(side="right")
            b.bind("<Button-1>", lambda _e: (setattr(self, "tous_hints", not self.tous_hints), e.changer()))
        if self.tous_hints:
            liste = list(reversed(e.hints))[:8]
        else:
            q = next((h for h in reversed(e.hints) if h.question), None)
            a = next((h for h in reversed(e.hints) if not h.question), None)
            liste = [h for h in (q, a) if h]
        for h in liste:
            f = tk.Frame(self.hints, bg=BLEU_HINT if h.question else CARTE, padx=10, pady=5)
            f.pack(fill="x", pady=2)
            if h.question:
                tk.Label(f, text=T("Question à poser"), bg=f["bg"], fg="#8cd1ff", font=self._f(9, True), anchor="w").pack(fill="x")
            lab = tk.Label(f, text=(h.texte if h.question else f"{h.sujet}   {h.texte}"), bg=f["bg"], fg=BLANC,
                           font=self._f(14 if h.question else 11, h.question), anchor="w", justify="left", wraplength=LARGEUR - 90, cursor="hand2")
            lab.pack(side="left", fill="x", expand=True)
            x = tk.Label(f, text="×", bg=f["bg"], fg=GRIS, font=self._f(10, True), cursor="hand2")
            x.pack(side="right")
            lab.bind("<Button-1>", lambda _e, h=h: e.prendre_hint(h))
            x.bind("<Button-1>", lambda _e, h=h: e.fermer_hint(h))

    def _rapport(self):
        e = self.e
        if not self._signer("rapport", (e.rapport, str(e.rapport_fichier))):
            return
        if e.rapport is None:
            self.rapport.pack_forget()
            return
        self.rapport.config(state="normal")
        self.rapport.delete("1.0", "end")
        self.rapport.insert("end", e.rapport + (("\n" + T("Enregistré dans %@", e.rapport_fichier)) if e.rapport_fichier else ""))
        self.rapport.config(state="disabled")
        self.rapport.pack(fill="both", expand=True, pady=(6, 0))

    def _outils(self):
        e = self.e
        sig = (e.ecoute, e.ia, e.rapport is not None, bool(e.reponse_active() and e.reponse_active().noeud and e.noeud(e.reponse_active().noeud).p), self.plus, self.reduit, str(e.rapport_fichier))
        if not self._signer("outils", sig):
            return
        for w in self.outils.winfo_children():
            if w is not self.recherche:
                w.destroy()
        self.recherche.pack_forget()
        if self.reduit:
            self._bouton(self.outils, T("Je bloque"), self._secours, fond=ROUGE).pack(side="right")
            return
        if e.rapport is not None:
            if e.rapport_fichier:
                self._bouton(self.outils, T("Ouvrir le compte rendu"), lambda: self._ouvrir_fichier(e.rapport_fichier), fond=BLEU).pack(side="left", padx=(0, 6))
                self._bouton(self.outils, T("Voir le dossier"), lambda: self._ouvrir_fichier(e.rapport_fichier.parent)).pack(side="left")
            self._bouton(self.outils, T("Fermer"), self._fermer_rapport).pack(side="right")
            return
        tk.Label(self.outils, text="⌕", bg=NOIR, fg=GRIS, font=self._f(12)).pack(side="left")
        self.recherche.pack(side="left", padx=(4, 8), ipady=4)
        r = e.reponse_active()
        if r and r.noeud and e.noeud(r.noeud).p:
            self._bouton(self.outils, T("Simple") if self.plus else T("Technique"), self._basculer_plus).pack(side="left", padx=3)
        if e.ia and r:
            self._bouton(self.outils, T("Plus court"), lambda: e.ajuster("Make the text shorter")).pack(side="left", padx=3)
            self._bouton(self.outils, T("Autre"), lambda: e.ajuster("Suggest another answer")).pack(side="left", padx=3)
        self._bouton(self.outils, T("Je bloque"), self._secours, fond=ROUGE).pack(side="right", padx=(6, 0))
        if e.ecoute:
            self._bouton(self.outils, T("Fin du call"), self._fin).pack(side="right", padx=3)
            if not e.ia:
                self._bouton(self.outils, T("Activer l'IA"), lambda: self._demander_ia(), fond=BLEU).pack(side="right", padx=3)
        self._bouton(self.outils, "A+", lambda: self._taille_texte(2)).pack(side="right", padx=3)
        self._bouton(self.outils, "A–", lambda: self._taille_texte(-2)).pack(side="right", padx=3)

    # MARK: Actions

    def _basculer_plus(self):
        self.plus = not self.plus
        self.e.changer()

    def _taille_texte(self, d):
        self.taille = max(16, min(44, self.taille + d))
        self.prompteur.config(font=self._f(self.taille))
        self.e.changer()

    def _secours(self):
        e = self.e
        so = e.arbre.branche("secours")
        if so:
            # Les phrases de secours tout de suite, et l'IA qui propose quoi dire maintenant.
            self.recherche.delete(0, "end")
            e.propositions = [e.arbre.noeuds[i] for i in so.ids[:6] if i in e.arbre.noeuds]
            e.horloges["propositions"] = time.time() + 25
        e.secours()
        e.changer()

    def _demander_ia(self):
        self.confirmer_ia = True
        self.e.changer()

    def _ia_confirmee(self):
        self.confirmer_ia = False
        self.e.activer_ia()

    def _ia_annulee(self):
        self.confirmer_ia = False
        self.e.changer()

    def _demarrer(self, avec_ia: bool):
        e = self.e
        e.rapport, e.rapport_fichier = None, None
        e.debut_call()
        if avec_ia:
            self.confirmer_ia = True
        self._lancer_ecoute()
        e.changer()

    def _lancer_ecoute(self):
        e = self.e

        def travail():
            try:
                from .arbre import lexique
                from .ecoute import Capture, Decoupeur, Transcripteur
                e.boite.put(("message", T("Chargement de la transcription, la première fois prend quelques minutes."), None))
                self.transcripteur = Transcripteur(lambda c, t, f, lg: e.boite.put(("segment", (c, t, f, lg), None)),
                                                   lexique(e.dossier_packs / "lexique.txt"))
                eux = Decoupeur("eux", self.transcripteur.soumettre)
                moi = Decoupeur("moi", self.transcripteur.soumettre)
                self.capture = Capture(eux, moi)
                self.capture.demarrer()
                e.boite.put(("message", T("Écoute en cours."), None))
            except Exception as err:  # pas sous Windows, ou dépendances manquantes
                e.boite.put(("message", T("Écoute impossible. Le script reste utilisable.") + f" {err}", None))
            from .teams import LecteurTeams
            if LecteurTeams.disponible():
                self.teams = LecteurTeams(lambda l: e.boite.put(("teams", l, None)))
                self.teams.demarrer()

        threading.Thread(target=travail, daemon=True).start()

    def _arreter_ecoute(self):
        for x in (self.capture, self.transcripteur, self.teams):
            if x:
                try:
                    x.arreter()
                except Exception:
                    pass
        self.capture = self.transcripteur = self.teams = None

    def _fin(self):
        self.recherche.delete(0, "end")
        self._arreter_ecoute()
        self.e.fin_du_call()

    def _fermer_rapport(self):
        self.e.rapport, self.e.rapport_fichier = None, None
        self.e.changer()

    def _ouvrir_fichier(self, chemin):
        if sys.platform == "win32":
            os.startfile(str(chemin))
        else:
            subprocess.Popen(["open", str(chemin)])

    def _quitter(self):
        self._arreter_ecoute()
        self.e.couper_ia()
        self.root.destroy()

    def lancer(self):
        self.e.changer()
        self.root.mainloop()


def main():
    Fenetre().lancer()
