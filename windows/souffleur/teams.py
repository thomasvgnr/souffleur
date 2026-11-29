"""Qui parle : lit la fenêtre de Teams par UI Automation (paquet `uiautomation`), sans rien envoyer à la réunion.

Facultatif et fragile : la structure de Teams change. Il faut les sous-titres en direct allumés dans Teams.
Même repères que la version Mac : groupes `fui-ChatMessageCompact__body` (nom puis phrase), vignettes « Nom, video is on ».
"""
from __future__ import annotations

import re
import threading
import time

from . import profil as P

_VIGNETTE = re.compile(r"^(?:Myself video, )?([^,]{2,60}), (?:video is (?:on|off)|muted|unmuted|vidéo)", re.I)


def mes_noms() -> list[str]:
    p = P.profil()
    noms = [p.nom] if p.nom else []
    m = p.nom.split(" ")
    if len(m) == 2:
        noms.append(f"{m[1]} {m[0]}")
    noms += [x.strip() for x in (p.get("noms_visio") or "").split(",") if x.strip()]
    return [P.plier(n) for n in noms if n]


def cest_moi(nom: str) -> bool:
    n = P.plier(nom)
    if n.endswith(("(you)", "(vous)", "(me)", "(moi)")):
        return True
    return any(x in n for x in mes_noms())


def court(nom: str, parmi: list[str]) -> str:
    """Prénom seul, sauf si deux personnes le partagent."""
    propre = re.sub(r"\s*\(.*\)$", "", nom)
    m = propre.split(" ")
    if len(m) < 2:
        return propre
    memes = [x for x in parmi if x.split(" ")[0].lower() == m[0].lower()]
    return propre if len(memes) > 1 or len(m[0]) < 3 else m[0]


class LecteurTeams:
    def __init__(self, sur_lecture):
        self.sur_lecture = sur_lecture
        self.actif = False

    @staticmethod
    def disponible() -> bool:
        try:
            import uiautomation  # noqa: F401
            return True
        except ImportError:
            return False

    def demarrer(self):
        self.actif = True
        threading.Thread(target=self._boucle, daemon=True).start()

    def arreter(self):
        self.actif = False

    def _boucle(self):
        import uiautomation as auto
        with auto.UIAutomationInitializerInThread():
            while self.actif:
                try:
                    self.sur_lecture(self.lire(auto))
                except Exception:
                    pass
                time.sleep(1.0)

    def lire(self, auto) -> dict:
        res = {"noms": [], "sous_titres": []}
        racine = auto.GetRootControl()
        for f in racine.GetChildren():
            if "teams" not in (f.Name or "").lower():
                continue
            for c, _ in auto.WalkControl(f, maxDepth=40):
                classe = c.ClassName or ""
                if "fui-ChatMessageCompact__body" in classe:
                    textes = [x.Name for x, _ in auto.WalkControl(c, maxDepth=6) if x.ControlTypeName == "TextControl" and x.Name]
                    if len(textes) >= 2:
                        res["sous_titres"].append((textes[0].strip(), " ".join(textes[1:])))
                m = _VIGNETTE.match(c.Name or "")
                if m and m.group(1) not in res["noms"]:
                    res["noms"].append(m.group(1))
        return res
