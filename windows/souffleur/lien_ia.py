"""Une session de l'outil d'IA en ligne de commande, ouverte pendant tout le call, sans outils ni accès aux fichiers.

La commande vient de `commande_ia:` dans le profil. Elle doit accepter `-p` avec des entrées et sorties en
stream-json. La consigne passe par un fichier temporaire : sous Windows, une ligne de commande est limitée.
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
import threading
import time
from dataclasses import dataclass, field

from . import profil as P
from .arbre import Noeud


@dataclass
class Conso:
    cinq_heures: float | None = None
    fin_cinq_heures: float | None = None
    semaine: float | None = None
    statut: str = "allowed"
    tours: int = 0
    entree: int = 0
    cache_lu: int = 0
    cache_ecrit: int = 0
    sortie: int = 0
    contexte: int = 0
    equivalent_usd: float = 0.0

    @property
    def tokens(self) -> int:
        return self.entree + self.cache_lu + self.cache_ecrit + self.sortie


def trouver_commande() -> str | None:
    nom = P.profil().get("commande_ia")
    if not nom:
        return None
    chemin = os.path.expanduser(nom)
    if os.sep in chemin or "/" in chemin:
        return chemin if os.path.exists(chemin) else None
    return shutil.which(nom)


def options_modele(modele: str, secours: str = "") -> list[str]:
    o = []
    if modele:
        o += ["--model", modele]
    if secours and secours != modele:
        o += ["--fallback-model", secours]
    return o


def _environnement(cmd: str) -> dict:
    env = dict(os.environ)
    env["PATH"] = os.path.dirname(cmd) + os.pathsep + env.get("PATH", "")
    env["DISABLE_ERROR_REPORTING"] = "1"
    return env


def _fichier_consigne(texte: str) -> str:
    f = tempfile.NamedTemporaryFile("w", encoding="utf-8", suffix=".md", delete=False)
    f.write(texte)
    f.close()
    return f.name


class LienIA:
    """Protocole : une ligne par commande, RIEN, AFFICHER, DIRE, PRET, STOP, CONSEIL ou EVITE.
    Les événements arrivent sur `sur_evenement(type, valeur)`, depuis un fil de lecture."""

    def __init__(self, systeme: str, sur_evenement):
        p = P.profil()
        self.systeme = systeme
        self.modele = os.environ.get("SOUFFLEUR_MODELE") or p.get("modele", "")
        self.secours = p.get("modele_secours", "")
        self.sur_evenement = sur_evenement
        self.process: subprocess.Popen | None = None
        self.verrou = threading.Lock()
        self.occupe = False
        self.en_attente: str | None = None
        self.tampon = ""
        self.chrono: threading.Timer | None = None
        self.conso = Conso()
        self.cout_session = 0.0
        self.fichier: str | None = None

    def _emettre(self, t, v=None):
        if self.sur_evenement:
            try:
                self.sur_evenement(t, v)
            except Exception:
                pass

    def demarrer(self, premier: str = "The call is about to start. Answer RIEN."):
        cmd = trouver_commande()
        if not cmd:
            raise RuntimeError(P.T("Commande de l'IA introuvable"))
        self.fichier = _fichier_consigne(self.systeme)
        args = [cmd, "-p", "--input-format", "stream-json", "--output-format", "stream-json",
                "--include-partial-messages", "--verbose"] + options_modele(self.modele, self.secours) + [
                "--effort", "low", "--tools", "", "--no-session-persistence", "--strict-mcp-config",
                "--setting-sources", "", "--system-prompt-file", self.fichier]
        self.process = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                        cwd=tempfile.gettempdir(), env=_environnement(cmd), bufsize=0,
                                        creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
        threading.Thread(target=self._lire, daemon=True).start()
        self.envoyer(premier)

    def arreter(self):
        self.sur_evenement = None
        if self.chrono:
            self.chrono.cancel()
        if self.process:
            try:
                self.process.terminate()
            except OSError:
                pass
        self.process = None
        if self.fichier:
            try:
                os.unlink(self.fichier)
            except OSError:
                pass

    @property
    def actif(self) -> bool:
        return self.process is not None and self.process.poll() is None

    def envoyer(self, message: str):
        """Si une réponse est en cours, les messages suivants attendent et partent ensemble."""
        with self.verrou:
            if self.occupe:
                self.en_attente = (self.en_attente + "\n" if self.en_attente else "") + message
                return
            self._ecrire(message)

    def _ecrire(self, message: str):
        if not self.process or not self.process.stdin:
            return
        obj = {"type": "user", "message": {"role": "user", "content": message}}
        self.occupe = True
        self.tampon = ""
        try:
            self.process.stdin.write((json.dumps(obj) + "\n").encode("utf-8"))
            self.process.stdin.flush()
        except OSError:
            self.occupe = False
            self._emettre("ferme", "écriture impossible")
            return
        if self.chrono:
            self.chrono.cancel()
        self.chrono = threading.Timer(6, lambda: self._emettre("silence"))
        self.chrono.daemon = True
        self.chrono.start()

    def _lire(self):
        p = self.process
        for ligne in iter(p.stdout.readline, b""):
            try:
                o = json.loads(ligne)
            except ValueError:
                continue
            self._traiter(o)
        with self.verrou:
            self.occupe = False
        self._emettre("ferme", f"code {p.poll()}")

    def _traiter(self, o: dict):
        t = o.get("type")
        if t == "stream_event":
            ev = o.get("event", {})
            d = ev.get("delta", {})
            if ev.get("type") == "content_block_delta" and d.get("type") == "text_delta":
                if self.chrono:
                    self.chrono.cancel()
                self.tampon += d.get("text", "")
                self._analyser(False)
        elif t == "rate_limit_event":
            info = o.get("rate_limit_info", {})
            self.conso.statut = info.get("status", self.conso.statut)
            f = info.get("unifiedWindows", {})
            if "five_hour" in f:
                self.conso.cinq_heures = f["five_hour"].get("utilization")
                self.conso.fin_cinq_heures = f["five_hour"].get("resetsAt")
            if "seven_day" in f:
                self.conso.semaine = f["seven_day"].get("utilization")
            self._emettre("conso", self.conso)
        elif t == "result":
            if self.chrono:
                self.chrono.cancel()
            self._analyser(True)
            self._compter(o)
            with self.verrou:
                self.occupe = False
                if o.get("is_error"):
                    self.en_attente = None
                    self._emettre("indisponible", o.get("result", "erreur"))
                    return
                if self.en_attente:
                    m, self.en_attente = self.en_attente, None
                    self._ecrire(m)

    def _compter(self, o: dict):
        u = o.get("usage", {})
        c = self.conso
        c.tours += 1
        c.entree += u.get("input_tokens", 0)
        c.cache_lu += u.get("cache_read_input_tokens", 0)
        c.cache_ecrit += u.get("cache_creation_input_tokens", 0)
        c.sortie += u.get("output_tokens", 0)
        c.contexte = u.get("input_tokens", 0) + u.get("cache_read_input_tokens", 0) + u.get("cache_creation_input_tokens", 0)
        cout = o.get("total_cost_usd")
        if isinstance(cout, (int, float)):
            c.equivalent_usd += cout - self.cout_session if cout >= self.cout_session else cout
            self.cout_session = cout
        self._emettre("conso", c)

    def _analyser(self, fini: bool):
        lignes = self.tampon.split("\n")
        partielle = "" if fini else lignes.pop()
        for l in lignes:
            self._commande(l)
        self.tampon = partielle
        if not fini and tete(partielle) == "DIRE" and len(partielle) > 5:
            self._emettre("dire_partiel", reste(partielle))

    def _commande(self, brut: str):
        l = brut.strip()
        if not l:
            return
        k = tete(l)
        table = {"AFFICHER": "afficher", "DIRE": "dire", "CONSEIL": "conseil", "EVITE": "evite", "PRET": "pret", "STOP": "stop"}
        if k in table:
            self._emettre(table[k], reste(l))
        elif k == "RIEN":
            self._emettre("rien")


def tete(l: str) -> str:
    i = 0
    while i < len(l) and l[i].isalpha():
        i += 1
    return l[:i].upper()


def reste(l: str) -> str:
    s = l.lstrip()
    i = 0
    while i < len(s) and s[i].isalpha():
        i += 1
    return s[i:].lstrip(": ").strip()


def decouper(brut: str) -> tuple[str, str] | None:
    """« Project length | Six months » donne le sujet et le texte."""
    if "|" not in brut:
        return None
    a, b = brut.split("|", 1)
    return a.strip(), b.strip()


def systeme(base: str, participants: str | None) -> str:
    v = P.profil().variables(participants)
    modele = P.consigne("souffleur") or ("You prompt {{prenom}} live during a professional call. Answer RIEN unless a question "
                                          "targets {{prenom}}. Then write DIRE subject | opener | text, using only the BASE.")
    return P.remplir(modele, v) + "\n\nBASE:\n" + base


def tour(eux: str = "", moi: str = "", ecran: str = "", candidats: list[Noeud] | None = None, langue: str = P.ETRANGERE,
         action: str | None = None, qui: str | None = None, sous_titres: str = "", presents: str = "", en_cours: bool = False) -> str:
    """Un tour du direct, avec les étiquettes que décrit consignes/souffleur.md."""
    s = ""
    if presents:
        s += f"PRESENT: {presents}\n"
    if eux:
        s += "CALL" + (f" ({qui})" if qui else "") + f": {eux}\n"
    if sous_titres:
        s += f"CAPTIONS:\n{sous_titres}\n"
    if en_cours:
        s += "ONGOING\n"
    if moi:
        s += f"ME: {moi}\n"
    if ecran:
        s += f"SCREEN: {ecran}\n"
    if candidats:
        s += "CANDIDATES:\n"
        for n in candidats:
            r = " ".join(" ".join(x[langue] for x in n.r).split(" ")[:30])
            s += f"[{n.id}] {n.q.get(langue, '')} => {r}\n"
    if action:
        s += f"ACTION: {action}\n"
    return s
