"""Ce qui s'est dit pendant le call, et le compte rendu. La transcription reste en mémoire et disparaît ensuite."""
from __future__ import annotations

import json
import os
import subprocess
import tempfile
import threading
import time
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path

from . import lien_ia
from . import profil as P


@dataclass
class Prise:
    quand: float
    canal: str  # "moi" ou "eux"
    texte: str
    qui: str | None = None


@dataclass
class Journal:
    debut: float = field(default_factory=time.time)
    prises: list[Prise] = field(default_factory=list)
    vus: list[str] = field(default_factory=list)
    sans_reponse: list[str] = field(default_factory=list)
    hints: list[str] = field(default_factory=list)
    participants: list[str] = field(default_factory=list)
    conso: lien_ia.Conso | None = None
    quota_debut: float | None = None

    @property
    def duree(self) -> int:
        return int((time.time() - self.debut) / 60)

    @staticmethod
    def etiquette_moi() -> str:
        p = P.profil().prenom
        return p.upper() if p else "ME"

    def transcription(self, minutes: bool = False) -> str:
        moi = Journal.etiquette_moi()
        tete = f"PRESENT: {P.profil().appel}, {', '.join(self.participants)}\n" if self.participants else ""
        lignes = []
        for p in self.prises:
            qui = (p.qui or "OTHERS") if p.canal == "eux" else moi
            m = f"[{max(0, int((p.quand - self.debut) / 60))}] " if minutes else ""
            lignes.append(f"{m}{qui}: {p.texte}")
        return tete + "\n".join(lignes)

    def section_conso(self) -> str:
        c = self.conso
        if not c or c.tours == 0:
            return ""
        pc = lambda v: f"{round(v * 100)} %" if v is not None else "?"
        mt = lambda n: f"{n / 1_000_000:.1f}"
        s = "## " + P.T("Consommation de l'IA") + "\n\n"
        s += "- " + P.T("%@ tours, %@ millions de tokens, dont %@ relus en cache. Dernier tour : %@ k tokens.", c.tours, mt(c.tokens), mt(c.cache_lu), c.contexte // 1000) + "\n"
        s += "- " + P.T("Fenêtre de 5 heures de l'abonnement : %@ au début, %@ à la fin. Semaine : %@.", pc(self.quota_debut), pc(c.cinq_heures), pc(c.semaine)) + "\n"
        s += "- " + P.T("Équivalent au prix public : %@ dollars, non facturé avec l'abonnement.", f"{c.equivalent_usd:.2f}") + "\n\n"
        return s


def dossier_rapports(mission: Path | None) -> Path:
    d = P.dossier() / "comptes-rendus"
    return d / mission.stem if mission else d


def nom_rapport(debut: float) -> str:
    return datetime.fromtimestamp(debut).strftime("%Y-%m-%d_%Hh%M") + "_call.md"


def retenir(phrase: str, noeud: str):
    """Quand tu ouvres un noeud juste après une phrase, cette phrase devient une façon de le trouver."""
    f = P.dossier() / "apprentissage" / "appris.tsv"
    f.parent.mkdir(parents=True, exist_ok=True)
    with f.open("a", encoding="utf-8") as h:
        h.write(f"{noeud}\t{' '.join(phrase.split())}\n")


def rapport_local(j: Journal, arbre) -> str:
    date = datetime.fromtimestamp(j.debut).strftime("%Y-%m-%d %H:%M")
    s = "# " + P.T("Compte rendu du %@", date) + "\n\n" + P.T("Durée : %@ minutes.", j.duree) + "\n\n"
    sujets = [arbre.noeuds[i].q[P.MAISON] for i in j.vus if i in arbre.noeuds]
    if sujets:
        s += "## " + P.T("Sujets abordés") + "\n\n" + "\n".join(f"- {x}" for x in sujets) + "\n\n"
    if j.sans_reponse:
        s += "## " + P.T("Questions sans réponse dans la base") + "\n\n" + "\n".join(f"- {x}" for x in j.sans_reponse) + "\n\n"
    if j.hints:
        s += "## " + P.T("Annexe, suggestions du Souffleur") + "\n\n" + "\n".join(f"- {x}" for x in j.hints) + "\n\n"
    return s + j.section_conso()


def contexte_rapport(mission: Path | None, participants: str | None) -> str:
    s = f"Expected participants: {participants}\n\n" if participants else ""
    if mission:
        t = P.lire(P.dossier() / "verbatims" / (mission.stem + ".md"))
        if t:
            s += t.replace("portee: mission\n", "").replace("portee: toujours\n", "")[:16000]
    return s


def demande(j: Journal, contexte: str) -> str:
    s = f"CALL DATE: {datetime.fromtimestamp(j.debut).strftime('%d %B %Y, %H:%M')}. LENGTH: {j.duree} minutes.\n\n"
    if contexte:
        s += f"MISSION CONTEXT (to fix names and spot discrepancies, never to report as said during the call)\n{contexte}\n\n"
    if j.hints:
        s += "SOUFFLEUR SUGGESTIONS DURING THE CALL\n" + "\n".join(f"- {h}" for h in j.hints) + "\n\n"
    if j.sans_reponse:
        s += "QUESTIONS WITH NO ANSWER IN THE SOUFFLEUR BASE\n" + "\n".join(f"- {h}" for h in j.sans_reponse) + "\n\n"
    return s + f"TRANSCRIPT (call minute in brackets; {Journal.etiquette_moi()} is {P.profil().appel})\n" + j.transcription(minutes=True)


def consigne_rapport() -> str:
    m = P.consigne("compte-rendu") or "Write a short, factual meeting summary in {{langue}} for {{prenom}}. Invent nothing."
    return P.remplir(m, P.profil().variables())


def rediger(j: Journal, contexte: str, avancement, fini):
    """Une seule demande à l'IA, en flux. avancement(texte_partiel), puis fini(texte ou None). Arrêt au bout de 7 minutes."""
    cmd = lien_ia.trouver_commande()
    if not cmd:
        fini(None)
        return

    def travail():
        fichier = lien_ia._fichier_consigne(consigne_rapport())
        p = P.profil()
        args = [cmd, "-p", "--output-format", "stream-json", "--include-partial-messages", "--verbose"] + \
            lien_ia.options_modele(p.get("modele_rapport") or p.get("modele") or "") + \
            ["--effort", "high", "--tools", "", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", "",
             "--system-prompt-file", fichier]
        texte, resultat = "", None
        try:
            pr = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                  cwd=tempfile.gettempdir(), env=lien_ia._environnement(cmd),
                                  creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            pr.stdin.write(demande(j, contexte).encode("utf-8"))
            pr.stdin.close()
            minuteur = threading.Timer(420, pr.terminate)
            minuteur.start()
            for ligne in iter(pr.stdout.readline, b""):
                try:
                    o = json.loads(ligne)
                except ValueError:
                    continue
                if o.get("type") == "stream_event":
                    d = o.get("event", {}).get("delta", {})
                    if d.get("type") == "text_delta":
                        texte += d.get("text", "")
                        avancement(texte.split("=== NOEUDS ===")[0])
                elif o.get("type") == "result" and not o.get("is_error"):
                    resultat = o.get("result") or None
            minuteur.cancel()
            code = pr.wait()
            fini((resultat or texte or None) if code == 0 else None)
        except OSError:
            fini(None)
        finally:
            try:
                os.unlink(fichier)
            except OSError:
                pass

    threading.Thread(target=travail, daemon=True).start()


def enregistrer(texte: str, dossier: Path, nom: str) -> Path | None:
    """Le compte rendu va dans le dossier de la mission, les propositions de noeuds attendent une validation."""
    morceaux = texte.split("=== NOEUDS ===")
    try:
        dossier.mkdir(parents=True, exist_ok=True)
        u = dossier / nom
        u.write_text(morceaux[0].strip() + "\n", encoding="utf-8")
    except OSError:
        return None
    if len(morceaux) > 1 and morceaux[1].strip():
        f = P.dossier() / "apprentissage" / "a-valider.md"
        f.parent.mkdir(parents=True, exist_ok=True)
        with f.open("a", encoding="utf-8") as h:
            h.write("\n" + morceaux[1].strip() + "\n")
    return u
